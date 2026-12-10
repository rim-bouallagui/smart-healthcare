package tn.enicar.health.soap_service.ws;

import jakarta.xml.bind.annotation.*;
import java.util.ArrayList;
import java.util.List;

public final class Messages {
    private Messages() {}

    @XmlRootElement(name = "VerifierDroitsCNAMRequest")
    @XmlAccessorType(XmlAccessType.FIELD)
    @XmlType(name = "", propOrder = {"numCnam", "codeActe"})
    public static class VerifierDroitsRequest {
        public String numCnam;
        public String codeActe;
    }

    @XmlRootElement(name = "VerifierDroitsCNAMResponse")
    @XmlAccessorType(XmlAccessType.FIELD)
    @XmlType(name = "", propOrder = {"droitsOuverts", "tauxRemboursement", "motif"})
    public static class VerifierDroitsResponse {
        public boolean droitsOuverts;
        public int tauxRemboursement;
        public String motif;
    }

    @XmlRootElement(name = "EmettreFeuilleDeSoinsRequest")
    @XmlAccessorType(XmlAccessType.FIELD)
    @XmlType(name = "", propOrder = {"numCnam", "codeActe", "medecin"})
    public static class EmettreFeuilleRequest {
        public String numCnam;
        public String codeActe;
        public String medecin;
    }

    @XmlRootElement(name = "EmettreFeuilleDeSoinsResponse")
    @XmlAccessorType(XmlAccessType.FIELD)
    @XmlType(name = "", propOrder = {"accepte", "motif", "feuille"})
    public static class EmettreFeuilleResponse {
        public boolean accepte;
        public String motif;
        public Feuille feuille;
    }

    @XmlRootElement(name = "ConsulterHistoriqueRequest")
    @XmlAccessorType(XmlAccessType.FIELD)
    @XmlType(name = "", propOrder = {"numCnam"})
    public static class HistoriqueRequest {
        public String numCnam;
    }

    @XmlRootElement(name = "ConsulterHistoriqueResponse")
    @XmlAccessorType(XmlAccessType.FIELD)
    @XmlType(name = "", propOrder = {"feuille"})
    public static class HistoriqueResponse {
        public List<Feuille> feuille = new ArrayList<>();
    }

    @XmlAccessorType(XmlAccessType.FIELD)
    @XmlType(name = "FeuilleDeSoins", propOrder = {"numero", "numCnam", "codeActe", "libelle", "medecin",
            "date", "montant", "tauxRemboursement", "montantRembourse", "statut"})
    public static class Feuille {
        public String numero;
        public String numCnam;
        public String codeActe;
        public String libelle;
        public String medecin;
        public String date;
        public double montant;
        public int tauxRemboursement;
        public double montantRembourse;
        public String statut;
    }
}
