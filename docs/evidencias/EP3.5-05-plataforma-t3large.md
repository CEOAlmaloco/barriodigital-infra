# EP3.5-05: Plataforma en la t3.large (14-dic-2026)

Servicios con Spring Boot 4.1.3 desplegados en la EC2 de apps (`t3.large`, 7.818 MiB) con `compose.ec2.jars.yml`. Los JAR salen de las ramas `develop` ya mergeadas. Los JAR anteriores quedaron como `app.jar.boot3` en cada carpeta.

## Resultado

- Los ocho contenedores quedaron `healthy` con el healthcheck `/actuator/health/readiness`. Catalog y requests dependen de Oracle (`db` en readiness) y respondieron `UP`.
- `/actuator/health` de requests muestra solo el estado y los grupos `liveness`, `outbox-detalle` y `readiness`. El detalle del outbox (`pendientes`, `antiguedadMasViejoSegundos`) está solo en `/actuator/health/outbox-detalle`.
- Sin líneas `ERROR` en los logs de los ocho servicios tras el despliegue y la carga.

## Flujos de EP2 y EP3

- Se crearon 63 trámites por la API de requests (`POST /api/requests`, 201) y se canceló uno (`/cancel`, 200).
- Kafka: el outbox de requests quedó en 0 pendientes. audit tiene `request.created` del trámite con su folio y report suma los 3 del bucket horario. Los tópicos `requests.events` y `audit.timeline` tienen 3 particiones y factor de replicación 3.
- RabbitMQ: las tres colas de comandos tienen 1 consumidor (notify) y las tres DLQ quedaron en 0 mensajes.
- No se ejercitaron envíos reales de correo ni el camino a la DLQ en esta sesión.

## Memoria por contenedor (`docker stats`, pico con 60 trámites)

| Servicio | Pico (MiB) | Pico + 25 % | `mem_limit` vigente |
|---|---|---|---|
| bff | 181 | 226 | 512 |
| requests | 364 | 455 | 768 |
| catalog | 302 | 378 | 512 |
| notify | 212 | 265 | 512 |
| report | 337 | 421 | 512 |
| audit | 302 | 378 | 384 |
| kafka-admin | 177 | 221 | 512 |
| mq-admin | 181 | 226 | 384 |

Todos los `mem_limit` vigentes cubren el pico más 25 %, así que no se cambian. Suman 4.096 MiB de 7.818 MiB; la instancia queda con más de 3.200 MiB libres. La carga fue de 60 trámites, no una de producción: el margen de audit (384 MiB) es el más justo.

## EC2 de Kafka (`t3.large`)

3 ZooKeeper, 3 brokers y Kafka UI activos a la vez: 2.271 MiB usados y 4.875 MiB libres. `OOMKilled=false` en los siete contenedores.

## Pendiente

- Medir con una carga mayor (más trámites y flujos de gestión) antes de recortar cualquier límite.
- Probar un correo real y el camino a la DLQ en la nube.