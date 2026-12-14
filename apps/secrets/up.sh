#!/usr/bin/env bash
# Despliegue en la EC2 de apps: secretos a tmpfs, migraciones y compose. Tras reiniciar la EC2, volver a correrlo.
set -euo pipefail
APPS="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RUN="${BD_RUN_DIR:-/run/barriodigital}"
cd "$APPS"
./secrets/load-secrets.sh
./secrets/migrate-db.sh
docker compose -f compose.ec2.jars.yml --env-file "$RUN/env" up -d --build "$@"