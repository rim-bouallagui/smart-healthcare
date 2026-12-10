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
