FROM maven:3.9-eclipse-temurin-17 AS build
WORKDIR /build
COPY contracts ./contracts
COPY orchestrator/pom.xml orchestrator/pom.xml
COPY orchestrator/src orchestrator/src
RUN mvn -q -f orchestrator/pom.xml -DskipTests package

FROM eclipse-temurin:17-jre
COPY --from=build /build/orchestrator/target/*.jar /app.jar
ENTRYPOINT ["java","-jar","/app.jar"]
