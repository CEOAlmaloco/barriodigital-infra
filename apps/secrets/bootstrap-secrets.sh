#!/usr/bin/env bash
# UNA VEZ por entorno: pasa los secretos del .env plano a SSM/Secrets Manager y deja solo configuracion sin secretos.
#   uso: ./secrets/bootstrap-secrets.sh            (usa ~/barriodigital/.env y ~/barriodigital/wallet)
# Genera las contrasenas nuevas de Oracle (8 usuarios) en SSM; las cuentas se crean con db/create-users.sql.
# No imprime valores. Despues de verificar, el .env y el wallet planos se borran con: ./secrets/bootstrap-secrets.sh --purge
set -euo pipefail

REGION="${AWS_REGION:-us-east-1}"
APPS="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ENVFILE="${ENVFILE:-$APPS/.env}"
SECRET_KEYS="RABBIT_PASSWORD SMTP_PASSWORD"
# Claves del .env viejo que ya no aplican (usuario unico de Oracle; ahora hay uno por servicio)
DROP_KEYS="ORACLE_USER ORACLE_PASSWORD WALLET_HOST_PATH RABBITMQ_PASSWORD INTERNAL_TOKEN"

if [ "${1:-}" = "--purge" ]; then
  shred -u "$ENVFILE" 2>/dev/null || rm -f "$ENVFILE"
  rm -rf "$APPS/wallet"
  echo "Borrados .env y wallet planos."; exit 0
fi

put() { # nombre valor
  [ -n "$2" ] || return 0
  aws ssm put-parameter --region "$REGION" --name "/barriodigital/$1" --type SecureString --overwrite --value "$2" >/dev/null
  echo "ssm: /barriodigital/$1"
}
val() { grep -m1 "^$1=" "$ENVFILE" | cut -d= -f2- | sed 's/\$\$/$/g'; }
rand() { tr -dc 'A-Za-z0-9' </dev/urandom | head -c 24; }

for k in $SECRET_KEYS; do put "$k" "$(val "$k")"; done

for s in REQUESTS CATALOG REPORT AUDIT; do
  for kind in OWNER APP; do
    name="ORACLE_${s}_PASSWORD"; [ "$kind" = OWNER ] && name="ORACLE_${s}_OWNER_PASSWORD"
    if ! aws ssm get-parameter --region "$REGION" --name "/barriodigital/$name" >/dev/null 2>&1; then
      # Autonomous exige mayuscula, minuscula y numero: prefijo fijo + aleatorio alfanumerico
      put "$name" "Bd1$(rand)"
    fi
  done
done

# Secretos del borde (EP3.5-07): secreto del Gateway y claves de identidad interna
"$APPS/secrets/edge-secrets.sh" init

# Configuracion sin secretos
{
  grep -Ev '^\s*(#|$)' "$ENVFILE" | grep -Ev "^($(echo $SECRET_KEYS $DROP_KEYS | tr ' ' '|'))="
} > "$APPS/env.config"
chmod 600 "$APPS/env.config"

# Wallet -> Secrets Manager
if [ -d "$APPS/wallet" ]; then
  B64="$(tar czf - -C "$APPS/wallet" . | base64 -w0)"
  if aws secretsmanager describe-secret --region "$REGION" --secret-id barriodigital/oracle-wallet >/dev/null 2>&1; then
    aws secretsmanager put-secret-value --region "$REGION" --secret-id barriodigital/oracle-wallet --secret-string "$B64" >/dev/null
  else
    aws secretsmanager create-secret --region "$REGION" --name barriodigital/oracle-wallet --secret-string "$B64" >/dev/null
  fi
  echo "secretsmanager: barriodigital/oracle-wallet"
fi