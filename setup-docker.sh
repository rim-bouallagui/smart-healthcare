#!/bin/bash
# À lancer depuis la racine du projet : /c/dev/smart-healthcare
set -e
[ -d orchestrator ] && [ -d web-client ] || { echo "Lancez ce script depuis la racine du projet"; exit 1; }

# 1. Services gRPC : contexte = racine du dépôt, pour que le build retrouve le .proto où qu'il soit
#    (contracts/ ou dans le module). On écrase donc leurs Dockerfiles.
for M in grpc-service orchestrator sensor-simulator; do
cat > $M/Dockerfile << EOF
FROM maven:3.9-eclipse-temurin-17 AS build
WORKDIR /build
COPY contracts ./contracts
COPY $M/pom.xml $M/pom.xml
COPY $M/src $M/src
RUN mvn -q -f $M/pom.xml -DskipTests package

FROM eclipse-temurin:17-jre
COPY --from=build /build/$M/target/*.jar /app.jar
ENTRYPOINT ["java","-jar","/app.jar"]
EOF
done

# 2. Modules simples : Dockerfile créé seulement s'il manque
for M in rest-service soap-service graphql-service api-gateway; do
  if [ ! -f $M/Dockerfile ]; then
cat > $M/Dockerfile << 'EOF'
FROM maven:3.9-eclipse-temurin-17 AS build
WORKDIR /app
COPY pom.xml .
COPY src ./src
RUN mvn -q -DskipTests package

FROM eclipse-temurin:17-jre
COPY --from=build /app/target/*.jar /app.jar
ENTRYPOINT ["java","-jar","/app.jar"]
EOF
    echo "Dockerfile créé : $M"
  fi
done

# 3. .dockerignore racine (évite d'envoyer node_modules, target et .git au démon Docker)
printf "**/target\n**/node_modules\n**/dist\nlogs\n.git\n.idea\n.vscode\n" > .dockerignore

# 4. docker-compose.yml
cat > docker-compose.yml << 'EOF'
name: smart-healthcare

services:
  rest-service:
    build: ./rest-service
    ports: ["8082:8082"]
    environment:
      JAVA_TOOL_OPTIONS: "-Xmx256m"

  soap-service:
    build: ./soap-service
    ports: ["8081:8081"]
    environment:
      JAVA_TOOL_OPTIONS: "-Xmx256m"

  graphql-service:
    build: ./graphql-service
    ports: ["8083:8083"]
    environment:
      JAVA_TOOL_OPTIONS: "-Xmx256m"

  grpc-service:
    build:
      context: .
      dockerfile: grpc-service/Dockerfile
    ports: ["9090:9090"]
    environment:
      JAVA_TOOL_OPTIONS: "-Xmx256m"

  orchestrator:
    build:
      context: .
      dockerfile: orchestrator/Dockerfile
    ports: ["8085:8085"]
    environment:
      JAVA_TOOL_OPTIONS: "-Xmx256m"
      ORCHESTRATOR_GRPC_HOST: grpc-service
      ORCHESTRATOR_REST_URL: http://rest-service:8082
      ORCHESTRATOR_SOAP_URL: http://soap-service:8081/ws
      ORCHESTRATOR_GRAPHQL_URL: http://graphql-service:8083/graphql
    depends_on: [rest-service, soap-service, graphql-service, grpc-service]

  api-gateway:
    build: ./api-gateway
    ports: ["8080:8080"]
    environment:
      JAVA_TOOL_OPTIONS: "-Xmx256m"
      GATEWAY_REST_URI: http://rest-service:8082
      GATEWAY_SOAP_URI: http://soap-service:8081
      GATEWAY_GRAPHQL_URI: http://graphql-service:8083
      GATEWAY_ORCHESTRATOR_URI: http://orchestrator:8085
    depends_on: [rest-service, soap-service, graphql-service, orchestrator]

  web-client:
    build: ./web-client
    ports: ["3000:80"]
    depends_on: [api-gateway]

  # Capteur virtuel : lancé à la demande pour la démo (profil "demo")
  sensor-simulator:
    profiles: ["demo"]
    build:
      context: .
      dockerfile: sensor-simulator/Dockerfile
    restart: "no"
    environment:
      JAVA_TOOL_OPTIONS: "-Xmx256m"
      SENSOR_HOST: grpc-service
    depends_on: [grpc-service]
EOF

echo ""
echo "Fichiers créés : docker-compose.yml, .dockerignore et Dockerfiles."
echo "Suite :"
echo "  bash stop-all.sh"
echo "  docker compose build"
echo "  docker compose up -d"
