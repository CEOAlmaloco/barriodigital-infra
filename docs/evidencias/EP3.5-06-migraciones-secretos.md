# EP3.5-06: migraciones versionadas, secretos y privilegios minimos

Fecha: 2026-12-14. Entorno: ADB Oracle 26ai (23.26.4), EC2 apps t3.large, Spring Boot 4.1.3.

## Criterios y evidencia

| Criterio | Evidencia |
|---|---|
| Entorno nuevo solo con migraciones; la nube arranca con `validate` | Esquemas `BD_REQUESTS`, `BD_CATALOG`, `BD_REPORT`, `BD_AUDIT` vacios; `migrate-db.sh` aplico `V1__baseline.sql` + `R__grants.sql` a los 4 y las apps arrancaron `healthy` con `ddl-auto=validate`. |
| Historial consultable en la BD de cada servicio | `SELECT "version","description","success" FROM <esquema>."flyway_schema_history"` -> version 1 `baseline` success=1 en los 4 esquemas. |
| CI aplica migraciones a una BD de prueba | Job `migrations` de cada `ci.yml`: Oracle Free + `flyway migrate` + `info` + `OracleSchemaValidationTest` (Hibernate validate). Reproducido en local con `gvenzl/oracle-free:23-slim-faststart`. |
| Scripts manuales -> migraciones | `db/*.sql` DDL de requests, catalog, report y audit reemplazados por `V1__baseline.sql` (DDL real extraido de la ADB con DBMS_METADATA). Quedan solo los scripts de reparacion de datos. |
| Sin secretos en archivos planos; rotar sin reconstruir imagenes | Secretos en SSM `/barriodigital/*` (SecureString) y wallet en Secrets Manager; `.env` y `wallet/` planos borrados de la EC2; `env` y `wallet/` solo en tmpfs `/run/barriodigital`. Rotacion de `ORACLE_AUDIT_PASSWORD`: `ALTER USER` + `ssm put-parameter` + recrear contenedor; imagen antes y despues `e681bf9a01b9`, audit `healthy`. |
| Un usuario por servicio; audit no modifica ni borra | Sesiones activas: `BD_AUDIT_APP`, `BD_CATALOG_APP`, `BD_REPORT_APP`, `BD_REQUESTS_APP` (2 c/u). `BD_AUDIT_APP` solo tiene SELECT/INSERT: `UPDATE` -> ORA-41900 missing UPDATE privilege; `DELETE` -> ORA-41900 missing DELETE privilege (sobre `AUDIT_ENTRIES` con 4 filas). |

## Flujo de punta a punta tras el cambio

3 tramites creados contra requests en la EC2 (201), 1 cancelado (200). Resultado: `BD_REQUESTS.MUNICIPAL_REQUESTS` = 3 filas y `BD_AUDIT.AUDIT_ENTRIES` = 4 (3 altas + 1 cancelacion, llegadas por Kafka). Catalog sembro 6 tipos en `BD_CATALOG.PROCEDURE_TYPES`.

## Decisiones

- Esquemas nuevos por servicio (antes todos compartian `BARRIODIGITAL`, incluida la tabla `OUTBOX_EVENTS` de requests y catalog). Los datos de demo se recargan con el seed; no se migraron filas.
- Migraciones fuera de la app (contenedor Flyway con los SQL del jar), no embebidas.
- `BD_CATALOG.PROCEDURE_TYPES.ACTIVE` es `BOOLEAN` nativo: Hibernate 7.4 lo exige en Oracle 23ai o superior. El esquema `BARRIODIGITAL` anterior no se toco.
- Las cuentas se crean una vez como ADMIN con `db/create-users.sql`; los permisos de tablas los concede cada servicio en `R__grants.sql`.

## Pendiente

- Sin reiniciar la EC2 se mantiene el tmpfs; tras un reinicio correr `apps/secrets/up.sh`.
- Esquema `BARRIODIGITAL` antiguo sin uso: se puede eliminar cuando se confirme.
- Cambiar la contrasenia de ADMIN (se compartio por chat).