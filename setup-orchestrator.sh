#!/bin/bash
# À lancer depuis la racine du projet : /c/dev/smart-healthcare
# Crée l'orchestrateur (gRPC -> REST -> SOAP -> REST -> GraphQL) + start-all.sh / stop-all.sh
set -e
[ -d orchestrator ] || { echo "Lancez ce script depuis la racine (dossier contenant orchestrator)"; exit 1; }

# ------------------------------------------------------------------
# 1. Dépendances gRPC client (versions épinglées, cf. conflit Spring Boot 4)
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
    <dependency><groupId>io.grpc</groupId><artifactId>grpc-netty-shaded</artifactId><version>1.68.2</version></dependency>
    <dependency><groupId>io.grpc</groupId><artifactId>grpc-protobuf</artifactId><version>1.68.2</version></dependency>
    <dependency><groupId>io.grpc</groupId><artifactId>grpc-stub</artifactId><version>1.68.2</version></dependency>
    <dependency><groupId>io.grpc</groupId><artifactId>grpc-api</artifactId><version>1.68.2</version></dependency>
    <dependency><groupId>io.grpc</groupId><artifactId>grpc-core</artifactId><version>1.68.2</version></dependency>
    <dependency><groupId>io.grpc</groupId><artifactId>grpc-context</artifactId><version>1.68.2</version></dependency>
    <dependency><groupId>io.grpc</groupId><artifactId>grpc-util</artifactId><version>1.68.2</version></dependency>
    <dependency><groupId>io.grpc</groupId><artifactId>grpc-protobuf-lite</artifactId><version>1.68.2</version></dependency>
    <dependency><groupId>com.google.protobuf</groupId><artifactId>protobuf-java</artifactId><version>3.25.5</version></dependency>
    <dependency><groupId>org.apache.tomcat</groupId><artifactId>annotations-api</artifactId><version>6.0.53</version><scope>provided</scope></dependency>
EOF

if ! grep -q "protobuf-maven-plugin" orchestrator/pom.xml; then
  sed -i '0,/<dependencies>/{/<dependencies>/r '$TMP'/deps.txt
}' orchestrator/pom.xml
  sed -i '0,/<plugins>/{/<plugins>/r '$TMP'/plugin.txt
}' orchestrator/pom.xml
  sed -i '0,/<build>/{/<build>/r '$TMP'/ext.txt
}' orchestrator/pom.xml
fi
mkdir -p orchestrator/src/main/proto
cp contracts/telemetry.proto orchestrator/src/main/proto/telemetry.proto
rm -rf "$TMP"

# ------------------------------------------------------------------
# 2. Code de l'orchestrateur
# ------------------------------------------------------------------
O=orchestrator/src/main/java/tn/enicar/health/orchestrator
mkdir -p $O

cat > $O/OrchestrationService.java << 'EOF'
package tn.enicar.health.orchestrator;

import java.io.IOException;
import java.io.StringReader;
import java.time.Instant;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.CopyOnWriteArrayList;
import javax.xml.XMLConstants;
import javax.xml.parsers.DocumentBuilderFactory;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.core.ParameterizedTypeReference;
import org.springframework.http.MediaType;
import org.springframework.stereotype.Service;
import org.springframework.web.client.RestClient;
import org.springframework.web.servlet.mvc.method.annotation.SseEmitter;
import org.w3c.dom.Document;
import org.w3c.dom.NodeList;
import org.xml.sax.InputSource;

/**
 * Processus métier : prise en charge automatisée d'une alerte médicale à domicile.
 *  1. Alerte critique reçue            (gRPC)
 *  2. Résolution du patient            (REST)
 *  3. Vérification des droits CNAM     (SOAP)
 *  4. Rendez-vous d'urgence            (REST)
 *  4b. Feuille de soins certifiée      (SOAP)
 *  5. Fiche d'intervention consolidée  (GraphQL)
 */
@Service
public class OrchestrationService {

    private static final Logger log = LoggerFactory.getLogger(OrchestrationService.class);
    private static final String NS = "http://enicar.tn/health/cnam";
    private static final ParameterizedTypeReference<Map<String, Object>> MAP = new ParameterizedTypeReference<>() {};

    private static final String Q_PATIENT = "query($id: ID!) { patient(id: $id) { id nom prenom age service pathologie risque numCnam "
            + "constantes(limit: 3) { timestamp frequenceCardiaque spo2 temperature } "
            + "alertes(limit: 5) { id type severite message timestamp } "
            + "traitement historiqueSoins(limit: 3) { date acte medecin } } }";
    private static final String M_ALERTE = "mutation($pid: ID!, $t: String!, $s: String!, $m: String) { "
            + "ajouterAlerte(patientId: $pid, type: $t, severite: $s, message: $m) { id type severite timestamp } }";

    private final RestClient http;
    private final String restUrl;
    private final String soapUrl;
    private final String graphqlUrl;

    private final List<Map<String, Object>> interventions = new CopyOnWriteArrayList<>();
    private final List<SseEmitter> emitters = new CopyOnWriteArrayList<>();

    public OrchestrationService(RestClient.Builder builder,
                                @Value("${orchestrator.rest-url:http://localhost:8082}") String restUrl,
                                @Value("${orchestrator.soap-url:http://localhost:8081/ws}") String soapUrl,
                                @Value("${orchestrator.graphql-url:http://localhost:8083/graphql}") String graphqlUrl) {
        this.http = builder.build();
        this.restUrl = restUrl;
        this.soapUrl = soapUrl;
        this.graphqlUrl = graphqlUrl;
    }

    public List<Map<String, Object>> getInterventions() {
        return interventions;
    }

    // ------------------------------------------------------------------
    public Map<String, Object> handleAlert(String alertId, String patientId, String type, int hr, int spo2) {
        long t0 = System.currentTimeMillis();
        Map<String, Object> fiche = new LinkedHashMap<>();
        List<Map<String, Object>> steps = new ArrayList<>();
        fiche.put("alerteId", alertId);
        fiche.put("patientId", patientId);
        fiche.put("type", type);
        fiche.put("severite", "CRITICAL");
        fiche.put("frequenceCardiaque", hr);
        fiche.put("spo2", spo2);
        fiche.put("recueLe", Instant.now().toString());
        steps.add(step("1. Alerte critique reçue", "gRPC", "OK", type + " (FC=" + hr + ", SpO2=" + spo2 + ")"));

        // 2. Résolution du patient (REST)
        String numCnam = null;
        try {
            Map<String, Object> p = http.get().uri(restUrl + "/api/patients/" + patientId).retrieve().body(MAP);
            numCnam = (String) p.get("numCnam");
            steps.add(step("2. Résolution du patient", "REST", "OK", p.get("prenom") + " " + p.get("nom") + " (" + numCnam + ")"));
        } catch (Exception e) {
            steps.add(step("2. Résolution du patient", "REST", "ERREUR", e.getMessage()));
        }

        // 3. Droits CNAM (SOAP)
        String acte = (type.equals("TACHYCARDIE") || type.equals("BRADYCARDIE")) ? "CS" : "C";
        boolean droits = false;
        if (numCnam != null) {
            try {
                Map<String, String> r = soap("VerifierDroitsCNAM", Map.of("numCnam", numCnam, "codeActe", acte),
                        "droitsOuverts", "tauxRemboursement", "motif");
                if (r.get("droitsOuverts") == null) throw new IllegalStateException("Réponse SOAP inattendue");
                droits = Boolean.parseBoolean(r.get("droitsOuverts"));
                int taux = Integer.parseInt(r.getOrDefault("tauxRemboursement", "0"));
                Map<String, Object> couv = new LinkedHashMap<>();
                couv.put("numCnam", numCnam);
                couv.put("codeActe", acte);
                couv.put("droitsOuverts", droits);
                couv.put("tauxRemboursement", taux);
                couv.put("motif", r.get("motif"));
                fiche.put("couverture", couv);
                steps.add(step("3. Vérification des droits CNAM", "SOAP", droits ? "OK" : "ATTENTION",
                        r.get("motif") + " (acte " + acte + ", remboursement " + taux + "%)"));
            } catch (Exception e) {
                steps.add(step("3. Vérification des droits CNAM", "SOAP", "ERREUR", e.getMessage()));
            }
        } else {
            steps.add(step("3. Vérification des droits CNAM", "SOAP", "IGNORE", "N° CNAM inconnu"));
        }

        // 4. Rendez-vous d'urgence (REST) : la prise en charge médicale n'est jamais bloquée par les droits
        boolean rdvOk = false;
        try {
            Map<String, Object> rdv = http.post().uri(restUrl + "/api/rendezvous/urgence")
                    .contentType(MediaType.APPLICATION_JSON)
                    .body(Map.of("patientId", Long.valueOf(patientId), "motif", "Alerte " + type))
                    .retrieve().body(MAP);
            fiche.put("rendezVous", rdv);
            rdvOk = true;
            steps.add(step("4. Rendez-vous d'urgence", "REST", "OK", "RDV n°" + rdv.get("id") + ", créneau " + rdv.get("creneauId")));
        } catch (Exception e) {
            steps.add(step("4. Rendez-vous d'urgence", "REST", "ERREUR", e.getMessage()));
        }

        // 4b. Feuille de soins certifiée (SOAP) si droits ouverts
        if (droits) {
            try {
                Map<String, String> r = soap("EmettreFeuilleDeSoins",
                        Map.of("numCnam", numCnam, "codeActe", acte, "medecin", "Urgences"),
                        "accepte", "motif", "numero", "montantRembourse");
                fiche.put("feuilleDeSoins", r);
                steps.add(step("4b. Feuille de soins certifiée", "SOAP", "OK", "N° " + r.get("numero")));
            } catch (Exception e) {
                steps.add(step("4b. Feuille de soins certifiée", "SOAP", "ERREUR", e.getMessage()));
            }
        }

        // 5. Fiche consolidée (GraphQL) : enregistre l'alerte puis récupère le dossier en une requête
        try {
            graphql(M_ALERTE, Map.of("pid", patientId, "t", type, "s", "CRITICAL",
                    "m", "Alerte automatique (FC=" + hr + ", SpO2=" + spo2 + ")"));
            Map<String, Object> data = graphql(Q_PATIENT, Map.of("id", patientId));
            fiche.put("dossier", data.get("patient"));
            steps.add(step("5. Fiche d'intervention consolidée", "GraphQL", "OK", "Dossier médical agrégé"));
        } catch (Exception e) {
            steps.add(step("5. Fiche d'intervention consolidée", "GraphQL", "ERREUR", e.getMessage()));
        }

        fiche.put("statut", !rdvOk ? "ECHEC_PARTIEL" : droits ? "PRISE_EN_CHARGE" : "PRISE_EN_CHARGE_A_REGULARISER");
        fiche.put("etapes", steps);
        fiche.put("dureeMs", System.currentTimeMillis() - t0);

        interventions.add(0, fiche);
        while (interventions.size() > 50) interventions.remove(interventions.size() - 1);
        publish(fiche);
        log.info("Intervention terminée : patient={} type={} statut={} ({} ms)",
                patientId, type, fiche.get("statut"), fiche.get("dureeMs"));
        return fiche;
    }

    // ------------------------------------------------------------------
    private Map<String, Object> step(String etape, String protocole, String statut, String detail) {
        Map<String, Object> s = new LinkedHashMap<>();
        s.put("etape", etape);
        s.put("protocole", protocole);
        s.put("statut", statut);
        s.put("detail", detail);
        return s;
    }

    private Map<String, Object> graphql(String query, Map<String, Object> variables) {
        Map<String, Object> res = http.post().uri(graphqlUrl).contentType(MediaType.APPLICATION_JSON)
                .body(Map.of("query", query, "variables", variables)).retrieve().body(MAP);
        if (res == null) throw new IllegalStateException("Réponse GraphQL vide");
        if (res.get("errors") != null) throw new IllegalStateException("Erreur GraphQL : " + res.get("errors"));
        @SuppressWarnings("unchecked")
        Map<String, Object> data = (Map<String, Object>) res.get("data");
        return data;
    }

    private Map<String, String> soap(String operation, Map<String, String> fields, String... responseTags) throws Exception {
        StringBuilder body = new StringBuilder();
        fields.forEach((k, v) -> body.append("<c:").append(k).append(">").append(escape(v)).append("</c:").append(k).append(">"));
        String xml = "<soapenv:Envelope xmlns:soapenv=\"http://schemas.xmlsoap.org/soap/envelope/\" xmlns:c=\"" + NS + "\">"
                + "<soapenv:Body><c:" + operation + "Request>" + body + "</c:" + operation + "Request></soapenv:Body></soapenv:Envelope>";
        String response = http.post().uri(soapUrl).contentType(MediaType.TEXT_XML).body(xml).retrieve().body(String.class);

        DocumentBuilderFactory f = DocumentBuilderFactory.newInstance();
        f.setNamespaceAware(true);
        f.setFeature(XMLConstants.FEATURE_SECURE_PROCESSING, true);
        Document doc = f.newDocumentBuilder().parse(new InputSource(new StringReader(response)));
        Map<String, String> out = new LinkedHashMap<>();
        for (String tag : responseTags) {
            NodeList nl = doc.getElementsByTagNameNS(NS, tag);
            if (nl.getLength() > 0) out.put(tag, nl.item(0).getTextContent());
        }
        return out;
    }

    private static String escape(String s) {
        return s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;");
    }

    // ---------------- Diffusion temps réel vers le client web (SSE) ----------------
    public SseEmitter subscribe() {
        SseEmitter emitter = new SseEmitter(0L);
        emitters.add(emitter);
        emitter.onCompletion(() -> emitters.remove(emitter));
        emitter.onTimeout(() -> emitters.remove(emitter));
        emitter.onError(t -> emitters.remove(emitter));
        try {
            emitter.send(SseEmitter.event().name("hello").data("connected"));
        } catch (IOException e) {
            emitters.remove(emitter);
        }
        return emitter;
    }

    private void publish(Map<String, Object> fiche) {
        for (SseEmitter e : emitters) {
            try {
                e.send(SseEmitter.event().name("intervention").data(fiche, MediaType.APPLICATION_JSON));
            } catch (Exception ex) {
                emitters.remove(e);
            }
        }
    }
}
EOF

cat > $O/GrpcAlertSubscriber.java << 'EOF'
package tn.enicar.health.orchestrator;

import io.grpc.ManagedChannel;
import io.grpc.ManagedChannelBuilder;
import io.grpc.stub.StreamObserver;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.ScheduledExecutorService;
import java.util.concurrent.TimeUnit;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.DisposableBean;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.CommandLineRunner;
import org.springframework.stereotype.Component;
import tn.enicar.health.telemetry.*;

/** S'abonne au flux gRPC d'alertes et déclenche le workflow pour chaque alerte (reconnexion automatique). */
@Component
public class GrpcAlertSubscriber implements CommandLineRunner, DisposableBean {

    private static final Logger log = LoggerFactory.getLogger(GrpcAlertSubscriber.class);

    private final OrchestrationService service;
    private final String host;
    private final int port;
    private final ExecutorService workers = Executors.newFixedThreadPool(4);
    private final ScheduledExecutorService scheduler = Executors.newSingleThreadScheduledExecutor();
    private ManagedChannel channel;

    public GrpcAlertSubscriber(OrchestrationService service,
                               @Value("${orchestrator.grpc-host:localhost}") String host,
                               @Value("${orchestrator.grpc-port:9090}") int port) {
        this.service = service;
        this.host = host;
        this.port = port;
    }

    @Override
    public void run(String... args) {
        channel = ManagedChannelBuilder.forAddress(host, port).usePlaintext().build();
        subscribe();
    }

    private void subscribe() {
        log.info("Abonnement aux alertes gRPC sur {}:{}", host, port);
        TelemetryServiceGrpc.newStub(channel).subscribeAlerts(AlertFilter.getDefaultInstance(), new StreamObserver<Alert>() {
            @Override
            public void onNext(Alert a) {
                log.warn("Alerte gRPC reçue : {} patient={}", a.getType(), a.getPatientId());
                workers.submit(() -> {
                    try {
                        service.handleAlert(a.getAlertId(), a.getPatientId(), a.getType(),
                                a.getVitals().getHeartRate(), a.getVitals().getSpo2());
                    } catch (Exception e) {
                        log.error("Échec du workflow", e);
                    }
                });
            }

            @Override
            public void onError(Throwable t) {
                log.warn("Flux gRPC interrompu ({}), nouvelle tentative dans 3 s", t.getMessage());
                scheduler.schedule(GrpcAlertSubscriber.this::subscribe, 3, TimeUnit.SECONDS);
            }

            @Override
            public void onCompleted() {
                scheduler.schedule(GrpcAlertSubscriber.this::subscribe, 3, TimeUnit.SECONDS);
            }
        });
    }

    @Override
    public void destroy() {
        workers.shutdownNow();
        scheduler.shutdownNow();
        if (channel != null) channel.shutdownNow();
    }
}
EOF

cat > $O/OrchestratorController.java << 'EOF'
package tn.enicar.health.orchestrator;

import java.util.List;
import java.util.Map;
import java.util.UUID;
import org.springframework.http.MediaType;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.servlet.mvc.method.annotation.SseEmitter;

@RestController
@RequestMapping("/api")
public class OrchestratorController {

    private final OrchestrationService service;

    public OrchestratorController(OrchestrationService service) {
        this.service = service;
    }

    /** Historique des interventions (la plus récente en premier). */
    @GetMapping("/interventions")
    public List<Map<String, Object>> interventions() {
        return service.getInterventions();
    }

    /** Flux temps réel (Server-Sent Events) pour le tableau de bord du médecin. */
    @GetMapping(value = "/alerts/stream", produces = MediaType.TEXT_EVENT_STREAM_VALUE)
    public SseEmitter stream() {
        return service.subscribe();
    }

    /** Déclenche le workflow à la main (démo / test sans capteur). */
    @PostMapping("/simulate/{patientId}")
    public Map<String, Object> simulate(@PathVariable String patientId,
                                        @RequestParam(defaultValue = "TACHYCARDIE") String type) {
        int hr = type.equals("TACHYCARDIE") ? 152 : type.equals("BRADYCARDIE") ? 35 : 80;
        int spo2 = type.equals("HYPOXIE") ? 84 : 97;
        return service.handleAlert(UUID.randomUUID().toString(), patientId, type, hr, spo2);
    }
}
EOF

# ------------------------------------------------------------------
# 3. Dockerfile
# ------------------------------------------------------------------
cat > orchestrator/Dockerfile << 'EOF'
FROM maven:3.9-eclipse-temurin-17 AS build
WORKDIR /app
COPY pom.xml .
COPY src ./src
RUN mvn -q -DskipTests package

FROM eclipse-temurin:17-jre
COPY --from=build /app/target/*.jar /app.jar
ENV ORCHESTRATOR_REST_URL=http://rest-service:8082
ENV ORCHESTRATOR_SOAP_URL=http://soap-service:8081/ws
ENV ORCHESTRATOR_GRAPHQL_URL=http://graphql-service:8083/graphql
ENV ORCHESTRATOR_GRPC_HOST=grpc-service
EXPOSE 8085
ENTRYPOINT ["java","-jar","/app.jar"]
EOF

# ------------------------------------------------------------------
# 4. Scripts pratiques : tout démarrer / tout arrêter
# ------------------------------------------------------------------
cat > start-all.sh << 'EOF'
#!/bin/bash
# Démarre les 5 services en arrière-plan (logs dans ./logs/)
cd "$(dirname "$0")"
mkdir -p logs
echo "Compilation..."
mvn -q -DskipTests -pl rest-service,soap-service,graphql-service,grpc-service,orchestrator package || exit 1
for m in rest-service soap-service graphql-service grpc-service; do
  (cd $m && java -jar target/*.jar > ../logs/$m.log 2>&1 &)
  echo "démarré : $m"
done
echo "Attente de 15 s avant l'orchestrateur..."
sleep 15
(cd orchestrator && java -jar target/*.jar > ../logs/orchestrator.log 2>&1 &)
echo "démarré : orchestrator"
echo ""
echo "REST     http://localhost:8082/swagger-ui.html"
echo "SOAP     http://localhost:8081/ws/cnam.wsdl"
echo "GraphQL  http://localhost:8083/graphiql"
echo "Orchestrateur  http://localhost:8085/api/interventions"
echo "Logs : tail -f logs/orchestrator.log"
EOF

cat > stop-all.sh << 'EOF'
#!/bin/bash
# Arrête tout ce qui écoute sur les ports du projet
for p in 8080 8081 8082 8083 8084 8085 9090; do
  pid=$(netstat -ano | grep ":$p " | grep LISTENING | awk '{print $5}' | head -1)
  if [ -n "$pid" ]; then
    taskkill //PID $pid //F > /dev/null 2>&1 && echo "port $p arrêté (PID $pid)"
  fi
done
EOF

grep -q "^logs/" .gitignore || printf "logs/\n" >> .gitignore

echo ""
echo "Fichiers créés. Compilation de vérification..."
mvn -q -pl orchestrator -DskipTests package
echo "OK : orchestrateur compilé."
echo "Suite : bash stop-all.sh && bash start-all.sh"
