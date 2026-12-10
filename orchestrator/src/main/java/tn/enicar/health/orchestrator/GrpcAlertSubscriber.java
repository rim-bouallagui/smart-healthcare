package tn.enicar.health.orchestrator;

import io.grpc.ManagedChannel;
import io.grpc.ManagedChannelBuilder;
import io.grpc.stub.StreamObserver;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.ScheduledExecutorService;
import java.util.concurrent.TimeUnit;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.DisposableBean;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.CommandLineRunner;
import org.springframework.stereotype.Component;
import tn.enicar.health.telemetry.*;

/** S'abonne au flux gRPC d'alertes et déclenche le workflow pour chaque alerte (reconnexion automatique). */
@Component
public class GrpcAlertSubscriber implements CommandLineRunner, DisposableBean {

    private static final Logger log = LoggerFactory.getLogger(GrpcAlertSubscriber.class);

    private final OrchestrationService service;
    private final String host;
    private final int port;
    private final ExecutorService workers = Executors.newFixedThreadPool(4);
    private final ScheduledExecutorService scheduler = Executors.newSingleThreadScheduledExecutor();
    private ManagedChannel channel;

    public GrpcAlertSubscriber(OrchestrationService service,
                               @Value("${orchestrator.grpc-host:localhost}") String host,
                               @Value("${orchestrator.grpc-port:9090}") int port) {
        this.service = service;
        this.host = host;
        this.port = port;
    }

    @Override
    public void run(String... args) {
        channel = ManagedChannelBuilder.forAddress(host, port).usePlaintext().build();
        subscribe();
    }

    private void subscribe() {
        log.info("Abonnement aux alertes gRPC sur {}:{}", host, port);
        TelemetryServiceGrpc.newStub(channel).subscribeAlerts(AlertFilter.getDefaultInstance(), new StreamObserver<Alert>() {
            @Override
            public void onNext(Alert a) {
                log.warn("Alerte gRPC reçue : {} patient={}", a.getType(), a.getPatientId());
                workers.submit(() -> {
                    try {
                        service.handleAlert(a.getAlertId(), a.getPatientId(), a.getType(),
                                a.getVitals().getHeartRate(), a.getVitals().getSpo2());
                    } catch (Exception e) {
                        log.error("Échec du workflow", e);
                    }
                });
            }

            @Override
            public void onError(Throwable t) {
                log.warn("Flux gRPC interrompu ({}), nouvelle tentative dans 3 s", t.getMessage());
                scheduler.schedule(GrpcAlertSubscriber.this::subscribe, 3, TimeUnit.SECONDS);
            }

            @Override
            public void onCompleted() {
                scheduler.schedule(GrpcAlertSubscriber.this::subscribe, 3, TimeUnit.SECONDS);
            }
        });
    }

    @Override
    public void destroy() {
        workers.shutdownNow();
        scheduler.shutdownNow();
        if (channel != null) channel.shutdownNow();
    }
}
