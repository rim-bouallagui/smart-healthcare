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

    public OrchestrationService(
                                @Value("${orchestrator.rest-url:http://localhost:8082}") String restUrl,
                                @Value("${orchestrator.soap-url:http://localhost:8081/ws}") String soapUrl,
                                @Value("${orchestrator.graphql-url:http://localhost:8083/graphql}") String graphqlUrl) {
        this.http = RestClient.create();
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
