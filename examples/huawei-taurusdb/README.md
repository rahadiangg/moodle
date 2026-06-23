# Huawei Cloud — Moodle on TaurusDB (MySQL-compatible) example

Same generic chart knobs as [`../huawei-cce`](../huawei-cce/), but the database is
**TaurusDB** (GaussDB(for MySQL), MySQL 8.0-compatible) instead of RDS for PostgreSQL.
There is no provider-specific template logic in the chart — the only DB change is
`externalDatabase.type: mysqli`.

| File | Purpose |
|---|---|
| [`values.yaml`](values.yaml) | Helm overlay (TaurusDB + OBS/SFS Turbo/CDN/DCS/ELB) |

For object storage (OBS), shared storage (SFS Turbo + the subpath StorageClass),
CDN setup, and the ELB Ingress, follow the [huawei-cce README](../huawei-cce/README.md) —
they are identical. This page only covers the **database** differences.

## Database type selector

The chart drives the image's DB driver from one value:

```yaml
externalDatabase:
  type: "mysqli"        # pgsql (default) | mysqli | mariadb
```

`mysqli` covers TaurusDB and any MySQL 8.0-wire-compatible engine. Use `mariadb`
for MariaDB 10.6+. The port defaults automatically: blank → **3306** for
mysqli/mariadb (5432 for pgsql). The `wait-for-schema` init container and the
migrate Job both honor `type`, so no other change is required.

## Prerequisites (TaurusDB)

1. **Create the instance.** TaurusDB, MySQL 8.0 compatibility. Reachable from the
   cluster — add the CCE container CIDR (e.g. `172.16.0.0/12`) to its security group.
   (TaurusDB blocks ICMP/ping; verify reachability with a **TCP** check to port 3306,
   not `ping`.)
2. **Create the database with utf8mb4.** Moodle requires 4-byte UTF-8. Create the
   schema (and a least-privilege user) before installing:

   ```sql
   CREATE DATABASE `moodle` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
   CREATE USER 'moodle'@'%' IDENTIFIED BY 'REPLACE_PASSWORD';
   GRANT ALL PRIVILEGES ON `moodle`.* TO 'moodle'@'%';
   FLUSH PRIVILEGES;
   ```
   - Moodle's installer creates tables with `ROW_FORMAT=DYNAMIC`; on MySQL 8.0
     `innodb_file_per_table=ON` and large index prefixes are the defaults, so no
     extra server tuning is needed.
   - The migrate hook runs the full schema install (~400 components). Over a public
     endpoint this is latency-bound (~8–12 min); from inside the same VPC it is far faster.

3. **Object storage / cache / shared volume:** as in the huawei-cce example
   (OBS bucket, DCS Redis, pre-created SFS Turbo + subpath StorageClass).

## Install

```bash
# 1. Credential Secret (no secrets live in the values file).
#    Include cdn-signing-key ONLY for delivery.method=tokena (it is, in this example).
kubectl -n moodle create namespace moodle 2>/dev/null || true
kubectl -n moodle create secret generic moodle-secrets \
  --from-literal=db-password=... --from-literal=redis-password=... \
  --from-literal=admin-password=... \
  --from-literal=s3-access-key=... --from-literal=s3-secret-key=... \
  --from-literal=cdn-signing-key=...

# 2. Fill the REPLACE_* values in values.yaml, then install (from repo root)
helm upgrade --install moodle charts -n moodle --create-namespace \
  -f examples/huawei-taurusdb/values.yaml

# 3. Smoke test once web is Ready
helm test moodle -n moodle
```

## Pooling note

At scale, front TaurusDB with a MySQL transaction-mode pooler (ProxySQL or
MaxScale) and point `externalDatabase.host` at it — keep `install_db.host` on the
TaurusDB endpoint directly, because schema migration breaks under transaction
pooling. The PgBouncer-specific `fetchBufferSize` / `dbHandleOptions` flags are
PostgreSQL-only and are not emitted for mysqli/mariadb.
