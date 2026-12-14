#!/usr/bin/env bash
# Materializa los secretos en tmpfs (/run/barriodigital) para docker compose. No escribe nada en disco.
#   SSM Parameter Store (SecureString) /barriodigital/*  -> /run/barriodigital/env (junto a env.config, sin secretos)
#   Secrets Manager barriodigital/oracle-wallet          -> /run/barriodigital/wallet
# Requiere el perfil de instancia con ssm:GetParametersByPath, secretsmanager:GetSecretValue y kms:Decrypt.
set -euo pipefail

REGION="${AWS_REGION:-us-east-1}"
DIR="${BD_RUN_DIR:-/run/barriodigital}"
APPS="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONFIG="${BD_CONFIG:-$APPS/env.config}"

[ -f "$CONFIG" ] || { echo "Falta $CONFIG (configuracion sin secretos; ver .env.example)" >&2; exit 1; }

sudo install -d -o "$(id -u)" -g "$(id -g)" -m 700 "$DIR"
rm -rf "$DIR/wallet" && install -d -m 700 "$DIR/wallet"
umask 077

{
  cat "$CONFIG"
  echo
  aws ssm get-parameters-by-path --region "$REGION" --path /barriodigital/ --recursive --with-decryption \
    --query 'Parameters[].[Name,Value]' --output text |
    while IFS=$'\t' read -r name value; do
      # compose interpola $ en env-file: se duplica para conservar el valor literal
      printf '%s=%s\n' "${name##*/}" "${value//\$/\$\$}"
    done
  echo "WALLET_DIR=$DIR/wallet"
} > "$DIR/env.new"
mv "$DIR/env.new" "$DIR/env"

aws secretsmanager get-secret-value --region "$REGION" --secret-id barriodigital/oracle-wallet \
  --query SecretString --output text | base64 -d | tar xz -C "$DIR/wallet"

echo "Secretos cargados en $DIR (tmpfs). Usar: docker compose --env-file $DIR/env ..."