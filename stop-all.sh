#!/bin/bash
# Arrête tout ce qui écoute sur les ports du projet
for p in 8080 8081 8082 8083 8084 8085 9090; do
  pid=$(netstat -ano | grep ":$p " | grep LISTENING | awk '{print $5}' | head -1)
  if [ -n "$pid" ]; then
    taskkill //PID $pid //F > /dev/null 2>&1 && echo "port $p arrêté (PID $pid)"
  fi
done
