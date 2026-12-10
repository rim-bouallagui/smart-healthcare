FROM maven:3.9-eclipse-temurin-17 AS build
WORKDIR /build
COPY contracts ./contracts
COPY grpc-service/pom.xml grpc-service/pom.xml
COPY grpc-service/src grpc-service/src
RUN mvn -q -f grpc-service/pom.xml -DskipTests package

FROM eclipse-temurin:17-jre
COPY --from=build /build/grpc-service/target/*.jar /app.jar
ENTRYPOINT ["java","-jar","/app.jar"]
