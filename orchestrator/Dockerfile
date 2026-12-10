FROM maven:3.9-eclipse-temurin-17 AS build
WORKDIR /app
COPY pom.xml .
COPY src ./src
RUN mvn -q -DskipTests package

FROM eclipse-temurin:17-jre
COPY --from=build /app/target/*.jar /app.jar
ENV ORCHESTRATOR_REST_URL=http://rest-service:8082
ENV ORCHESTRATOR_SOAP_URL=http://soap-service:8081/ws
ENV ORCHESTRATOR_GRAPHQL_URL=http://graphql-service:8083/graphql
ENV ORCHESTRATOR_GRPC_HOST=grpc-service
EXPOSE 8085
ENTRYPOINT ["java","-jar","/app.jar"]
