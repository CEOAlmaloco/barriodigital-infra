#!/usr/bin/env bash
# EP3.5-07: secretos del borde seguro en SSM Parameter Store (SecureString). No imprime valores.
#   init                  crea GATEWAY_SECRET y BFF_SIGNING_KEYS si faltan
#   rotate-signing-key    antepone una clave RSA nueva a la vigente y la publica al BFF sin reiniciar nada:
#                         el BFF relee el archivo, firma con la nueva y sigue publicando la anterior en su JWKS;
#                         los servicios descubren el kid nuevo solos. Se conservan solo la nueva y la anterior.
# Requiere openssl y el perfil de instancia con ssm:GetParameter/PutParameter y kms:Decrypt.
set -euo pipefail

REGION="${AWS_REGION:-us-east-1}"
DIR="${BD_RUN_DIR:-/run/barriodigital}"

get() { aws ssm get-parameter --region "$REGION" --name "/barriodigital/$1" --with-decryption \
  --query Parameter.Value --output text 2>/dev/null || true; }
put() { aws ssm put-parameter --region "$REGION" --name "/barriodigital/$1" --type SecureString --overwrite --value "$2" >/dev/null; }
# PKCS8 explicito: segun la version de openssl, genpkey puede dejar PKCS1 y el BFF espera PKCS8
newkey() { openssl genrsa 2048 2>/dev/null | openssl pkcs8 -topk8 -nocrypt -outform DER | base64 -w0; }
publish() { # escribe el archivo que el BFF relee; reemplazo atomico para que nunca quede a medias
  install -d -m 700 "$DIR/keys"
  ( umask 077; printf '%s' "$1" > "$DIR/keys/signing-keys.new" )
  mv "$DIR/keys/signing-keys.new" "$DIR/keys/signing-keys"
}

case "${1:-}" in
  init)
    [ -n "$(get GATEWAY_SECRET)" ] || { put GATEWAY_SECRET "$(tr -dc 'A-Za-z0-9' </dev/urandom | head -c 48)"; echo "ssm: /barriodigital/GATEWAY_SECRET"; }
    [ -n "$(get BFF_SIGNING_KEYS)" ] || { put BFF_SIGNING_KEYS "$(newkey)"; echo "ssm: /barriodigital/BFF_SIGNING_KEYS"; }
    ;;
  rotate-signing-key)
    current="$(get BFF_SIGNING_KEYS)"
    [ -n "$current" ] || { echo "No hay BFF_SIGNING_KEYS; correr init primero" >&2; exit 1; }
    active="${current%%,*}"
    rotated="$(newkey),$active"
    put BFF_SIGNING_KEYS "$rotated"
    publish "$rotated"
    echo "Clave rotada: el BFF firma con la nueva y conserva la anterior en el JWKS (sin reinicio)."
    ;;
  *)
    echo "uso: $0 init | rotate-signing-key" >&2; exit 2 ;;
esac