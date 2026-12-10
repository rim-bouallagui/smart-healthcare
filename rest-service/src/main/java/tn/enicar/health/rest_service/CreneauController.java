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
