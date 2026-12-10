#!/bin/bash
# À lancer depuis la racine du projet : /c/dev/smart-healthcare
set -e
[ -d api-gateway ] || { echo "Lancez ce script depuis la racine (dossier contenant api-gateway)"; exit 1; }

# 0. Vérifier la variante de Spring Cloud Gateway générée
ART=$(grep -o 'spring-cloud-starter-gateway[a-z-]*' api-gateway/pom.xml | head -1)
echo "Dépendance gateway détectée : $ART"
case "$ART" in
  *webmvc*)
    echo "ERREUR : variante WebMVC détectée. Envoyez-moi cette ligne, le script doit être adapté."
    exit 1 ;;
  "")
    echo "ERREUR : aucune dépendance spring-cloud-starter-gateway trouvée dans api-gateway/pom.xml."
    exit 1 ;;
esac

G=api-gateway/src/main/java/tn/enicar/health/api_gateway
mkdir -p $G

# 1. Routes + CORS
cat > $G/GatewayConfig.java << 'EOF'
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
EOF

# 2. Dockerfile (les URIs pointent vers les noms de services docker-compose)
cat > api-gateway/Dockerfile << 'EOF'
FROM maven:3.9-eclipse-temurin-17 AS build
WORKDIR /app
COPY pom.xml .
COPY src ./src
RUN mvn -q -DskipTests package

FROM eclipse-temurin:17-jre
COPY --from=build /app/target/*.jar /app.jar
ENV GATEWAY_REST_URI=http://rest-service:8082
ENV GATEWAY_SOAP_URI=http://soap-service:8081
ENV GATEWAY_GRAPHQL_URI=http://graphql-service:8083
ENV GATEWAY_ORCHESTRATOR_URI=http://orchestrator:8085
EXPOSE 8080
ENTRYPOINT ["java","-jar","/app.jar"]
EOF

# 3. start-all.sh mis à jour (inclut la gateway)
cat > start-all.sh << 'EOF'
#!/bin/bash
# Démarre les services en arrière-plan (logs dans ./logs/)
cd "$(dirname "$0")"
mkdir -p logs
echo "Compilation..."
mvn -q -DskipTests -pl rest-service,soap-service,graphql-service,grpc-service,orchestrator,api-gateway package || exit 1
for m in rest-service soap-service graphql-service grpc-service; do
  (cd $m && java -jar target/*.jar > ../logs/$m.log 2>&1 &)
  echo "démarré : $m"
done
echo "Attente de 15 s avant l'orchestrateur et la gateway..."
sleep 15
(cd orchestrator && java -jar target/*.jar > ../logs/orchestrator.log 2>&1 &)
echo "démarré : orchestrator"
(cd api-gateway && java -jar target/*.jar > ../logs/api-gateway.log 2>&1 &)
echo "démarré : api-gateway"
echo ""
echo "GATEWAY  http://localhost:8080  (/rest, /soap, /graphql, /orchestrator)"
echo "REST     http://localhost:8082/swagger-ui.html"
echo "SOAP     http://localhost:8081/ws/cnam.wsdl"
echo "GraphQL  http://localhost:8083/graphiql"
echo "Logs : tail -f logs/orchestrator.log"
EOF

echo ""
echo "Fichiers créés. Compilation de vérification..."
mvn -q -pl api-gateway -DskipTests package
echo "OK : gateway compilée."
echo "Suite : bash stop-all.sh && bash start-all.sh"
