-- BarrioDigital EP3.5-06: duenos de esquema y usuarios de aplicacion (uno por servicio).
-- Ejecutar UNA VEZ como ADMIN (Autonomous: Database Actions > SQL, "Run Script"; local: SYSTEM en FREEPDB1).
-- Las contrasenas se piden por variable de sustitucion (&&): no se guardan en este archivo ni en git.
--   Duenos (solo para migrar):  pw_own_requests, pw_own_catalog, pw_own_report, pw_own_audit
--   Aplicacion (runtime):       pw_app_requests, pw_app_catalog, pw_app_report, pw_app_audit
-- Autonomous exige 12-30 caracteres con mayuscula, minuscula y numero. Evita comillas y '&'.
-- Tablespace: DATA en Autonomous; en Oracle Free local usa USERS (define tbs antes).
-- Los permisos sobre las tablas los concede cada servicio en su migracion R__grants.sql:
--   audit solo recibe SELECT e INSERT, el resto recibe SELECT/INSERT/UPDATE/DELETE.
SET VERIFY OFF
DEFINE tbs = DATA

CREATE USER BD_REQUESTS IDENTIFIED BY "&&pw_own_requests" QUOTA UNLIMITED ON &&tbs;
CREATE USER BD_CATALOG  IDENTIFIED BY "&&pw_own_catalog"  QUOTA UNLIMITED ON &&tbs;
CREATE USER BD_REPORT   IDENTIFIED BY "&&pw_own_report"   QUOTA UNLIMITED ON &&tbs;
CREATE USER BD_AUDIT    IDENTIFIED BY "&&pw_own_audit"    QUOTA UNLIMITED ON &&tbs;
GRANT CREATE SESSION, CREATE TABLE, CREATE SEQUENCE TO BD_REQUESTS, BD_CATALOG, BD_REPORT, BD_AUDIT;

CREATE USER BD_REQUESTS_APP IDENTIFIED BY "&&pw_app_requests";
CREATE USER BD_CATALOG_APP  IDENTIFIED BY "&&pw_app_catalog";
CREATE USER BD_REPORT_APP   IDENTIFIED BY "&&pw_app_report";
CREATE USER BD_AUDIT_APP    IDENTIFIED BY "&&pw_app_audit";
GRANT CREATE SESSION TO BD_REQUESTS_APP, BD_CATALOG_APP, BD_REPORT_APP, BD_AUDIT_APP;