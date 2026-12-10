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
