FROM maven:3.9-eclipse-temurin-17 AS build
WORKDIR /build
COPY contracts ./contracts
COPY sensor-simulator/pom.xml sensor-simulator/pom.xml
COPY sensor-simulator/src sensor-simulator/src
RUN mvn -q -f sensor-simulator/pom.xml -DskipTests package

FROM eclipse-temurin:17-jre
COPY --from=build /build/sensor-simulator/target/*.jar /app.jar
ENTRYPOINT ["java","-jar","/app.jar"]
