package tn.enicar.health.soap_service.ws;

import java.time.LocalDate;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.atomic.AtomicLong;
import org.springframework.ws.server.endpoint.annotation.Endpoint;
import org.springframework.ws.server.endpoint.annotation.PayloadRoot;
import org.springframework.ws.server.endpoint.annotation.RequestPayload;
import org.springframework.ws.server.endpoint.annotation.ResponsePayload;
import tn.enicar.health.soap_service.ws.Messages.*;

@Endpoint
public class CnamEndpoint {
    private static final String NS = "http://enicar.tn/health/cnam";

    record Acte(String libelle, double tarif, int taux) {}

    // Actes cotés en lettres-clés (simulation)
    private static final Map<String, Acte> ACTES = Map.of(
            "C", new Acte("Consultation médecine générale", 25.0, 80),
            "CS", new Acte("Consultation spécialiste", 50.0, 80),
            "K", new Acte("Acte chirurgical courant", 120.0, 80),
            "B", new Acte("Analyse biologique", 40.0, 50),
            "Z", new Acte("Radiologie", 60.0, 50));

    // Statut des droits par vignette CNAM
    private static final Map<String, String> ASSURES = Map.of(
            "CNAM-1001", "ACTIF", "CNAM-1002", "ACTIF", "CNAM-1003", "EXPIRE");

    private final Map<String, List<Feuille>> historique = new ConcurrentHashMap<>();
    private final AtomicLong seq = new AtomicLong(5000);

    public CnamEndpoint() {
        for (String n : List.of("CNAM-1001", "CNAM-1002", "CNAM-1003")) historique.put(n, new ArrayList<>());
        historique.get("CNAM-1001").add(build("CNAM-1001", "CS", "Dr Hammami", LocalDate.now().minusDays(20).toString()));
        historique.get("CNAM-1002").add(build("CNAM-1002", "C", "Dr Jlassi", LocalDate.now().minusDays(5).toString()));
    }

    /** Retourne null si la prise en charge est possible, sinon le motif de refus. */
    private String controle(String num, String code) {
        String statut = ASSURES.get(num);
        if (statut == null) return "Assuré inconnu";
        if (!statut.equals("ACTIF")) return "Droits expirés";
        if (!ACTES.containsKey(code)) return "Acte non coté : " + code;
        return null;
    }

    private Feuille build(String num, String code, String medecin, String date) {
        Acte a = ACTES.get(code);
        Feuille f = new Feuille();
        f.numero = "FS-" + seq.incrementAndGet();
        f.numCnam = num;
        f.codeActe = code;
        f.libelle = a.libelle();
        f.medecin = medecin;
        f.date = date;
        f.montant = a.tarif();
        f.tauxRemboursement = a.taux();
        f.montantRembourse = a.tarif() * a.taux() / 100.0;
        f.statut = "CERTIFIEE";
        return f;
    }

    @PayloadRoot(namespace = NS, localPart = "VerifierDroitsCNAMRequest")
    @ResponsePayload
    public VerifierDroitsResponse verifierDroits(@RequestPayload VerifierDroitsRequest req) {
        VerifierDroitsResponse r = new VerifierDroitsResponse();
        String refus = controle(req.numCnam, req.codeActe);
        r.droitsOuverts = refus == null;
        r.tauxRemboursement = refus == null ? ACTES.get(req.codeActe).taux() : 0;
        r.motif = refus == null ? "Droits ouverts" : refus;
        return r;
    }

    @PayloadRoot(namespace = NS, localPart = "EmettreFeuilleDeSoinsRequest")
    @ResponsePayload
    public EmettreFeuilleResponse emettreFeuille(@RequestPayload EmettreFeuilleRequest req) {
        EmettreFeuilleResponse r = new EmettreFeuilleResponse();
        String refus = controle(req.numCnam, req.codeActe);
        if (refus != null) {
            r.accepte = false;
            r.motif = refus;
            return r;
        }
        Feuille f = build(req.numCnam, req.codeActe, req.medecin, LocalDate.now().toString());
        historique.get(req.numCnam).add(f);
        r.accepte = true;
        r.motif = "Feuille de soins certifiée";
        r.feuille = f;
        return r;
    }

    @PayloadRoot(namespace = NS, localPart = "ConsulterHistoriqueRequest")
    @ResponsePayload
    public HistoriqueResponse consulterHistorique(@RequestPayload HistoriqueRequest req) {
        HistoriqueResponse r = new HistoriqueResponse();
        r.feuille = new ArrayList<>(historique.getOrDefault(req.numCnam, List.of()));
        return r;
    }
}
