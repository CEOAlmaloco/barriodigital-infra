# EP3.5-07 — Borde seguro, identidad firmada y límites de abuso

Evidencia de la prueba en AWS (Learner Lab, us-east-1). Host del borde: `184-192-9-112.sslip.io` (Elastic IP). Los secretos no se muestran: viven en SSM (`/barriodigital/GATEWAY_SECRET`, `/barriodigital/BFF_SIGNING_KEYS`).

## Diseño

```
Navegador ─TLS→ API Gateway (JWT Entra) ─TLS + X-Gateway-Secret→ Caddy (HSTS, Let's Encrypt) → BFF
BFF ─Bearer RS256 (60 s, aud = servicio, claim hdr)→ requests | catalog | report | audit | mq-admin | kafka-admin
```

- Caddy (`bd-edge`) es lo único que publica puertos (80/443). El resto usa `expose`.
- El BFF rechaza (403) toda llamada sin `X-Gateway-Secret` válido, salvo `/actuator/health` y el JWKS (este último Caddy lo oculta con 404).
- Cada servicio verifica el JWT con el JWKS del BFF. Sin token válido: 401, y los `X-User-*` entrantes se descartan; salen del claim.
- Claves: `BFF_SIGNING_KEYS` (SSM) → `load-secrets.sh` → archivo en tmpfs que el BFF relee al cambiar. `secrets/edge-secrets.sh rotate-signing-key` antepone una clave nueva y conserva la anterior.

## Criterios y evidencia

| # | Criterio | Prueba | Resultado |
|---|---|---|---|
| 1 | Nada en claro hasta el BFF; HSTS | `https://<host>/actuator/health` → 200 con `Strict-Transport-Security: max-age=31536000; includeSubDomains`; `http://` puerto 80 → 308 a HTTPS; el Gateway integra contra `https://<host>` | OK |
| 2 | BFF rechaza sin cabecera del Gateway | Sin `X-Gateway-Secret` → 403; secreto incorrecto → 403; `/internal/jwks.json` por el borde → 404 | OK |
| 3 | Ningún servicio publica puerto | Desde fuera: 8080 rechazado, 8081 sin respuesta; `docker ps` solo muestra 80/443 (`bd-edge`) | OK |
| 4 | Cabeceras de identidad sin token → 401; token de otro servicio inútil | Con `X-User-Id`/`X-User-Roles: Admin` falsos y sin token: 401 en report, requests, catalog, audit, mq-admin y kafka-admin. Token con `aud=report`: 200 en report, 401 en requests y kafka-admin. Cabecera `X-User-Roles: Admin` falsa con claim `Vecino`: 403 (manda el claim) | OK |
| 5 | Rotación sin interrumpir | `rotate-signing-key`: el JWKS pasa de 1 a 2 `kid` en ≤ 7 s sin reiniciar el BFF (`StartedAt` idéntico antes y después, health 200). Token firmado con la clave nueva → 200 en kafka-admin; token firmado con la anterior → 200 | OK |
| 6 | Identidad firmada reemplaza el token compartido | mq-admin y kafka-admin verifican JWT (aud `mq-admin`/`kafka-admin`): con `Admin` 200, con `Vecino` 403, sin token 401. `INTERNAL_TOKEN` eliminado del código, compose y SSM | OK |
| 7 | 429 y UI explica cuándo reintentar | 25 llamadas sin token en 1 minuto: 20 × 401 y 5 × 429 con `Retry-After: 42` y cuerpo `Superaste el limite de solicitudes. Reintenta en 42 segundos.`; `Retry-After` expuesto por CORS. La UI muestra el aviso con los segundos (`rate-limit.interceptor`) | OK (UI por prueba unitaria) |

## Pruebas automatizadas

- BFF 255, requests/catalog/report/audit (`ServiceIdentityFilterTest`, 12 casos cada uno: sin token con cabeceras falsas, válido, audiencia errada, expirado, firma errada con `kid` válido, basura, rotación, `kid` desconocido con límite de refresco, JWKS caído → 503, health, deshabilitado, sin fuga en el cuerpo), mq-admin 65, kafka-admin 84, frontend `rate-limit.interceptor.spec.ts` 4.

## Límites conocidos

- No se probó el camino completo Gateway → Caddy → BFF con un JWT real de Entra (requiere inicio de sesión interactivo). Sí se verificó que el Gateway sin token responde 401, el preflight CORS responde 204 y el borde con el secreto funciona.
- SSM estándar admite 4 KB: se guardan como máximo 2 claves (activa + anterior).
- El limitador es en memoria por instancia del BFF (una instancia hoy).
- El certificado usa `sslip.io` (Let's Encrypt); con dominio propio solo cambia `EDGE_HOST`.
- Esta rama parte de `feature/migrations-secrets` (EP3.5-06): se integra después de sus PRs.
