package tn.enicar.health.graphql_service;

import java.time.Instant;
import java.time.LocalDate;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.CopyOnWriteArrayList;
import java.util.concurrent.atomic.AtomicLong;
import org.springframework.graphql.data.method.annotation.Argument;
import org.springframework.graphql.data.method.annotation.MutationMapping;
import org.springframework.graphql.data.method.annotation.QueryMapping;
import org.springframework.graphql.data.method.annotation.SchemaMapping;
import org.springframework.stereotype.Controller;
import tn.enicar.health.graphql_service.Models.*;

@Controller
public class DashboardController {

    private final Map<Long, Patient> patients = new LinkedHashMap<>();
    private final Map<Long, List<Constante>> constantes = new LinkedHashMap<>();
    private final Map<Long, List<Alerte>> alertes = new LinkedHashMap<>();
    private final Map<Long, List<String>> traitements = new LinkedHashMap<>();
    private final Map<Long, List<Soin>> soins = new LinkedHashMap<>();
    private final AtomicLong alerteSeq = new AtomicLong(900);

    public DashboardController() {
        patients.put(1L, new Patient(1L, "Ben Ali", "Sami", 61, "Cardiologie", "Insuffisance cardiaque", "ELEVE", "CNAM-1001"));
        patients.put(2L, new Patient(2L, "Trabelsi", "Leila", 34, "Pneumologie", "Asthme", "MOYEN", "CNAM-1002"));
        patients.put(3L, new Patient(3L, "Gharbi", "Omar", 47, "Médecine interne", "Diabète de type 2", "FAIBLE", "CNAM-1003"));

        // Constantes : la plus récente en premier
        constantes.put(1L, new CopyOnWriteArrayList<>(List.of(
                new Constante(Instant.now().toString(), 96, 94, 37.1),
                new Constante(Instant.now().minusSeconds(600).toString(), 92, 95, 37.0))));
        constantes.put(2L, new CopyOnWriteArrayList<>(List.of(
                new Constante(Instant.now().toString(), 78, 96, 36.8))));
        constantes.put(3L, new CopyOnWriteArrayList<>(List.of(
                new Constante(Instant.now().toString(), 70, 98, 36.6))));

        alertes.put(1L, new CopyOnWriteArrayList<>(List.of(
                new Alerte("A-1", "TACHYCARDIE", "MOYENNE", "FC élevée au repos", Instant.now().minusSeconds(86400).toString()))));
        alertes.put(2L, new CopyOnWriteArrayList<>());
        alertes.put(3L, new CopyOnWriteArrayList<>());

        traitements.put(1L, List.of("Bisoprolol 5mg", "Aspirine 100mg"));
        traitements.put(2L, List.of("Ventoline à la demande"));
        traitements.put(3L, List.of("Metformine 850mg"));

        soins.put(1L, List.of(
                new Soin(LocalDate.now().minusDays(20).toString(), "Consultation spécialiste (CS)", "Dr Hammami"),
                new Soin(LocalDate.now().minusDays(90).toString(), "Échographie cardiaque (Z)", "Dr Hammami")));
        soins.put(2L, List.of(new Soin(LocalDate.now().minusDays(5).toString(), "Consultation (C)", "Dr Jlassi")));
        soins.put(3L, List.of(new Soin(LocalDate.now().minusDays(40).toString(), "Analyse biologique (B)", "Dr Jlassi")));
    }

    // ---------- Requêtes ----------
    @QueryMapping
    public Patient patient(@Argument String id) {
        return patients.get(Long.valueOf(id));
    }

    @QueryMapping
    public List<Patient> patients(@Argument String service, @Argument String pathologie, @Argument String risque) {
        return patients.values().stream()
                .filter(p -> service == null || p.service().equalsIgnoreCase(service))
                .filter(p -> pathologie == null || p.pathologie().toLowerCase().contains(pathologie.toLowerCase()))
                .filter(p -> risque == null || p.risque().equals(risque))
                .toList();
    }

    // ---------- Champs imbriqués (résolus à la demande) ----------
    @SchemaMapping(typeName = "Patient")
    public List<Constante> constantes(Patient p, @Argument Integer limit) {
        return constantes.getOrDefault(p.id(), List.of()).stream().limit(limit == null ? 1 : limit).toList();
    }

    @SchemaMapping(typeName = "Patient")
    public List<Alerte> alertes(Patient p, @Argument Integer limit) {
        return alertes.getOrDefault(p.id(), List.of()).stream().limit(limit == null ? 5 : limit).toList();
    }

    @SchemaMapping(typeName = "Patient")
    public List<String> traitement(Patient p) {
        return traitements.getOrDefault(p.id(), List.of());
    }

    @SchemaMapping(typeName = "Patient")
    public List<Soin> historiqueSoins(Patient p, @Argument Integer limit) {
        return soins.getOrDefault(p.id(), List.of()).stream().limit(limit == null ? 10 : limit).toList();
    }

    // ---------- Mutation (utilisée par l'orchestrateur) ----------
    @MutationMapping
    public Alerte ajouterAlerte(@Argument String patientId, @Argument String type,
                                @Argument String severite, @Argument String message) {
        Long id = Long.valueOf(patientId);
        if (!patients.containsKey(id)) throw new IllegalArgumentException("Patient introuvable : " + patientId);
        Alerte a = new Alerte("A-" + alerteSeq.incrementAndGet(), type, severite, message, Instant.now().toString());
        alertes.computeIfAbsent(id, k -> new CopyOnWriteArrayList<>()).add(0, a);
        return a;
    }
}
