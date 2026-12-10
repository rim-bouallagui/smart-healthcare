package tn.enicar.health.sensor_simulator;

import io.grpc.ManagedChannel;
import io.grpc.ManagedChannelBuilder;
import io.grpc.stub.StreamObserver;
import java.util.Random;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.CommandLineRunner;
import org.springframework.stereotype.Component;
import tn.enicar.health.telemetry.*;

/**
 * Capteur IoT virtuel : envoie 1 mesure/seconde au service gRPC.
 * Une anomalie de 5 secondes est injectée après "anomaly-after" secondes.
 * Scénarios : tachycardie | hypoxie | chute | none
 */
@Component
public class SensorRunner implements CommandLineRunner {

    @Value("${sensor.host:localhost}") private String host;
    @Value("${sensor.port:9090}") private int port;
    @Value("${sensor.patient-id:1}") private String patientId;
    @Value("${sensor.scenario:tachycardie}") private String scenario;
    @Value("${sensor.anomaly-after:15}") private int anomalyAfter;
    @Value("${sensor.duration:40}") private int duration;

    @Override
    public void run(String... args) throws Exception {
        System.out.printf("Capteur patient=%s -> %s:%d, scénario=%s%n", patientId, host, port, scenario);
        ManagedChannel channel = ManagedChannelBuilder.forAddress(host, port).usePlaintext().build();
        TelemetryServiceGrpc.TelemetryServiceStub stub = TelemetryServiceGrpc.newStub(channel);
        CountDownLatch done = new CountDownLatch(1);

        StreamObserver<VitalSign> out = stub.streamVitals(new StreamObserver<>() {
            @Override public void onNext(StreamSummary s) {
                System.out.printf("Résumé serveur : %d mesures, %d alertes%n", s.getReceived(), s.getAlertsRaised());
            }
            @Override public void onError(Throwable t) {
                System.err.println("Erreur gRPC : " + t.getMessage());
                done.countDown();
            }
            @Override public void onCompleted() { done.countDown(); }
        });

        Random rnd = new Random();
        for (int i = 0; i < duration; i++) {
            boolean anomaly = i >= anomalyAfter && i < anomalyAfter + 5;
            int hr = 70 + rnd.nextInt(10);
            int spo2 = 96 + rnd.nextInt(3);
            boolean fall = false;
            if (anomaly) {
                switch (scenario) {
                    case "tachycardie" -> hr = 145 + rnd.nextInt(15);
                    case "hypoxie" -> spo2 = 82 + rnd.nextInt(5);
                    case "chute" -> fall = true;
                    default -> { }
                }
            }
            VitalSign v = VitalSign.newBuilder()
                    .setPatientId(patientId).setHeartRate(hr).setSpo2(spo2)
                    .setTemperature(36.6 + rnd.nextDouble() * 0.4)
                    .setFallDetected(fall).setTimestamp(System.currentTimeMillis()).build();
            out.onNext(v);
            System.out.printf("[%02d] FC=%d SpO2=%d%s%n", i, hr, spo2, anomaly ? "  <-- ANOMALIE" : "");
            Thread.sleep(1000);
        }
        out.onCompleted();
        done.await(5, TimeUnit.SECONDS);
        channel.shutdown().awaitTermination(5, TimeUnit.SECONDS);
    }
}
