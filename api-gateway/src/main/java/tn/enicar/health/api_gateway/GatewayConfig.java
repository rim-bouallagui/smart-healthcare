package tn.enicar.health.api_gateway;

import java.util.List;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.cloud.gateway.route.RouteLocator;
import org.springframework.cloud.gateway.route.builder.RouteLocatorBuilder;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.web.cors.CorsConfiguration;
import org.springframework.web.cors.reactive.CorsWebFilter;
import org.springframework.web.cors.reactive.UrlBasedCorsConfigurationSource;

/**
 * Point d'entrée unique :
 *   /rest/**          -> service REST        (/api/**)
 *   /soap, /soap/**   -> service SOAP        (/ws/**)
 *   /graphql, /graphiql -> service GraphQL
 *   /orchestrator/**  -> orchestrateur       (/api/**)
 * Le gRPC reste interne (capteur -> télémétrie -> orchestrateur).
 */
@Configuration
public class GatewayConfig {

    @Bean
    public RouteLocator routes(RouteLocatorBuilder builder,
                               @Value("${gateway.rest-uri:http://localhost:8082}") String restUri,
                               @Value("${gateway.soap-uri:http://localhost:8081}") String soapUri,
                               @Value("${gateway.graphql-uri:http://localhost:8083}") String graphqlUri,
                               @Value("${gateway.orchestrator-uri:http://localhost:8085}") String orchestratorUri) {
        return builder.routes()
                .route("rest", r -> r.path("/rest/**")
                        .filters(f -> f.rewritePath("/rest/(?<seg>.*)", "/api/${seg}"))
                        .uri(restUri))
                .route("soap", r -> r.path("/soap", "/soap/**")
                        .filters(f -> f.rewritePath("/soap(?<seg>.*)", "/ws${seg}"))
                        .uri(soapUri))
                .route("graphql", r -> r.path("/graphql", "/graphiql", "/graphiql/**")
                        .uri(graphqlUri))
                .route("orchestrator", r -> r.path("/orchestrator/**")
                        .filters(f -> f.rewritePath("/orchestrator/(?<seg>.*)", "/api/${seg}"))
                        .uri(orchestratorUri))
                .build();
    }

    @Bean
    public CorsWebFilter corsWebFilter() {
        CorsConfiguration cfg = new CorsConfiguration();
        cfg.setAllowedOriginPatterns(List.of("*"));
        cfg.setAllowedMethods(List.of("*"));
        cfg.setAllowedHeaders(List.of("*"));
        UrlBasedCorsConfigurationSource source = new UrlBasedCorsConfigurationSource();
        source.registerCorsConfiguration("/**", cfg);
        return new CorsWebFilter(source);
    }
}
