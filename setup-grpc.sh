#!/bin/bash
# À lancer depuis la racine du projet : /c/dev/smart-healthcare
# Crée le service gRPC (télémétrie / alertes) ET le capteur simulé (client gRPC).
set -e
[ -d grpc-service ] && [ -d sensor-simulator ] || { echo "Lancez ce script depuis la racine (dossier contenant grpc-service et sensor-simulator)"; exit 1; }
mkdir -p contracts

# ------------------------------------------------------------------
# 1. Contrat .proto
# ------------------------------------------------------------------
cat > contracts/telemetry.proto << 'EOF'
syntax = "proto3";
package health.telemetry;
option java_multiple_files = true;
option java_package = "tn.enicar.health.telemetry";

service TelemetryService {
  // Le capteur envoie un flux de mesures, reçoit un résumé à la fin
  rpc StreamVitals (stream VitalSign) returns (StreamSummary);
  // L'orchestrateur s'abonne aux alertes critiques (flux serveur)
  rpc SubscribeAlerts (AlertFilter) returns (stream Alert);
}

message VitalSign {
  string patient_id = 1;
  int32 heart_rate = 2;
  int32 spo2 = 3;
  double temperature = 4;
  bool fall_detected = 5;
  int64 timestamp = 6;
}

message StreamSummary { int32 received = 1; int32 alerts_raised = 2; }
message AlertFilter { string patient_id = 1; } // vide = tous les patients

message Alert {
  string alert_id = 1;
  string patient_id = 2;
  string type = 3;      // TACHYCARDIE, BRADYCARDIE, HYPOXIE, CHUTE
  string severity = 4;  // CRITICAL
  VitalSign vitals = 5;
}
EOF

# ------------------------------------------------------------------
# 2. Configuration Maven gRPC (grpc-service + sensor-simulator)
# ------------------------------------------------------------------
TMP=$(mktemp -d)

cat > $TMP/ext.txt << 'EOF'
  <extensions>
    <extension>
      <groupId>kr.motd.maven</groupId>
      <artifactId>os-maven-plugin</artifactId>
      <version>1.7.1</version>
    </extension>
  </extensions>
EOF

cat > $TMP/plugin.txt << 'EOF'
      <plugin>
        <groupId>org.xolstice.maven.plugins</groupId>
        <artifactId>protobuf-maven-plugin</artifactId>
        <version>0.6.1</version>
        <configuration>
          <protocArtifact>com.google.protobuf:protoc:3.25.5:exe:${os.detected.classifier}</protocArtifact>
          <pluginId>grpc-java</pluginId>
          <pluginArtifact>io.grpc:protoc-gen-grpc-java:1.68.2:exe:${os.detected.classifier}</pluginArtifact>
        </configuration>
        <executions>
          <execution>
            <goals>
              <goal>compile</goal>
              <goal>compile-custom</goal>
            </goals>
          </execution>
        </executions>
      </plugin>
EOF

cat > $TMP/deps.txt << 'EOF'
    <dependency>
      <groupId>io.grpc</groupId>
      <artifactId>grpc-netty-shaded</artifactId>
      <version>1.68.2</version>
    </dependency>
    <dependency>
      <groupId>io.grpc</groupId>
      <artifactId>grpc-protobuf</artifactId>
      <version>1.68.2</version>
    </dependency>
    <dependency>
      <groupId>io.grpc</groupId>
      <artifactId>grpc-stub</artifactId>
      <version>1.68.2</version>
    </dependency>
    <dependency>
      <groupId>com.google.protobuf</groupId>
      <artifactId>protobuf-java</artifactId>
      <version>3.25.5</version>
    </dependency>
    <dependency>
      <groupId>org.apache.tomcat</groupId>
      <artifactId>annotations-api</artifactId>
      <version>6.0.53</version>
      <scope>provided</scope>
    </dependency>
EOF

addgrpc() {
  M=$1
  if ! grep -q "protobuf-maven-plugin" $M/pom.xml; then
    sed -i '0,/<dependencies>/{/<dependencies>/r '$TMP'/deps.txt
}' $M/pom.xml
    sed -i '0,/<plugins>/{/<plugins>/r '$TMP'/plugin.txt
}' $M/pom.xml
    sed -i '0,/<build>/{/<build>/r '$TMP'/ext.txt
}' $M/pom.xml
  fi
  mkdir -p $M/src/main/proto
  cp contracts/telemetry.proto $M/src/main/proto/telemetry.proto
}
addgrpc grpc-service
addgrpc sensor-simulator

# ------------------------------------------------------------------
# 3. Service gRPC
# ------------------------------------------------------------------
G=grpc-service/src/main/java/tn/enicar/health/grpc_service
mkdir -p $G

cat > $G/TelemetryServiceImpl.java << 'EOF'
package tn.enicar.health.grpc_service;

import io.grpc.stub.ServerCallStreamObserver;
import io.grpc.stub.StreamObserver;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.CopyOnWriteArrayList;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.stereotype.Component;
import tn.enicar.health.telemetry.*;

@Component
public class TelemetryServiceImpl extends TelemetryServiceGrpc.TelemetryServiceImplBase {

    private static final Logger log = LoggerFactory.getLogger(TelemetryServiceImpl.class);
    private static final long COOLDOWN_MS = 10_000;

    private record Sub(String patientId, ServerCallStreamObserver<Alert> obs) {}

    private final List<Sub> subscribers = new CopyOnWriteArrayList<>();
    private final Map<String, Long> lastAlert = new ConcurrentHashMap<>();

    /** Flux client -> serveur : mesures du capteur. */
    @Override
    public StreamObserver<VitalSign> streamVitals(StreamObserver<StreamSummary> responseObserver) {
        return new StreamObserver<>() {
            int received = 0;
            int alerts = 0;

            @Override
            public void onNext(VitalSign v) {
                received++;
                for (Alert a : evaluate(v)) {
                    alerts++;
                    broadcast(a);
                }
            }

            @Override
            public void onError(Throwable t) {
                log.warn("Flux capteur interrompu : {}", t.getMessage());
            }

            @Override
            public void onCompleted() {
                responseObserver.onNext(StreamSummary.newBuilder()
                        .setReceived(received).setAlertsRaised(alerts).build());
                responseObserver.onCompleted();
                log.info("Flux capteur terminé : {} mesures, {} alertes", received, alerts);
            }
        };
    }

    /** Flux serveur -> client : alertes critiques (consommé par l'orchestrateur). */
    @Override
    public void subscribeAlerts(AlertFilter request, StreamObserver<Alert> responseObserver) {
        ServerCallStreamObserver<Alert> obs = (ServerCallStreamObserver<Alert>) responseObserver;
        Sub s = new Sub(request.getPatientId(), obs);
        subscribers.add(s);
        obs.setOnCancelHandler(() -> {
            subscribers.remove(s);
            log.info("Abonné désinscrit ({} restants)", subscribers.size());
        });
        log.info("Nouvel abonné aux alertes (filtre='{}'), total={}", request.getPatientId(), subscribers.size());
    }

    // ---- Détection des seuils critiques ----
    private List<Alert> evaluate(VitalSign v) {
        List<String> types = new ArrayList<>();
        if (v.getHeartRate() > 130) types.add("TACHYCARDIE");
        if (v.getHeartRate() > 0 && v.getHeartRate() < 40) types.add("BRADYCARDIE");
        if (v.getSpo2() > 0 && v.getSpo2() < 90) types.add("HYPOXIE");
        if (v.getFallDetected()) types.add("CHUTE");

        List<Alert> out = new ArrayList<>();
        long now = System.currentTimeMillis();
        for (String type : types) {
            String key = v.getPatientId() + ":" + type;
            Long prev = lastAlert.get(key);
            if (prev != null && now - prev < COOLDOWN_MS) continue; // anti-spam
            lastAlert.put(key, now);
            out.add(Alert.newBuilder()
                    .setAlertId(UUID.randomUUID().toString())
                    .setPatientId(v.getPatientId())
                    .setType(type)
                    .setSeverity("CRITICAL")
                    .setVitals(v)
                    .build());
        }
        return out;
    }

    private void broadcast(Alert a) {
        log.warn("ALERTE {} patient={} FC={} SpO2={}", a.getType(), a.getPatientId(),
                a.getVitals().getHeartRate(), a.getVitals().getSpo2());
        for (Sub s : subscribers) {
            if (!s.patientId().isEmpty() && !s.patientId().equals(a.getPatientId())) continue;
            try {
                synchronized (s.obs()) {
                    s.obs().onNext(a);
                }
            } catch (Exception e) {
                subscribers.remove(s);
            }
        }
    }
}
EOF

cat > $G/GrpcServerRunner.java << 'EOF'
package tn.enicar.health.grpc_service;

import io.grpc.Server;
import io.grpc.ServerBuilder;
import java.util.concurrent.TimeUnit;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.context.SmartLifecycle;
import org.springframework.stereotype.Component;

@Component
public class GrpcServerRunner implements SmartLifecycle {

    private static final Logger log = LoggerFactory.getLogger(GrpcServerRunner.class);
    private final TelemetryServiceImpl service;
    private final int port;
    private Server server;

    public GrpcServerRunner(TelemetryServiceImpl service, @Value("${grpc.port:9090}") int port) {
        this.service = service;
        this.port = port;
    }

    @Override
    public void start() {
        try {
            server = ServerBuilder.forPort(port).addService(service).build().start();
            log.info("Serveur gRPC démarré sur le port {}", port);
        } catch (Exception e) {
            throw new IllegalStateException("Impossible de démarrer gRPC sur le port " + port, e);
        }
    }

    @Override
    public void stop() {
        if (server != null) {
            server.shutdown();
            try {
                server.awaitTermination(5, TimeUnit.SECONDS);
            } catch (InterruptedException e) {
                Thread.currentThread().interrupt();
            }
        }
    }

    @Override
    public boolean isRunning() {
        return server != null && !server.isShutdown();
    }
}
EOF

# ------------------------------------------------------------------
# 4. Capteur simulé (client gRPC)
# ------------------------------------------------------------------
S=sensor-simulator/src/main/java/tn/enicar/health/sensor_simulator
mkdir -p $S

cat > $S/SensorRunner.java << 'EOF'
package tn.enicar.health.sensor_simulator;

import io.grpc.ManagedChannel;
import io.grpc.ManagedChannelBuilder;
import io.grpc.stub.StreamObserver;
import java.util.Random;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.CommandLineRunner;
import org.springframework.stereotype.Component;
import tn.enicar.health.telemetry.*;

/**
 * Capteur IoT virtuel : envoie 1 mesure/seconde au service gRPC.
 * Une anomalie de 5 secondes est injectée après "anomaly-after" secondes.
 * Scénarios : tachycardie | hypoxie | chute | none
 */
@Component
public class SensorRunner implements CommandLineRunner {

    @Value("${sensor.host:localhost}") private String host;
    @Value("${sensor.port:9090}") private int port;
    @Value("${sensor.patient-id:1}") private String patientId;
    @Value("${sensor.scenario:tachycardie}") private String scenario;
    @Value("${sensor.anomaly-after:15}") private int anomalyAfter;
    @Value("${sensor.duration:40}") private int duration;

    @Override
    public void run(String... args) throws Exception {
        System.out.printf("Capteur patient=%s -> %s:%d, scénario=%s%n", patientId, host, port, scenario);
        ManagedChannel channel = ManagedChannelBuilder.forAddress(host, port).usePlaintext().build();
        TelemetryServiceGrpc.TelemetryServiceStub stub = TelemetryServiceGrpc.newStub(channel);
        CountDownLatch done = new CountDownLatch(1);

        StreamObserver<VitalSign> out = stub.streamVitals(new StreamObserver<>() {
            @Override public void onNext(StreamSummary s) {
                System.out.printf("Résumé serveur : %d mesures, %d alertes%n", s.getReceived(), s.getAlertsRaised());
            }
            @Override public void onError(Throwable t) {
                System.err.println("Erreur gRPC : " + t.getMessage());
                done.countDown();
            }
            @Override public void onCompleted() { done.countDown(); }
        });

        Random rnd = new Random();
        for (int i = 0; i < duration; i++) {
            boolean anomaly = i >= anomalyAfter && i < anomalyAfter + 5;
            int hr = 70 + rnd.nextInt(10);
            int spo2 = 96 + rnd.nextInt(3);
            boolean fall = false;
            if (anomaly) {
                switch (scenario) {
                    case "tachycardie" -> hr = 145 + rnd.nextInt(15);
                    case "hypoxie" -> spo2 = 82 + rnd.nextInt(5);
                    case "chute" -> fall = true;
                    default -> { }
                }
            }
            VitalSign v = VitalSign.newBuilder()
                    .setPatientId(patientId).setHeartRate(hr).setSpo2(spo2)
                    .setTemperature(36.6 + rnd.nextDouble() * 0.4)
                    .setFallDetected(fall).setTimestamp(System.currentTimeMillis()).build();
            out.onNext(v);
            System.out.printf("[%02d] FC=%d SpO2=%d%s%n", i, hr, spo2, anomaly ? "  <-- ANOMALIE" : "");
            Thread.sleep(1000);
        }
        out.onCompleted();
        done.await(5, TimeUnit.SECONDS);
        channel.shutdown().awaitTermination(5, TimeUnit.SECONDS);
    }
}
EOF

# ------------------------------------------------------------------
# 5. Dockerfiles
# ------------------------------------------------------------------
cat > grpc-service/Dockerfile << 'EOF'
FROM maven:3.9-eclipse-temurin-17 AS build
WORKDIR /app
COPY pom.xml .
COPY src ./src
RUN mvn -q -DskipTests package

FROM eclipse-temurin:17-jre
COPY --from=build /app/target/*.jar /app.jar
EXPOSE 8084 9090
ENTRYPOINT ["java","-jar","/app.jar"]
EOF

cat > sensor-simulator/Dockerfile << 'EOF'
FROM maven:3.9-eclipse-temurin-17 AS build
WORKDIR /app
COPY pom.xml .
COPY src ./src
RUN mvn -q -DskipTests package

FROM eclipse-temurin:17-jre
COPY --from=build /app/target/*.jar /app.jar
ENV SENSOR_HOST=grpc-service
ENTRYPOINT ["java","-jar","/app.jar"]
EOF

rm -rf "$TMP"

echo ""
echo "Fichiers créés. Compilation de vérification (génération du code gRPC)..."
mvn -q -pl grpc-service,sensor-simulator -DskipTests package
echo "OK : gRPC et capteur compilés."
echo "Terminal 1 : mvn -pl grpc-service spring-boot:run"
echo "Terminal 2 : mvn -pl sensor-simulator spring-boot:run"
