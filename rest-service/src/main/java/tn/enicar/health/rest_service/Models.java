package tn.enicar.health.rest_service;

import java.time.LocalDate;
import java.time.LocalDateTime;
import java.util.List;

public final class Models {
    private Models() {}
    public record Patient(Long id, String nom, String prenom, String email,
                          String telephone, String adresse, String numCnam) {}
    public record Creneau(Long id, String medecin, String specialite,
                          LocalDateTime debut, boolean disponible) {}
    public record RendezVous(Long id, Long patientId, Long creneauId, String motif,
                             String statut, boolean urgence) {}
    public record Ordonnance(Long id, Long patientId, String medecin,
                             LocalDate date, List<String> medicaments) {}
}
