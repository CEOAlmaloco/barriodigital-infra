# apps/ — ec2-apps (BFF + requests + catalog + notify + mq-admin + kafka-admin + report + audit)

Compose del mundo **apps** (una EC2). Cada microservicio trae su propio `Dockerfile` en su repo.

## Local (repos hermanos)

Desde esta carpeta, con los repositorios de BFF, requests, catalog, notify, mq-admin, kafka-admin, report y audit al mismo nivel que `barriodigital-infra`. El arranque y la recuperación habituales utilizan Docker Compose.

Requiere Docker con Compose y soporte `--wait`, credenciales Oracle, wallet de Autonomous y configuración
Entra del BFF. Para la primera configuración, crear los entornos desde las plantillas versionadas:

```bash
cp .env.example .env
cp ../mq/.env.example ../mq/.env
```

Completar ambos archivos antes de continuar. `RABBIT_USER` y `RABBIT_PASSWORD` de Apps deben coincidir con
`RABBITMQ_DEFAULT_USER` y `RABBITMQ_DEFAULT_PASS` de MQ; configurar también la cookie compartida del clúster.
Completar `ORACLE_*` y `AZURE_*` según la tabla de variables. Crear `./wallet` y extraer dentro el ZIP del
wallet descargado desde Oracle Autonomous, o indicar su ubicación mediante `WALLET_HOST_PATH`.
Mantener `EMAIL_MODE=logging` para comprobar el flujo sin enviar correos reales.

```bash
docker compose -f ../mq/compose.yml --env-file ../mq/.env up -d --wait --wait-timeout 180
docker compose --env-file .env config --quiet
docker compose --env-file .env up -d --build --wait --wait-timeout 180 notify
```

Con Notify saludable, ejecutar la comprobación manual de topología descrita más abajo y revisar sus criterios
de éxito antes de continuar con Requests y los demás servicios:

```bash
docker compose --env-file .env up -d --build
docker compose ps
curl -i http://localhost:8080/actuator/health
curl -i http://localhost:8081/actuator/health/readiness
```

Los compose usan `/actuator/health/readiness` para decidir el tráfico (EP3.5-05). `/actuator/health/liveness` indica solo que el proceso vive. El health público muestra el estado, sin detalles de la base.

## EC2 (layout plano `~/barriodigital`)

Usar `compose.ec2.yml` cuando BFF, requests, catalog, notify, mq-admin, kafka-admin, report, audit, wallet y `.env` viven juntos. Catalog se construye antes y el BFF espera su health: si se recrea el BFF con catalog caído, el alta responde 503.

Los archivos son independientes: no combinar ambos con `-f`. Añadir también los repos de Notify, mq-admin, kafka-admin, report y audit al layout plano. Configurar `RABBIT_ADDRESSES` con el DNS o IP privada de EC2-MQ y AMQP accesible desde EC2-Apps. Configurar `KAFKA_BOOTSTRAP_SERVERS` con la IP privada de EC2-Kafka (`:9092,:9093,:9094`). No sirven `localhost` ni los nombres Docker de otro host. La configuración remota actual ofrece solo el endpoint del nodo 1 de MQ, sin failover al nodo 2. No se añade una red bridge entre EC2 distintas.

Para preparar ese layout desde un clon limpio, situarse en el directorio que contiene los repositorios
hermanos, incluido `barriodigital-infra`. Copiar los archivos versionados para la primera configuración:

```bash
cp barriodigital-infra/apps/compose.ec2.yml compose.ec2.yml
cp barriodigital-infra/apps/.env.example .env
```

Completar `.env` con los valores de ese entorno y extraer el wallet en `./wallet` antes de iniciar servicios.
Si esos archivos ya existen, conservar su configuración al actualizar.

```bash
docker compose -f compose.ec2.yml --env-file .env config --quiet
docker compose -f compose.ec2.yml --env-file .env up -d --build --wait --wait-timeout 180 notify
```

MQ debe haberse iniciado en EC2-MQ con su Compose y configuración privada, según `../mq/README.md`. El operador
ejecuta allí las consultas de topología de la sección siguiente. Tras revisarlas, continuar en EC2-Apps:

```bash
docker compose -f compose.ec2.yml --env-file .env up -d --build
```

## Variables (`.env`, no subir a git)

Plantilla en `.env.example`; los valores de Entra ID están en `../docs/decisiones.md`.

| Variable | Qué va |
|----------|--------|
| `AZURE_ISSUER_URI` | Issuer v2 del tenant |
| `AZURE_AUDIENCES` | `api://<clientId>,<clientId>`. El GUID es obligatorio: los tokens v2 lo traen en `aud` y, sin él, el BFF responde 401 "Audience inválido" |
| `ORACLE_URL` | `jdbc:oracle:thin:@barriodig_low?TNS_ADMIN=/wallet` (dentro del contenedor el wallet se monta en `/wallet`) |
| `ORACLE_<SVC>_USER`, `ORACLE_<SVC>_PASSWORD` | Un usuario de aplicación por servicio (`SVC` = REQUESTS, CATALOG, REPORT, AUDIT). El usuario por defecto es `BD_<SVC>_APP`. Contraseñas sin `$`. Detalle en *Secretos y migraciones* |
| `CORS_ALLOWED_ORIGINS` | Orígenes del front separados por coma; por defecto `http://localhost:4200` |
| `WALLET_HOST_PATH` | Solo `compose.yml`: ruta del wallet en el host; por defecto `./wallet` |
| `REQUESTS_BASE_URL` | `http://requests:8081`. El compose se la pasa al BFF |
| `CATALOG_BASE_URL` | `http://catalog:8082`. El compose se la pasa al BFF. Catalog usa su propio usuario y esquema (`BD_CATALOG`) y el mismo wallet |
| `MQ_ADMIN_BASE_URL` | `http://mq-admin:8084`. El compose se la pasa al BFF. mq-admin no publica puerto |
| `KAFKA_ADMIN_BASE_URL` | `http://kafka-admin:8085`. Solo `expose` |
| `REPORT_BASE_URL` | `http://report:8086`. Solo `expose` |
| `AUDIT_BASE_URL` | `http://audit:8087`. Solo `expose` |
| `KAFKA_BOOTSTRAP_SERVERS` | Brokers para requests, report, audit y kafka-admin. Local: `KAFKA_HOST_IP:9092,9093,9094` (IP LAN, no `localhost`). EC2: IP privada de EC2-Kafka |
| `EDGE_HOST` | Hostname público del borde TLS (`<ip-con-guiones>.sslip.io`). Va en `env.config`; ver «Borde seguro (EP3.5-07)» |
| `GATEWAY_SECRET` | Secreto que el Gateway escribe en `X-Gateway-Secret`; el BFF lo exige. Vive en SSM (admite `nuevo,viejo` durante una rotación) |
| `RABBIT_ADDRESSES`, `RABBIT_USER`, `RABBIT_PASSWORD` | Se pasan explícitamente a Requests y Notify. Local: nodos de la red MQ; EC2: endpoint privado del nodo 1 |
| `RABBITMQ_HOST`, `RABBITMQ_PORT`, `RABBITMQ_USER`, `RABBITMQ_PASSWORD`, `RABBITMQ_MANAGEMENT_URL`, `RABBITMQ_VHOST` | Solo mq-admin. Local: `rabbitmq-1`, `5672`, `http://rabbitmq-1:15672`, `/`. EC2: DNS o IP privada de EC2-MQ. Usuario y password deben coincidir con los de MQ |
| `RABBIT_NETWORK_NAME` | Solo local: red externa MQ compartida por Requests, Notify y mq-admin |

## Secretos y migraciones (EP3.5-06)

Cada servicio con Oracle tiene su esquema (`BD_REQUESTS`, `BD_CATALOG`, `BD_REPORT`, `BD_AUDIT`), un dueño que solo migra y un usuario de aplicación `BD_<SVC>_APP`. El de audit solo puede `SELECT` e `INSERT`. Las migraciones Flyway viajan dentro del jar de cada servicio.

**Cuentas (una vez, como ADMIN):** `../scripts/gen-create-users.ps1` genera `create-users.local.sql` con las contraseñas guardadas en SSM (archivo ignorado por git); se ejecuta en Database Actions con *Run Script*. La plantilla sin secretos es `../db/create-users.sql`.

**Secretos en la EC2:** nada en archivos planos.

| Dónde | Qué |
|---|---|
| SSM Parameter Store `/barriodigital/*` (SecureString) | `ORACLE_<SVC>_PASSWORD`, `ORACLE_<SVC>_OWNER_PASSWORD`, `RABBIT_PASSWORD`, `SMTP_PASSWORD`, `GATEWAY_SECRET`, `BFF_SIGNING_KEYS` |
| Secrets Manager `barriodigital/oracle-wallet` | El wallet (tar.gz en base64) |
| `~/barriodigital/env.config` | Configuración sin secretos (URLs, hosts, flags) |
| `/run/barriodigital` (tmpfs) | `env` y `wallet/` que `secrets/load-secrets.sh` arma al desplegar; desaparecen al reiniciar |

La instancia necesita un perfil con permisos sobre SSM, Secrets Manager y KMS (en el laboratorio, `LabInstanceProfile`).

```bash
./secrets/bootstrap-secrets.sh        # una vez: .env plano -> SSM/Secrets Manager + env.config
./secrets/up.sh                       # carga secretos, migra los 4 esquemas y levanta compose.ec2.jars.yml
./secrets/bootstrap-secrets.sh --purge   # tras verificar: borra .env y wallet planos
```

Tras reiniciar la EC2, correr `./secrets/up.sh` de nuevo (el tmpfs queda vacío).

**Rotar una contraseña sin reconstruir imágenes:** (1) `ALTER USER BD_<SVC>_APP IDENTIFIED BY "<nueva>"` como ADMIN; (2) `aws ssm put-parameter --name /barriodigital/ORACLE_<SVC>_PASSWORD --type SecureString --overwrite --value "<nueva>"`; (3) `./secrets/up.sh`. Las imágenes no cambian: el valor se lee de SSM al recrear el contenedor.

**Migraciones:** `./secrets/migrate-db.sh [servicio ...]` es idempotente. Historial de un servicio, conectado como su dueño: `SELECT "installed_rank","version","description","success" FROM "flyway_schema_history";`.

## Borde seguro (EP3.5-07)

```
navegador --HTTPS--> API Gateway --HTTPS + X-Gateway-Secret--> Caddy (Elastic IP, cert Let's Encrypt) --red de compose--> BFF --Bearer firmado--> servicios
```

- **TLS y HSTS.** `edge/Caddyfile` (contenedor `bd-edge`, puertos 80/443) usa un certificado gratuito para `EDGE_HOST` (`<ip-con-guiones>.sslip.io`, que resuelve a la Elastic IP) y agrega `Strict-Transport-Security`. `/internal/*` responde 404 hacia afuera.
- **Solo por el Gateway.** El Gateway sobrescribe `X-Gateway-Secret` (parámetro de integración `overwrite:header.X-Gateway-Secret`); el BFF responde 403 sin ese header, salvo `/actuator/health`. Con un cliente que lo mande por su cuenta no cambia nada: el Gateway lo reemplaza.
- **Sin puertos de servicios en el host.** Solo el borde publica (80/443). El security group de la EC2 de apps abre únicamente 80 y 443.
- **Identidad firmada entre servicios.** El BFF emite un JWT RS256 de 60 s con audiencia del servicio destino y los `X-User-*`/`X-Source-Ip` en el claim `hdr`. Cada servicio lo verifica con el JWKS del BFF (`http://bff:8080/internal/jwks.json`) y arma `X-User-*` solo desde el claim: sin token válido responde 401, y un token emitido para `report` no sirve en `requests`. Reemplaza al antiguo `X-Internal-Token`.
- **Rotación sin cortes.** `./secrets/edge-secrets.sh rotate-signing-key` antepone una clave nueva a la vigente en SSM y en `/run/barriodigital/keys/signing-keys`; el BFF relee el archivo (sin reiniciar), firma con la nueva y sigue publicando la anterior; los servicios refrescan el JWKS al ver un `kid` desconocido. Para el secreto del Gateway: `GATEWAY_SECRET=nuevo,viejo` en SSM, recrear el BFF, actualizar el Gateway con `scripts/ep35-07-edge.ps1`, y luego dejar solo `nuevo`.
- **Límites (429).** El BFF cuenta por IP de origen (`X-Source-Ip` del Gateway): 20/min sin token y 300/min con token (`RATE_LIMIT_PUBLIC_PER_MIN`, `RATE_LIMIT_AUTH_PER_MIN`); responde 429 con `Retry-After` y el front avisa cuántos segundos esperar. El stage del API Gateway agrega un tope grueso (100 req/s, burst 200).

Puesta en marcha (una vez por entorno, con la sesión del laboratorio):

```bash
# Elastic IP asociada a la EC2 de apps; EDGE_HOST=<ip con guiones>.sslip.io en ~/barriodigital/env.config
./secrets/edge-secrets.sh init        # GATEWAY_SECRET y BFF_SIGNING_KEYS en SSM
./secrets/up.sh                       # levanta bd-edge y recrea los servicios
```

```powershell
.\apps\scripts\ep35-07-edge.ps1 -EdgeHost 54-1-2-3.sslip.io   # integraciones del Gateway, CORS y throttling
```

Desarrollo local: `compose.yml` apaga el secreto del Gateway (`GATEWAY_SECRET_REQUIRED=false`); los servicios siguen exigiendo la identidad firmada por el BFF local. Un servicio suelto sin BFF se puede probar con `EDGE_IDENTITY_REQUIRED=false`.

## Puertos

- **Borde (Caddy), 80 y 443.** Es lo único que publica la EC2 de apps. Termina TLS y reenvía al BFF; ver «Borde seguro (EP3.5-07)».
- **BFF, 8080.** Solo `expose` en los compose de EC2: no se alcanza desde fuera. El API Gateway entra por el borde con `X-Gateway-Secret`.
- **requests, 8081.** Solo `expose` en los compose de EC2 (`compose.yml` local lo publica para desarrollo y de todos modos exige identidad firmada).
- **catalog, 8082.** Solo `expose`, sin `ports`. No se abre en el security group. El health se mira dentro del contenedor: `docker compose exec catalog curl -f http://localhost:8082/actuator/health`.
- **notify, 8083.** Solo `expose`, sin `ports`, rutas públicas, BFF ni API Gateway. `docker compose exec notify curl -fsS http://localhost:8083/actuator/health`.
- **mq-admin, 8084.** Solo `expose`, sin `ports`. El BFF lo llama por `MQ_ADMIN_BASE_URL`. `docker compose exec mq-admin curl -fsS http://localhost:8084/actuator/health`.
- **kafka-admin, 8085.** Solo `expose`, sin `ports`. El BFF lo llama por `KAFKA_ADMIN_BASE_URL`.
- **report, 8086.** Solo `expose`, sin `ports`. El BFF lo llama por `REPORT_BASE_URL`.
- **audit, 8087.** Solo `expose`, sin `ports`. El BFF lo llama por `AUDIT_BASE_URL`.

## Límites de memoria (EP3-16 / EP3-54)

La EC2 de apps pasa a `t3.large` (8 GiB, EP3.5-05). Los valores de esta sección son los de la `t3.medium` y quedan hasta medir los `mem_limit` en la `t3.large` (método en `docs/operacion/plan-memoria-apps.md`, sección 4). Los dos compose fijan `mem_limit` por servicio y `JAVA_TOOL_OPTIONS=-Xmx...` para que la JVM no crezca sin tope. Presupuesto total de límites: **4096 MB** con los 8 servicios (ajusto al tope de la instancia; vigilar swap/picos o subir de tamaño si hace falta).

| Servicio | `mem_limit` | `-Xmx` |
|---|---|---|
| requests | 768m | 512m |
| catalog | 512m | 384m |
| notify | 512m | 384m |
| bff | 512m | 384m |
| mq-admin | 384m | 256m |
| kafka-admin | 512m | 384m |
| report | 512m | 384m |
| audit | 384m | 256m |

`requests` es el más pesado (Oracle + RabbitMQ + Kafka). `mq-admin` y `audit` son los más livianos.

Medición con `docker stats --no-stream` en la EC2 de apps (`t3.medium`, 3839 MB), 5-nov-2026. El compose de despliegue usa `JAVA_TOOL_OPTIONS=-XX:MaxRAMPercentage=65.0 -XX:+ExitOnOutOfMemoryError` (heap ~65% del límite, equivalente al `-Xmx` de los compose versionados).

Antes (límites planos 768m/512m heredados del despliegue manual):

| Servicio | Uso / límite |
|---|---|
| bd-bff | 182.3MiB / 768MiB |
| bd-notify | 182MiB / 768MiB |
| bd-requests | 298.6MiB / 768MiB |
| bd-catalog | 302.1MiB / 768MiB |
| bd-mq-admin | 178.5MiB / 512MiB |

Después de aplicar los límites de esta tabla:

| Servicio | Uso / límite |
|---|---|
| bd-bff | 159.7MiB / 512MiB |
| bd-notify | 171.2MiB / 512MiB |
| bd-requests | 267.1MiB / 768MiB |
| bd-catalog | 244.4MiB / 512MiB |
| bd-mq-admin | 161.5MiB / 384MiB |

El tope total bajó de 3584 MB a 2688 MB y el uso real quedó en ~1.0 GiB. Los 5 servicios quedaron `healthy` y el BFF responde 401 sin token en `/api/requests`, `/api/catalog` y `/api/mq/queues` (el humo con JWT se hace desde el front).

## Notify y certificados (EP2-18)

Los dos Compose construyen Notify con su Dockerfile. Pasan explícitamente `RABBIT_ADDRESSES`, `RABBIT_USER`, `RABBIT_PASSWORD`, `EMAIL_MODE`, `EMAIL_FROM` y las variables `SMTP_*` de la plantilla. `--env-file` permite interpolar: no inyecta automáticamente todo el archivo. Logging es el modo de correo predeterminado y no envía mensajes reales. SMTP se activa con `EMAIL_MODE=smtp` y su configuración completa.

En local Notify, Requests y mq-admin usan las redes de Apps y `${RABBIT_NETWORK_NAME:-barriodigital-mq_default}`; RabbitMQ se resuelve como `rabbitmq-1:5672,rabbitmq-2:5672`. mq-admin habla AMQP con `RABBITMQ_HOST`/`RABBITMQ_PORT` y Management con `RABBITMQ_MANAGEMENT_URL`. Si se cambia el proyecto MQ con `-p`, ajustar `RABBIT_NETWORK_NAME`.

En ambos entornos `CERTIFICATE_OUTPUT_DIR=/app/data/certificates` coincide con el montaje de lectura/escritura `certificates:/app/data/certificates`. El volumen nombrado pertenece al proyecto Apps; con su nombre actual es `barriodigital-apps_certificates`. Recrear Notify o un `down` normal conserva los PDF. **`down -v` elimina ese volumen y sus certificados.** No utilizarlo para actualizar Notify. Los datos son locales al host, no compartidos entre EC2 ni entre motores Docker.

La imagen mantiene el usuario de su base, root por defecto, y prepara el directorio. No necesita permisos 777. Comprobar el UID y la escritura sobre el montaje real después de construir. El generador escribe un temporal en ese mismo directorio y publica mediante movimiento atómico; un proveedor sin esa capacidad produce error recuperable, sin escritura directa sobre el PDF final.

## Comprobación manual de topología de email, cuadrillas y certificados

Después de iniciar MQ y Notify, comprobar el health desde Apps. En local, desde esta carpeta:

```bash
docker compose --env-file .env exec notify curl -fsS --max-time 4 http://localhost:8083/actuator/health
```

En el layout plano de EC2-Apps, usar el archivo independiente:

```bash
docker compose -f compose.ec2.yml --env-file .env exec notify curl -fsS --max-time 4 http://localhost:8083/actuator/health
```

Se espera HTTP correcto y `status: UP`. En el host Docker de MQ (local o, por el operador, en EC2-MQ),
consultar sin publicar ni consumir mensajes:

```bash
docker exec rabbitmq-1 rabbitmqctl --quiet --timeout 10 list_exchanges --vhost / name type durable auto_delete
docker exec rabbitmq-1 rabbitmqctl --quiet --timeout 10 list_queues --vhost / name durable auto_delete arguments consumers
docker exec rabbitmq-1 rabbitmqctl --quiet --timeout 10 list_bindings --vhost / source_name destination_name destination_kind routing_key arguments
```

Los comandos deben terminar correctamente. Revisar los siguientes valores antes de continuar con el
`docker compose up -d --build` de Apps:

| Recurso | Criterio de éxito |
|---|---|
| `cmd.topic` | Tipo `topic`, durable `true`, auto-delete `false` |
| `cmd.direct` | Tipo `direct`, durable `true`, auto-delete `false` |
| `cmd.dead.dlx` | Tipo `direct`, durable `true`, auto-delete `false` |
| `q.cmd.email` | Durable `true`, auto-delete `false`, `x-dead-letter-exchange=cmd.dead.dlx` y `x-dead-letter-routing-key=email.dead` |
| `q.cmd.email.dlq` | Durable `true`, auto-delete `false`, argumentos vacíos y ningún consumidor |
| Binding principal de email | Origen `cmd.topic`, destino de tipo `queue` `q.cmd.email`, routing key `email.*`, argumentos vacíos; cubre `email.admitted`, `email.visit` y `email.resolved` |
| Binding DLQ de email | Origen `cmd.dead.dlx`, destino de tipo `queue` `q.cmd.email.dlq`, routing key `email.dead`, argumentos vacíos |
| `q.cmd.crew` | Durable `true`, auto-delete `false`, `x-dead-letter-exchange=cmd.dead.dlx` y `x-dead-letter-routing-key=crew.dead` |
| `q.cmd.crew.dlq` | Durable `true`, auto-delete `false`, argumentos vacíos y ningún consumidor |
| Binding principal de cuadrillas | Origen `cmd.direct`, destino de tipo `queue` `q.cmd.crew`, routing key `crew.ticket`, argumentos vacíos |
| Binding DLQ de cuadrillas | Origen `cmd.dead.dlx`, destino de tipo `queue` `q.cmd.crew.dlq`, routing key `crew.dead`, argumentos vacíos |
| `q.cmd.certificate` | Durable `true`, auto-delete `false`, `x-dead-letter-exchange=cmd.dead.dlx` y `x-dead-letter-routing-key=certificate.dead` |
| `q.cmd.certificate.dlq` | Durable `true`, auto-delete `false`, argumentos vacíos y ningún consumidor |
| Binding principal de certificados | Origen `cmd.topic`, destino de tipo `queue` `q.cmd.certificate`, routing key `certificate.*`, argumentos vacíos; cubre `certificate.receipt` y `certificate.resolved` |
| Binding DLQ de certificados | Origen `cmd.dead.dlx`, destino de tipo `queue` `q.cmd.certificate.dlq`, routing key `certificate.dead`, argumentos vacíos |

Las colas siguen el contrato de colas clásicas. Con una instancia de Notify se espera un consumidor en
cada una de `q.cmd.email`, `q.cmd.crew` y `q.cmd.certificate`, y ninguno en sus DLQ; su presencia no sustituye la revisión de
recursos y enlaces. Estas consultas utilizan los
permisos operativos existentes en el host MQ y la cookie del contenedor; no añaden permisos administrativos
al usuario AMQP de Requests. Management permanece en loopback.

El health acredita conexión, no toda la topología; `depends_on: service_healthy` tampoco comprueba bindings.
Esta revisión es manual: corregir cualquier recurso o enlace faltante antes de continuar. Requests conserva
`restart: unless-stopped` en EC2, pero los reinicios automáticos de Docker no repiten la revisión ni garantizan
el orden entre servicios.

Las pruebas y el resumen de integración se documentan en el repo `ms-barriodigital-requests` → `README.md`.

## Carga de demostración

Con apps, mq y kafka levantados, desde la raíz del repo:

```powershell
.\apps\scripts\seed-demo.ps1                       # todo
.\apps\scripts\seed-demo.ps1 -Target requests -Count 20
```

| `-Target` | Qué hace | Dónde se ve |
|---|---|---|
| `requests` | Crea `-Count` trámites (12 por omisión) por la API de requests a nombre de un vecino de prueba y cancela uno de cada cuatro. Salen los eventos de Kafka y los comandos de RabbitMQ del flujo real | `/tramites`, Inicio, Reportes y Auditoría |
| `rabbit` | Publica en `cmd.topic` y `cmd.direct` un comando por cola sin un dato obligatorio. notify lo rechaza y queda en la DLQ con sus headers `x-death` | RabbitMQ Management, colas `q.cmd.*.dlq` |
| `kafka` | Produce 3 mensajes sin `eventType` en `requests.events` (demo "Malformado" de [`docs/kafka.md`](../docs/kafka.md)). report y audit los envían a su DLT | Kafka UI, tópicos `requests.events.report.DLT` y `requests.events.audit.DLT` |

Los trámites no pasan por el BFF, igual que la colección de Postman: no llevan plazo (`slaBusinessDays` nulo) porque el plazo lo copia el BFF desde catalog. Al no admitirse, no reservan cupo. La carga no escribe en `audit.timeline`; lo que se ve en Auditoría son los eventos reales de esos trámites.
