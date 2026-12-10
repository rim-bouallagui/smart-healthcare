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
