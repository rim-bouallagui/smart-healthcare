#!/bin/bash
# À lancer depuis la racine du projet : /c/dev/smart-healthcare
set -e
[ -d rest-service ] || { echo "Lancez ce script depuis la racine (dossier contenant rest-service)"; exit 1; }

P=rest-service/src/main/java/tn/enicar/health/rest_service

# 1. springdoc (version selon Spring Boot)
BOOT=$(sed -n '/<parent>/,/<\/parent>/p' rest-service/pom.xml | sed -n 's:.*<version>\(.*\)</version>.*:\1:p' | head -1)
case "$BOOT" in 4*) V=3.0.0 ;; *) V=2.8.9 ;; esac
echo "Spring Boot $BOOT -> springdoc $V"
if ! grep -q springdoc rest-service/pom.xml; then
  sed -i "s#</dependencies>#<dependency><groupId>org.springdoc</groupId><artifactId>springdoc-openapi-starter-webmvc-ui</artifactId><version>$V</version></dependency></dependencies>#" rest-service/pom.xml
fi

# 2. Modèle
cat > $P/Models.java << 'EOF'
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
EOF

# 3. Données de démo
cat > $P/DataStore.java << 'EOF'
package tn.enicar.health.rest_service;

import java.time.LocalDate;
import java.time.LocalDateTime;
import java.time.LocalTime;
import java.util.List;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.atomic.AtomicLong;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Component;
import org.springframework.web.server.ResponseStatusException;
import tn.enicar.health.rest_service.Models.*;

@Component
public class DataStore {
    public final Map<Long, Patient> patients = new ConcurrentHashMap<>();
    public final Map<Long, Creneau> creneaux = new ConcurrentHashMap<>();
    public final Map<Long, RendezVous> rdvs = new ConcurrentHashMap<>();
    public final Map<Long, Ordonnance> ordonnances = new ConcurrentHashMap<>();
    public final AtomicLong seq = new AtomicLong(100);

    public static ResponseStatusException err(HttpStatus s, String m) {
        return new ResponseStatusException(s, m);
    }

    public DataStore() {
        patients.put(1L, new Patient(1L, "Ben Ali", "Sami", "sami@mail.tn", "20111222", "Tunis", "CNAM-1001"));
        patients.put(2L, new Patient(2L, "Trabelsi", "Leila", "leila@mail.tn", "22333444", "Ariana", "CNAM-1002"));
        patients.put(3L, new Patient(3L, "Gharbi", "Omar", "omar@mail.tn", "55666777", "Ben Arous", "CNAM-1003"));

        String[][] docs = {{"Dr Hammami", "Cardiologie"}, {"Dr Jlassi", "Médecine générale"}};
        LocalDateTime base = LocalDate.now().plusDays(1).atTime(LocalTime.of(9, 0));
        for (long i = 1; i <= 6; i++) {
            String[] d = docs[(int) (i % 2)];
            creneaux.put(i, new Creneau(i, d[0], d[1], base.plusMinutes(30 * (i - 1)), true));
        }

        ordonnances.put(1L, new Ordonnance(1L, 1L, "Dr Hammami", LocalDate.now().minusDays(20), List.of("Bisoprolol 5mg", "Aspirine 100mg")));
        ordonnances.put(2L, new Ordonnance(2L, 2L, "Dr Jlassi", LocalDate.now().minusDays(5), List.of("Paracétamol 1g")));
    }
}
EOF

# 4. Contrôleurs
cat > $P/PatientController.java << 'EOF'
package tn.enicar.health.rest_service;

import java.util.Collection;
import org.springframework.http.HttpStatus;
import org.springframework.web.bind.annotation.*;
import tn.enicar.health.rest_service.Models.Patient;
import static tn.enicar.health.rest_service.DataStore.err;

@RestController
@RequestMapping("/api/patients")
public class PatientController {
    private final DataStore store;
    public PatientController(DataStore store) { this.store = store; }

    @GetMapping
    public Collection<Patient> all() { return store.patients.values(); }

    @GetMapping("/{id}")
    public Patient get(@PathVariable Long id) {
        Patient p = store.patients.get(id);
        if (p == null) throw err(HttpStatus.NOT_FOUND, "Patient introuvable");
        return p;
    }

    @PutMapping("/{id}")
    public Patient update(@PathVariable Long id, @RequestBody Patient in) {
        Patient old = get(id);
        Patient upd = new Patient(id, in.nom(), in.prenom(), in.email(),
                in.telephone(), in.adresse(), old.numCnam());
        store.patients.put(id, upd);
        return upd;
    }
}
EOF

cat > $P/CreneauController.java << 'EOF'
package tn.enicar.health.rest_service;

import java.util.Comparator;
import java.util.List;
import org.springframework.web.bind.annotation.*;
import tn.enicar.health.rest_service.Models.Creneau;

@RestController
@RequestMapping("/api/creneaux")
public class CreneauController {
    private final DataStore store;
    public CreneauController(DataStore store) { this.store = store; }

    @GetMapping
    public List<Creneau> list(@RequestParam(required = false) Boolean disponible) {
        return store.creneaux.values().stream()
                .filter(c -> disponible == null || c.disponible() == disponible)
                .sorted(Comparator.comparing(Creneau::debut)).toList();
    }
}
EOF

cat > $P/OrdonnanceController.java << 'EOF'
package tn.enicar.health.rest_service;

import java.util.List;
import org.springframework.web.bind.annotation.*;
import tn.enicar.health.rest_service.Models.Ordonnance;

@RestController
@RequestMapping("/api/ordonnances")
public class OrdonnanceController {
    private final DataStore store;
    public OrdonnanceController(DataStore store) { this.store = store; }

    @GetMapping
    public List<Ordonnance> list(@RequestParam(required = false) Long patientId) {
        return store.ordonnances.values().stream()
                .filter(o -> patientId == null || o.patientId().equals(patientId)).toList();
    }
}
EOF

cat > $P/RendezVousController.java << 'EOF'
package tn.enicar.health.rest_service;

import jakarta.validation.Valid;
import jakarta.validation.constraints.NotNull;
import java.util.Comparator;
import java.util.List;
import org.springframework.http.HttpStatus;
import org.springframework.web.bind.annotation.*;
import tn.enicar.health.rest_service.Models.*;
import static tn.enicar.health.rest_service.DataStore.err;

@RestController
@RequestMapping("/api/rendezvous")
public class RendezVousController {
    private final DataStore store;
    public RendezVousController(DataStore store) { this.store = store; }

    public record RdvRequest(@NotNull Long patientId, @NotNull Long creneauId, String motif) {}
    public record UrgenceRequest(@NotNull Long patientId, String motif) {}

    @GetMapping
    public List<RendezVous> list(@RequestParam(required = false) Long patientId) {
        return store.rdvs.values().stream()
                .filter(r -> patientId == null || r.patientId().equals(patientId))
                .sorted(Comparator.comparing(RendezVous::id)).toList();
    }

    @GetMapping("/{id}")
    public RendezVous get(@PathVariable Long id) {
        RendezVous r = store.rdvs.get(id);
        if (r == null) throw err(HttpStatus.NOT_FOUND, "Rendez-vous introuvable");
        return r;
    }

    @PostMapping
    @ResponseStatus(HttpStatus.CREATED)
    public RendezVous create(@Valid @RequestBody RdvRequest req) {
        return book(req.patientId(), req.creneauId(), req.motif(), false);
    }

    /** Utilisé par l'orchestrateur : réserve le premier créneau libre. */
    @PostMapping("/urgence")
    @ResponseStatus(HttpStatus.CREATED)
    public RendezVous urgence(@Valid @RequestBody UrgenceRequest req) {
        Creneau c = store.creneaux.values().stream().filter(Creneau::disponible)
                .min(Comparator.comparing(Creneau::debut))
                .orElseThrow(() -> err(HttpStatus.CONFLICT, "Aucun créneau disponible"));
        return book(req.patientId(), c.id(), req.motif(), true);
    }

    @PutMapping("/{id}")
    public RendezVous update(@PathVariable Long id, @Valid @RequestBody RdvRequest req) {
        RendezVous old = get(id);
        if (!req.creneauId().equals(old.creneauId())) {
            take(req.creneauId());
            release(old.creneauId());
        }
        RendezVous upd = new RendezVous(id, old.patientId(), req.creneauId(),
                req.motif(), "CONFIRME", old.urgence());
        store.rdvs.put(id, upd);
        return upd;
    }

    @DeleteMapping("/{id}")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public void delete(@PathVariable Long id) {
        RendezVous r = get(id);
        store.rdvs.remove(id);
        release(r.creneauId());
    }

    private RendezVous book(Long patientId, Long creneauId, String motif, boolean urgence) {
        if (!store.patients.containsKey(patientId)) throw err(HttpStatus.NOT_FOUND, "Patient introuvable");
        Creneau c = take(creneauId);
        RendezVous r = new RendezVous(store.seq.incrementAndGet(), patientId, c.id(), motif, "CONFIRME", urgence);
        store.rdvs.put(r.id(), r);
        return r;
    }

    private Creneau take(Long creneauId) {
        Creneau c = store.creneaux.get(creneauId);
        if (c == null) throw err(HttpStatus.NOT_FOUND, "Créneau introuvable");
        if (!c.disponible()) throw err(HttpStatus.CONFLICT, "Créneau déjà réservé");
        store.creneaux.put(c.id(), new Creneau(c.id(), c.medecin(), c.specialite(), c.debut(), false));
        return c;
    }

    private void release(Long creneauId) {
        Creneau c = store.creneaux.get(creneauId);
        if (c != null) store.creneaux.put(c.id(), new Creneau(c.id(), c.medecin(), c.specialite(), c.debut(), true));
    }
}
EOF

# 5. Dockerfile
cat > rest-service/Dockerfile << 'EOF'
FROM maven:3.9-eclipse-temurin-17 AS build
WORKDIR /app
COPY pom.xml .
COPY src ./src
RUN mvn -q -DskipTests package

FROM eclipse-temurin:17-jre
COPY --from=build /app/target/*.jar /app.jar
EXPOSE 8082
ENTRYPOINT ["java","-jar","/app.jar"]
EOF

echo ""
echo "Fichiers créés. Compilation de vérification..."
mvn -q -pl rest-service -DskipTests package
echo "OK : service REST compilé. Lancez : mvn -pl rest-service spring-boot:run"
