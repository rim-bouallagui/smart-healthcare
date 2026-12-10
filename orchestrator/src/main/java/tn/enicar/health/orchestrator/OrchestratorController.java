package tn.enicar.health.orchestrator;

import java.util.List;
import java.util.Map;
import java.util.UUID;
import org.springframework.http.MediaType;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.servlet.mvc.method.annotation.SseEmitter;

@RestController
@RequestMapping("/api")
public class OrchestratorController {

    private final OrchestrationService service;

    public OrchestratorController(OrchestrationService service) {
        this.service = service;
    }

    /** Historique des interventions (la plus récente en premier). */
    @GetMapping("/interventions")
    public List<Map<String, Object>> interventions() {
        return service.getInterventions();
    }

    /** Flux temps réel (Server-Sent Events) pour le tableau de bord du médecin. */
    @GetMapping(value = "/alerts/stream", produces = MediaType.TEXT_EVENT_STREAM_VALUE)
    public SseEmitter stream() {
        return service.subscribe();
    }

    /** Déclenche le workflow à la main (démo / test sans capteur). */
    @PostMapping("/simulate/{patientId}")
    public Map<String, Object> simulate(@PathVariable String patientId,
                                        @RequestParam(defaultValue = "TACHYCARDIE") String type) {
        int hr = type.equals("TACHYCARDIE") ? 152 : type.equals("BRADYCARDIE") ? 35 : 80;
        int spo2 = type.equals("HYPOXIE") ? 84 : 97;
        return service.handleAlert(UUID.randomUUID().toString(), patientId, type, hr, spo2);
    }
}
