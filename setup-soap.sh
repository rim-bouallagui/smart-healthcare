#!/bin/bash
# À lancer depuis la racine du projet : /c/dev/smart-healthcare
set -e
[ -d soap-service ] || { echo "Lancez ce script depuis la racine (dossier contenant soap-service)"; exit 1; }

B=soap-service/src/main
P=$B/java/tn/enicar/health/soap_service/ws
mkdir -p $P $B/resources/xsd contracts

# 1. Dépendances : JAXB, wsdl4j et le starter web utilisé par rest-service
STARTER=$(grep -o 'spring-boot-starter-web[a-z]*' rest-service/pom.xml | grep -v webservices | head -1)
[ -z "$STARTER" ] && STARTER=spring-boot-starter-web
echo "Starter web détecté : $STARTER"
if ! grep -q "jaxb-runtime" soap-service/pom.xml; then
  EXTRA="<dependency><groupId>org.glassfish.jaxb</groupId><artifactId>jaxb-runtime</artifactId></dependency><dependency><groupId>wsdl4j</groupId><artifactId>wsdl4j</artifactId></dependency>"
  if ! grep -q "<artifactId>$STARTER</artifactId>" soap-service/pom.xml; then
    EXTRA="$EXTRA<dependency><groupId>org.springframework.boot</groupId><artifactId>$STARTER</artifactId></dependency>"
  fi
  sed -i "s#</dependencies>#$EXTRA</dependencies>#" soap-service/pom.xml
fi

# 2. Propriétés
if ! grep -q "spring.ws.servlet.path" $B/resources/application.properties; then
  printf "\nspring.ws.servlet.path=/ws\n" >> $B/resources/application.properties
fi

# 3. Contrat XSD
cat > $B/resources/xsd/cnam.xsd << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<xs:schema xmlns:xs="http://www.w3.org/2001/XMLSchema"
           xmlns:tns="http://enicar.tn/health/cnam"
           targetNamespace="http://enicar.tn/health/cnam"
           elementFormDefault="qualified">

  <!-- verifierDroitsCNAM -->
  <xs:element name="VerifierDroitsCNAMRequest">
    <xs:complexType><xs:sequence>
      <xs:element name="numCnam" type="xs:string"/>
      <xs:element name="codeActe" type="xs:string"/>
    </xs:sequence></xs:complexType>
  </xs:element>
  <xs:element name="VerifierDroitsCNAMResponse">
    <xs:complexType><xs:sequence>
      <xs:element name="droitsOuverts" type="xs:boolean"/>
      <xs:element name="tauxRemboursement" type="xs:int"/>
      <xs:element name="motif" type="xs:string"/>
    </xs:sequence></xs:complexType>
  </xs:element>

  <!-- emettreFeuilleDeSoins -->
  <xs:element name="EmettreFeuilleDeSoinsRequest">
    <xs:complexType><xs:sequence>
      <xs:element name="numCnam" type="xs:string"/>
      <xs:element name="codeActe" type="xs:string"/>
      <xs:element name="medecin" type="xs:string"/>
    </xs:sequence></xs:complexType>
  </xs:element>
  <xs:element name="EmettreFeuilleDeSoinsResponse">
    <xs:complexType><xs:sequence>
      <xs:element name="accepte" type="xs:boolean"/>
      <xs:element name="motif" type="xs:string"/>
      <xs:element name="feuille" type="tns:FeuilleDeSoins" minOccurs="0"/>
    </xs:sequence></xs:complexType>
  </xs:element>

  <!-- consulterHistorique -->
  <xs:element name="ConsulterHistoriqueRequest">
    <xs:complexType><xs:sequence>
      <xs:element name="numCnam" type="xs:string"/>
    </xs:sequence></xs:complexType>
  </xs:element>
  <xs:element name="ConsulterHistoriqueResponse">
    <xs:complexType><xs:sequence>
      <xs:element name="feuille" type="tns:FeuilleDeSoins" minOccurs="0" maxOccurs="unbounded"/>
    </xs:sequence></xs:complexType>
  </xs:element>

  <xs:complexType name="FeuilleDeSoins">
    <xs:sequence>
      <xs:element name="numero" type="xs:string"/>
      <xs:element name="numCnam" type="xs:string"/>
      <xs:element name="codeActe" type="xs:string"/>
      <xs:element name="libelle" type="xs:string"/>
      <xs:element name="medecin" type="xs:string"/>
      <xs:element name="date" type="xs:string"/>
      <xs:element name="montant" type="xs:double"/>
      <xs:element name="tauxRemboursement" type="xs:int"/>
      <xs:element name="montantRembourse" type="xs:double"/>
      <xs:element name="statut" type="xs:string"/>
    </xs:sequence>
  </xs:complexType>
</xs:schema>
EOF
cp $B/resources/xsd/cnam.xsd contracts/cnam.xsd

# 4. Classes JAXB
cat > $P/package-info.java << 'EOF'
@XmlSchema(namespace = "http://enicar.tn/health/cnam", elementFormDefault = XmlNsForm.QUALIFIED)
package tn.enicar.health.soap_service.ws;

import jakarta.xml.bind.annotation.XmlNsForm;
import jakarta.xml.bind.annotation.XmlSchema;
EOF

cat > $P/Messages.java << 'EOF'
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
EOF

# 5. Configuration (WSDL généré automatiquement à partir du XSD)
cat > $P/WebServiceConfig.java << 'EOF'
package tn.enicar.health.soap_service.ws;

import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.core.io.ClassPathResource;
import org.springframework.ws.config.annotation.EnableWs;
import org.springframework.ws.wsdl.wsdl11.DefaultWsdl11Definition;
import org.springframework.xml.xsd.SimpleXsdSchema;
import org.springframework.xml.xsd.XsdSchema;

@EnableWs
@Configuration
public class WebServiceConfig {

    @Bean
    public XsdSchema cnamSchema() {
        return new SimpleXsdSchema(new ClassPathResource("xsd/cnam.xsd"));
    }

    // Bean "cnam" => WSDL disponible sur /ws/cnam.wsdl
    @Bean(name = "cnam")
    public DefaultWsdl11Definition cnamWsdl(XsdSchema cnamSchema) {
        DefaultWsdl11Definition wsdl = new DefaultWsdl11Definition();
        wsdl.setPortTypeName("CnamPort");
        wsdl.setLocationUri("/ws");
        wsdl.setTargetNamespace("http://enicar.tn/health/cnam");
        wsdl.setSchema(cnamSchema);
        return wsdl;
    }
}
EOF

# 6. Endpoint SOAP (logique métier simulée)
cat > $P/CnamEndpoint.java << 'EOF'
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
EOF

# 7. Dockerfile
cat > soap-service/Dockerfile << 'EOF'
FROM maven:3.9-eclipse-temurin-17 AS build
WORKDIR /app
COPY pom.xml .
COPY src ./src
RUN mvn -q -DskipTests package

FROM eclipse-temurin:17-jre
COPY --from=build /app/target/*.jar /app.jar
EXPOSE 8081
ENTRYPOINT ["java","-jar","/app.jar"]
EOF

echo ""
echo "Fichiers créés. Compilation de vérification..."
mvn -q -pl soap-service -DskipTests package
echo "OK : service SOAP compilé. Lancez : mvn -pl soap-service spring-boot:run"
