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
        for (long i = 1; i <= 40; i++) {
            String[] d = docs[(int) (i % 2)];
            creneaux.put(i, new Creneau(i, d[0], d[1], base.plusMinutes(30 * (i - 1)), true));
        }

        ordonnances.put(1L, new Ordonnance(1L, 1L, "Dr Hammami", LocalDate.now().minusDays(20), List.of("Bisoprolol 5mg", "Aspirine 100mg")));
        ordonnances.put(2L, new Ordonnance(2L, 2L, "Dr Jlassi", LocalDate.now().minusDays(5), List.of("Paracétamol 1g")));
    }
}
