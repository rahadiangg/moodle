#!/usr/bin/env bash
# =============================================================================
# Local validation harness — run BEFORE pushing a release tag.
#
# Proves the chart + image work across database engines and on arm64, using a
# local minikube and throwaway in-cluster databases (no external DB needed).
#
# Stages:
#   1. preconditions  — required CLIs present
#   2. static         — helm lint + helm template for pgsql|mysqli|mariadb x toggles
#   3. image          — build the runtime image for arm64, load into minikube
#   4. e2e (per DB)   — deploy a throwaway DB, helm install (objectfs/redis off),
#                       wait for web Ready, run `helm test`, then tear down
#   5. report         — pass/fail matrix; non-zero exit if anything failed
#
# Usage:
#   bash scripts/validate-local.sh                 # full matrix
#   DBS="mysqli pgsql" bash scripts/validate-local.sh
#   ARCH=amd64 bash scripts/validate-local.sh      # build/load amd64 instead of arm64
#   SKIP_IMAGE=1 ...                               # reuse an already-loaded image
#   KEEP=1 ...                                     # don't delete the minikube profile at the end
# =============================================================================
set -uo pipefail

# ---- config -----------------------------------------------------------------
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CHART="${REPO_ROOT}/charts"
PROFILE="${PROFILE:-moodle-validate}"
KCTX="${PROFILE}"
NS="${NS:-moodle-validate}"
IMAGE_REPO="${IMAGE_REPO:-moodle-local}"
IMAGE_TAG="${IMAGE_TAG:-validate}"
IMAGE="${IMAGE_REPO}:${IMAGE_TAG}"
ARCH="${ARCH:-arm64}"                         # arm64 on Apple Silicon (native), or amd64
DBS="${DBS:-mysqli mariadb pgsql}"            # which engines to E2E
DB_PW="Valid#Db2026"
ADMIN_PW="Valid#Admin2026"
HELM_TIMEOUT="${HELM_TIMEOUT:-12m}"

# Results tracked as newline-separated "key=value" (bash 3.2 has no associative arrays).
RESULTS=""
kc()  { kubectl --context "${KCTX}" "$@"; }
log() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()  { printf '\033[1;32m  ✓ %s\033[0m\n' "$*"; }
err() { printf '\033[1;31m  ✗ %s\033[0m\n' "$*"; }

mark() { RESULTS="${RESULTS}$1=$2"$'\n'; }
get_result() { printf '%s' "$RESULTS" | grep "^$1=" | tail -1 | cut -d= -f2; }

# ---- 1. preconditions -------------------------------------------------------
log "Stage 1: preconditions"
missing=0
for c in docker minikube helm kubectl; do
  if command -v "$c" >/dev/null 2>&1; then ok "$c found"; else err "$c NOT found"; missing=1; fi
done
[ "$missing" -eq 0 ] || { err "install the missing tools and retry"; exit 1; }

# ---- 2. static: lint + template --------------------------------------------
log "Stage 2: helm lint + template (pgsql|mysqli|mariadb)"
SEC=(--set auth.dbPassword=x --set auth.adminPassword=x --set auth.s3AccessKey=x --set auth.s3SecretKey=x)
static_ok=1
for t in pgsql mysqli mariadb; do
  if helm lint "$CHART" "${SEC[@]}" --set externalDatabase.type="$t" >/dev/null 2>&1; then
    ok "lint type=$t"
  else err "lint type=$t"; static_ok=0; fi
done
# render: each DB type x a few representative toggles
toggles=(
  ""
  "--set objectfs.enabled=false"
  "--set ingress.enabled=true"
  "--set service.type=LoadBalancer"
  "--set externalDatabase.readReplica.enabled=true --set externalDatabase.readReplica.host=ro"
)
for t in pgsql mysqli mariadb; do
  for tg in "${toggles[@]}"; do
    # shellcheck disable=SC2086
    if helm template moodle "$CHART" "${SEC[@]}" --set externalDatabase.type="$t" $tg >/dev/null 2>&1; then
      :
    else err "template type=$t toggle='$tg'"; static_ok=0; fi
  done
done
# negative: an invalid type MUST fail
if helm template moodle "$CHART" "${SEC[@]}" --set externalDatabase.type=oracle >/dev/null 2>&1; then
  err "invalid type=oracle was accepted (validation broken)"; static_ok=0
else ok "invalid type rejected"; fi
if [ "$static_ok" -eq 1 ]; then ok "static checks passed"; mark static PASS; else mark static FAIL; fi

# ---- minikube up ------------------------------------------------------------
log "Ensuring minikube profile '${PROFILE}' is running"
if minikube -p "$PROFILE" status >/dev/null 2>&1; then
  ok "profile already running"
else
  minikube start -p "$PROFILE" --driver=docker --cpus=4 --memory=6144 || { err "minikube start failed"; exit 1; }
fi
kc get nodes >/dev/null 2>&1 || { err "cluster not reachable"; exit 1; }

# ---- 3. image: build (arch) + load -----------------------------------------
if [ "${SKIP_IMAGE:-0}" = "1" ]; then
  log "Stage 3: image build SKIPPED (SKIP_IMAGE=1)"; mark image SKIP
else
  log "Stage 3: build ${IMAGE} for linux/${ARCH} and load into minikube"
  if docker build --platform "linux/${ARCH}" -t "$IMAGE" "$REPO_ROOT"; then
    if minikube -p "$PROFILE" image load "$IMAGE"; then
      ok "image built (${ARCH}) and loaded"; mark image PASS
    else err "image load failed"; mark image FAIL; fi
  else err "docker build failed"; mark image FAIL; fi
fi

# ---- 4. e2e per DB ----------------------------------------------------------
# engine -> "image|portEnvBlock". We render a Deployment+Service per engine.
db_image() { case "$1" in
  mysqli)  echo "mysql:8.0" ;;
  mariadb) echo "mariadb:11" ;;
  pgsql)   echo "postgres:16" ;;
esac; }
db_port()  { case "$1" in pgsql) echo 5432 ;; *) echo 3306 ;; esac; }

db_args() { # Moodle requires utf8mb4; MariaDB <11.6 defaults to latin1, so force it.
  case "$1" in
    mysqli|mariadb) echo '          args: ["--character-set-server=utf8mb4", "--collation-server=utf8mb4_unicode_ci"]' ;;
  esac
}

db_env() { # env block (YAML list items) for the chosen engine
  case "$1" in
    mysqli) cat <<EOF
            - { name: MYSQL_ROOT_PASSWORD, value: "rootpw" }
            - { name: MYSQL_DATABASE, value: "moodle" }
            - { name: MYSQL_USER, value: "moodle" }
            - { name: MYSQL_PASSWORD, value: "${DB_PW}" }
EOF
    ;;
    mariadb) cat <<EOF
            - { name: MARIADB_ROOT_PASSWORD, value: "rootpw" }
            - { name: MARIADB_DATABASE, value: "moodle" }
            - { name: MARIADB_USER, value: "moodle" }
            - { name: MARIADB_PASSWORD, value: "${DB_PW}" }
EOF
    ;;
    pgsql) cat <<EOF
            - { name: POSTGRES_DB, value: "moodle" }
            - { name: POSTGRES_USER, value: "moodle" }
            - { name: POSTGRES_PASSWORD, value: "${DB_PW}" }
EOF
    ;;
  esac
}

deploy_db() { # $1=engine ; creates Deployment+Service named "valdb" in $NS
  local eng="$1" img port
  img="$(db_image "$eng")"; port="$(db_port "$eng")"
  kc apply -f - >/dev/null <<EOF
apiVersion: apps/v1
kind: Deployment
metadata: { name: valdb, namespace: ${NS} }
spec:
  replicas: 1
  selector: { matchLabels: { app: valdb } }
  template:
    metadata: { labels: { app: valdb } }
    spec:
      containers:
        - name: db
          image: ${img}
$(db_args "$eng")
          env:
$(db_env "$eng")
          ports: [ { containerPort: ${port} } ]
          volumeMounts: [ { name: data, mountPath: /var/lib/data-scratch } ]
      volumes: [ { name: data, emptyDir: {} } ]
---
apiVersion: v1
kind: Service
metadata: { name: valdb, namespace: ${NS} }
spec:
  selector: { app: valdb }
  ports: [ { port: ${port}, targetPort: ${port} } ]
EOF
  kc -n "$NS" rollout status deploy/valdb --timeout=180s >/dev/null
}

e2e_one() { # $1=engine -> PASS/FAIL into RESULT[e2e-<engine>]
  local eng="$1"
  local key="e2e-${eng}"
  log "Stage 4: E2E type=${eng}"
  kc delete ns "$NS" --ignore-not-found --wait >/dev/null 2>&1
  kc create ns "$NS" >/dev/null

  echo "  - deploying throwaway $(db_image "$eng")"
  if ! deploy_db "$eng"; then err "DB rollout failed"; mark "$key" FAIL; return; fi

  echo "  - helm install (type=${eng}, objectfs/redis off)"
  if helm --kube-context "$KCTX" install moodle "$CHART" -n "$NS" --timeout "$HELM_TIMEOUT" \
      --set image.repository="$IMAGE_REPO" --set image.tag="$IMAGE_TAG" --set image.pullPolicy=Never \
      --set externalDatabase.type="$eng" \
      --set externalDatabase.host=valdb --set externalDatabase.name=moodle --set externalDatabase.user=moodle \
      --set install_db.host=valdb \
      --set externalRedis.host="" \
      --set objectfs.enabled=false \
      --set persistence.storageClass=standard --set-string persistence.accessMode=ReadWriteOnce --set persistence.size=2Gi \
      --set web.replicaCount=1 --set autoscaling.enabled=false --set pdb.enabled=false \
      --set-string web.resources.requests.cpu=250m --set-string web.resources.requests.memory=768Mi \
      --set-string install.resources.requests.cpu=250m --set-string install.resources.requests.memory=768Mi \
      --set-string cron.resources.requests.cpu=100m --set-string cron.resources.requests.memory=384Mi \
      --set site.url="http://localhost" --set site.reverseProxy=false --set site.sslProxy=false \
      --set auth.dbPassword="$DB_PW" --set auth.adminPassword="$ADMIN_PW" --set auth.adminEmail="a@example.com" \
      >/dev/null; then
    echo "  - waiting for web Ready"
    if kc -n "$NS" rollout status deploy/moodle-web --timeout=300s >/dev/null; then
      echo "  - helm test"
      if helm --kube-context "$KCTX" test moodle -n "$NS" --timeout 5m >/dev/null 2>&1; then
        ok "E2E type=${eng} PASSED"; mark "$key" PASS
      else err "helm test failed (type=${eng})"; mark "$key" FAIL; fi
    else
      err "web never became Ready (type=${eng})"; mark "$key" FAIL
      kc -n "$NS" logs job/moodle-db-migrate --tail=20 2>/dev/null || true
    fi
  else
    err "helm install failed (type=${eng})"; mark "$key" FAIL
    kc -n "$NS" logs job/moodle-db-migrate --tail=20 2>/dev/null || true
  fi

  helm --kube-context "$KCTX" uninstall moodle -n "$NS" >/dev/null 2>&1 || true
  kc delete ns "$NS" --ignore-not-found --wait=false >/dev/null 2>&1 || true
}

for eng in $DBS; do e2e_one "$eng"; done

# ---- 5. report --------------------------------------------------------------
log "Result matrix"
fail=0
print_row() { local k; k="$(get_result "$1")"; k="${k:-SKIP}"; printf '  %-14s %s\n' "$1" "$k"; [ "$k" = "FAIL" ] && fail=1 || true; }
print_row static
print_row image
for eng in $DBS; do print_row "e2e-${eng}"; done

if [ "${KEEP:-0}" = "1" ]; then
  echo "  (minikube profile '${PROFILE}' kept; delete with: minikube delete -p ${PROFILE})"
else
  log "Cleanup: minikube delete -p ${PROFILE}"
  minikube delete -p "$PROFILE" >/dev/null 2>&1 || true
fi

if [ "$fail" -eq 0 ]; then printf '\n\033[1;32mALL CHECKS PASSED\033[0m\n'; exit 0
else printf '\n\033[1;31mSOME CHECKS FAILED\033[0m\n'; exit 1; fi
