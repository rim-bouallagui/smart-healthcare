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
