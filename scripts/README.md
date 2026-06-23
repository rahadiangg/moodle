# scripts/

Local validation tooling. CI mirrors these checks, but run them here first.

## `validate-local.sh`

One command that proves the chart + image work across database engines and on
arm64, using a throwaway minikube and **in-cluster** databases (no external DB
needed). It runs five stages and prints a pass/fail matrix:

| Stage | What it checks |
|---|---|
| `static` | `helm lint` + `helm template` for `pgsql`/`mysqli`/`mariadb` × key toggles, and that an invalid `externalDatabase.type` is rejected |
| `image` | builds the runtime image for `linux/arm64` and loads it into minikube |
| `e2e-<engine>` | deploys a throwaway DB (mysql:8 / mariadb:11 / postgres:16), `helm install` (ObjectFS + Redis off), waits for the web pod, runs `helm test` |

```bash
# Full matrix (mysqli + mariadb + pgsql), then deletes the minikube profile
bash scripts/validate-local.sh

# Subset / options
DBS="mysqli pgsql" bash scripts/validate-local.sh
ARCH=amd64        bash scripts/validate-local.sh   # build/load amd64 instead of arm64
SKIP_IMAGE=1      bash scripts/validate-local.sh   # reuse an already-loaded image
KEEP=1            bash scripts/validate-local.sh   # keep the profile for inspection
```

Requires `docker`, `minikube`, `helm`, `kubectl`. Uses a dedicated minikube
profile (`moodle-validate`) so it never touches your other clusters. Exit code is
non-zero if any cell fails.

## `setup_test.php` (optional, deeper functional smoke)

Beyond the HTTP `helm test`, this exercises the schema- and write-heavy parts of
Moodle through its real APIs — create a course, a student, an enrolment, a quiz
with a True/False question — so you can then take the quiz in the browser and
confirm grading round-trips through the database. Useful when bringing up a new
DB engine (e.g. it was used to validate Huawei TaurusDB).

```bash
# Copy into a running web/cron pod and run it there (it bootstraps Moodle):
POD=$(kubectl -n <ns> get pod -l app.kubernetes.io/component=web -o jsonpath='{.items[0].metadata.name}')
kubectl -n <ns> cp scripts/setup_test.php "$POD:/tmp/setup_test.php"
kubectl -n <ns> exec "$POD" -- php /tmp/setup_test.php
# -> prints SETUP_OK course=.. cmid=.. quiz=.. student=.. ; log in as student1 and attempt the quiz.
```

Not part of the required `validate-local.sh` matrix.
