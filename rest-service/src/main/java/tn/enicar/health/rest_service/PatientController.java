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
