#!/bin/bash
# À lancer depuis la racine du projet : /c/dev/smart-healthcare
set -e
[ -d graphql-service ] || { echo "Lancez ce script depuis la racine (dossier contenant graphql-service)"; exit 1; }

B=graphql-service/src/main
P=$B/java/tn/enicar/health/graphql_service
mkdir -p $P $B/resources/graphql contracts

# 1. Propriétés
if ! grep -q "spring.graphql.graphiql.enabled" $B/resources/application.properties; then
  printf "\nspring.graphql.graphiql.enabled=true\nspring.graphql.path=/graphql\n" >> $B/resources/application.properties
fi

# 2. Schéma GraphQL (SDL)
cat > $B/resources/graphql/schema.graphqls << 'EOF'
enum Risque { FAIBLE MOYEN ELEVE }

type Patient {
  id: ID!
  nom: String!
  prenom: String!
  age: Int!
  service: String!
  pathologie: String!
  risque: Risque!
  numCnam: String!
  constantes(limit: Int = 1): [Constante!]!
  alertes(limit: Int = 5): [Alerte!]!
  traitement: [String!]!
  historiqueSoins(limit: Int = 10): [Soin!]!
}

type Constante {
  timestamp: String!
  frequenceCardiaque: Int!
  spo2: Int!
  temperature: Float!
}

type Alerte {
  id: ID!
  type: String!
  severite: String!
  message: String
  timestamp: String!
}

type Soin {
  date: String!
  acte: String!
  medecin: String!
}

type Query {
  patient(id: ID!): Patient
  patients(service: String, pathologie: String, risque: Risque): [Patient!]!
}

type Mutation {
  ajouterAlerte(patientId: ID!, type: String!, severite: String!, message: String): Alerte!
}
EOF
cp $B/resources/graphql/schema.graphqls contracts/schema.graphqls

# 3. Modèle
cat > $P/Models.java << 'EOF'
package tn.enicar.health.graphql_service;

public final class Models {
    private Models() {}
    public record Patient(Long id, String nom, String prenom, int age, String service,
                          String pathologie, String risque, String numCnam) {}
    public record Constante(String timestamp, int frequenceCardiaque, int spo2, double temperature) {}
    public record Alerte(String id, String type, String severite, String message, String timestamp) {}
    public record Soin(String date, String acte, String medecin) {}
}
EOF

# 4. Contrôleur GraphQL + données de démo
cat > $P/DashboardController.java << 'EOF'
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
EOF

# 5. Dockerfile
cat > graphql-service/Dockerfile << 'EOF'
FROM maven:3.9-eclipse-temurin-17 AS build
WORKDIR /app
COPY pom.xml .
COPY src ./src
RUN mvn -q -DskipTests package

FROM eclipse-temurin:17-jre
COPY --from=build /app/target/*.jar /app.jar
EXPOSE 8083
ENTRYPOINT ["java","-jar","/app.jar"]
EOF

echo ""
echo "Fichiers créés. Compilation de vérification..."
mvn -q -pl graphql-service -DskipTests package
echo "OK : service GraphQL compilé. Lancez : mvn -pl graphql-service spring-boot:run"
