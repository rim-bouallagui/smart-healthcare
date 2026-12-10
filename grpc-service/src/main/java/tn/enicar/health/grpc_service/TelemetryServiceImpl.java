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
