#!/usr/bin/env bash
# Aplica las migraciones Flyway de cada servicio con Oracle, usando los SQL que viajan dentro de su jar.
# Cada servicio migra su propio esquema (BD_<SVC>) con el usuario dueno; la app corre con BD_<SVC>_APP.
# Requiere haber corrido load-secrets.sh. Es idempotente: sin versiones nuevas no cambia nada.
set -euo pipefail

APPS="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RUN="${BD_RUN_DIR:-/run/barriodigital}"
ENVF="$RUN/env"
FLYWAY_IMAGE="${FLYWAY_IMAGE:-flyway/flyway:11}"
SERVICES="${*:-requests catalog report audit}"

val() { grep -m1 "^$1=" "$ENVF" | cut -d= -f2- | sed 's/\$\$/$/g'; }

WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT
URL="$(val ORACLE_URL)"

# Drivers de wallet (PKI) tomados de un jar de servicio: la imagen de Flyway no los trae
python3 - "$APPS/requests/app.jar" "$WORK/drivers" <<'PY'
import sys, zipfile, os
jar, out = sys.argv[1], sys.argv[2]
os.makedirs(out)
with zipfile.ZipFile(jar) as z:
    for n in z.namelist():
        base = n.rsplit('/', 1)[-1]
        if n.startswith('BOOT-INF/lib/') and base.startswith(('ojdbc11', 'oraclepki', 'osdt_')):
            open(os.path.join(out, base), 'wb').write(z.read(n))
PY
DRV=()
for f in "$WORK"/drivers/*.jar; do DRV+=(-v "$f:/flyway/drivers/$(basename "$f"):ro"); done

for svc in $SERVICES; do
  up="$(echo "$svc" | tr a-z A-Z)"
  python3 - "$APPS/$svc/app.jar" "$WORK/$svc" <<'PY'
import sys, zipfile, os
jar, out = sys.argv[1], sys.argv[2]
prefix = 'BOOT-INF/classes/db/migration/'
os.makedirs(out)
with zipfile.ZipFile(jar) as z:
    for n in z.namelist():
        if n.startswith(prefix) and n.endswith('.sql'):
            open(os.path.join(out, n[len(prefix):]), 'wb').write(z.read(n))
PY
  echo "== $svc: esquema BD_$up"
  docker run --rm "${DRV[@]}" -v "$WORK/$svc:/flyway/sql:ro" -v "$RUN/wallet:/wallet:ro" "$FLYWAY_IMAGE" \
    -url="$URL" -user="BD_$up" -password="$(val "ORACLE_${up}_OWNER_PASSWORD")" \
    "-placeholders.app_user=BD_${up}_APP" migrate
done