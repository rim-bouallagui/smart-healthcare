package tn.enicar.health.graphql_service;

public final class Models {
    private Models() {}
    public record Patient(Long id, String nom, String prenom, int age, String service,
                          String pathologie, String risque, String numCnam) {}
    public record Constante(String timestamp, int frequenceCardiaque, int spo2, double temperature) {}
    public record Alerte(String id, String type, String severite, String message, String timestamp) {}
    public record Soin(String date, String acte, String medecin) {}
}
