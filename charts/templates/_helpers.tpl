{{/* Common name/label helpers */}}
{{- define "moodle.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{- define "moodle.fullname" -}}
{{- if .Values.fullnameOverride -}}
{{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" -}}
{{- else -}}
{{- $name := default .Chart.Name .Values.nameOverride -}}
{{- if contains $name .Release.Name -}}
{{- .Release.Name | trunc 63 | trimSuffix "-" -}}
{{- else -}}
{{- printf "%s-%s" .Release.Name $name | trunc 63 | trimSuffix "-" -}}
{{- end -}}
{{- end -}}
{{- end -}}

{{- define "moodle.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{- define "moodle.labels" -}}
helm.sh/chart: {{ include "moodle.chart" . }}
{{ include "moodle.selectorLabels" . }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end -}}

{{- define "moodle.selectorLabels" -}}
app.kubernetes.io/name: {{ include "moodle.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end -}}

{{- define "moodle.serviceAccountName" -}}
{{- if .Values.serviceAccount.create -}}
{{- default (include "moodle.fullname" .) .Values.serviceAccount.name -}}
{{- else -}}
{{- default "default" .Values.serviceAccount.name -}}
{{- end -}}
{{- end -}}

{{- define "moodle.image" -}}
{{- printf "%s:%s" .Values.image.repository (.Values.image.tag | toString) -}}
{{- end -}}

{{/*
Secret name resolution. Precedence: per-group existingSecret > auth.existingSecret
(catch-all) > chart-managed Secret (inline auth.*, dev mode). The chart Secret is
only rendered when auth.existingSecret is empty (see secret.yaml).
*/}}
{{- define "moodle.defaultSecretName" -}}
{{- default (include "moodle.fullname" .) .Values.auth.existingSecret -}}
{{- end -}}
{{- define "moodle.dbSecretName" -}}
{{- default (include "moodle.defaultSecretName" .) .Values.externalDatabase.existingSecret -}}
{{- end -}}
{{- define "moodle.redisSecretName" -}}
{{- default (include "moodle.defaultSecretName" .) .Values.externalRedis.existingSecret -}}
{{- end -}}
{{- define "moodle.objectStoreSecretName" -}}
{{- default (include "moodle.defaultSecretName" .) .Values.objectfs.existingSecret -}}
{{- end -}}
{{- define "moodle.cdnSecretName" -}}
{{- $fallback := default (include "moodle.defaultSecretName" .) .Values.objectfs.existingSecret -}}
{{- default $fallback .Values.objectfs.delivery.tokena.existingSecret -}}
{{- end -}}
{{- define "moodle.cloudfrontSecretName" -}}
{{- $fallback := default (include "moodle.defaultSecretName" .) .Values.objectfs.existingSecret -}}
{{- default $fallback .Values.objectfs.delivery.cloudfront.existingSecret -}}
{{- end -}}
{{- define "moodle.adminSecretName" -}}
{{- include "moodle.defaultSecretName" . -}}
{{- end -}}

{{/*
Shared SECRET env (secretKeyRef). Used by web, cron, and both hook Jobs so a
freshly generated config.php is identical everywhere. Conditional on features.
*/}}
{{- define "moodle.secretEnv" -}}
- name: DB_PASS
  valueFrom:
    secretKeyRef:
      name: {{ include "moodle.dbSecretName" . }}
      key: db-password
{{- if .Values.externalDatabase.readReplica.enabled }}
- name: DB_PASS_REPLICA
  valueFrom:
    secretKeyRef:
      name: {{ include "moodle.dbSecretName" . }}
      key: db-password-replica
{{- end }}
- name: REDIS_PASSWORD
  valueFrom:
    secretKeyRef:
      name: {{ include "moodle.redisSecretName" . }}
      key: redis-password
- name: MOODLE_PASSWORD
  valueFrom:
    secretKeyRef:
      name: {{ include "moodle.adminSecretName" . }}
      key: admin-password
{{- if .Values.objectfs.enabled }}
- name: S3_ACCESS_KEY
  valueFrom:
    secretKeyRef:
      name: {{ include "moodle.objectStoreSecretName" . }}
      key: s3-access-key
- name: S3_SECRET_KEY
  valueFrom:
    secretKeyRef:
      name: {{ include "moodle.objectStoreSecretName" . }}
      key: s3-secret-key
{{- if eq .Values.objectfs.delivery.method "tokena" }}
- name: CDN_SIGNING_KEY
  valueFrom:
    secretKeyRef:
      name: {{ include "moodle.cdnSecretName" . }}
      key: cdn-signing-key
{{- end }}
{{- if eq .Values.objectfs.delivery.method "cloudfront" }}
- name: CLOUDFRONT_PRIVATE_KEY
  valueFrom:
    secretKeyRef:
      name: {{ include "moodle.cloudfrontSecretName" . }}
      key: cloudfront-private-key
{{- end }}
{{- end }}
{{- end -}}

{{/*
Shared volumes + volumeMounts (moodledata RWX, node-local localcache/tempdir,
scripts). Used by web, cron, and the configure Job (which needs moodledata).
*/}}
{{- define "moodle.volumes" -}}
- name: moodledata
  persistentVolumeClaim:
    claimName: {{ .Values.persistence.existingClaim | default (printf "%s-moodledata" (include "moodle.fullname" .)) }}
- name: localcache
  emptyDir:
    sizeLimit: {{ .Values.localcache.sizeLimit }}
- name: moodletemp
  emptyDir:
    sizeLimit: {{ .Values.tempdir.sizeLimit }}
- name: scripts
  configMap:
    name: {{ include "moodle.fullname" . }}-scripts
    defaultMode: 0755
{{- end -}}

{{- define "moodle.volumeMounts" -}}
- name: moodledata
  mountPath: /var/www/moodledata
- name: localcache
  mountPath: /var/www/localcache
- name: moodletemp
  mountPath: /var/www/moodletemp
- name: scripts
  mountPath: /scripts
{{- end -}}

{{/* Pod securityContext — image runs as uid/gid 65534 (nobody) */}}
{{- define "moodle.podSecurityContext" -}}
runAsNonRoot: true
runAsUser: 65534
runAsGroup: 65534
fsGroup: 65534
seccompProfile:
  type: RuntimeDefault
{{- end -}}

{{- define "moodle.containerSecurityContext" -}}
allowPrivilegeEscalation: false
{{- end -}}

{{/* Image pull secrets block */}}
{{- define "moodle.imagePullSecrets" -}}
{{- with .Values.image.pullSecrets }}
imagePullSecrets:
  {{- range . }}
  - name: {{ . }}
  {{- end }}
{{- end }}
{{- end -}}

{{/*
Database engine helpers.
The image driver is selected by externalDatabase.type -> DB_TYPE. PostgreSQL stays
the default; mysqli/mariadb are first-class. moodle.isMysqlFamily returns "true"/""
so callers can branch with `if`.
*/}}
{{- define "moodle.dbType" -}}
{{- .Values.externalDatabase.type | default "pgsql" -}}
{{- end -}}
{{- define "moodle.isMysqlFamily" -}}
{{- $t := include "moodle.dbType" . -}}
{{- if or (eq $t "mysqli") (eq $t "mariadb") -}}true{{- end -}}
{{- end -}}

{{/*
Effective DB port: explicit value wins; otherwise default by engine
(3306 for mysqli/mariadb, 5432 for pgsql). Call with a dict:
  (dict "type" <type> "port" <port>)
so the same logic serves the primary, the read replica, and the migrate Job.
*/}}
{{- define "moodle.dbPort" -}}
{{- $port := .port -}}
{{- if $port -}}
{{- $port -}}
{{- else if or (eq .type "mysqli") (eq .type "mariadb") -}}
3306
{{- else -}}
5432
{{- end -}}
{{- end -}}

{{/* wait-for-schema init container — gates web/cron until the migrate Job ran */}}
{{- define "moodle.waitForSchemaInit" -}}
- name: wait-for-schema
  image: {{ include "moodle.image" . }}
  imagePullPolicy: {{ .Values.image.pullPolicy }}
  securityContext:
    {{- include "moodle.containerSecurityContext" . | nindent 4 }}
  command: ["sh", "/scripts/wait-for-schema.sh"]
  envFrom:
    - configMapRef:
        name: {{ include "moodle.fullname" . }}-env
  env:
    {{- include "moodle.secretEnv" . | nindent 4 }}
  volumeMounts:
    - name: scripts
      mountPath: /scripts
{{- end -}}

{{/* DB-free liveness/startup probe (must hit 127.0.0.1 — nginx denies fpm-ping otherwise) */}}
{{- define "moodle.fpmPingExec" -}}
exec:
  command: ["sh", "-c", "curl -fsS http://127.0.0.1:8080/fpm-ping"]
{{- end -}}

{{/*
Validate the database engine selection. Rendered for its side effects (fail) from
configmap-env.yaml (which always renders), so a typo'd externalDatabase.type is
caught at template/lint time instead of at pod boot.
*/}}
{{- define "moodle.validateDatabase" -}}
{{- $t := include "moodle.dbType" . -}}
{{- $valid := list "pgsql" "mysqli" "mariadb" -}}
{{- if not (has $t $valid) -}}
{{- fail (printf "externalDatabase.type must be one of %v, got %q." $valid $t) -}}
{{- end -}}
{{- end -}}

{{/*
Validate the file-delivery selection. Rendered for its side effects (fail) from a
template that always renders (configmap-env.yaml). Catches misconfig at
template/lint time instead of at pod boot.
*/}}
{{- define "moodle.validateDelivery" -}}
{{- /* Guard against stale pre-`delivery` values silently falling back to streaming. */ -}}
{{- if hasKey .Values.objectfs "cdn" -}}
{{- fail "objectfs.cdn.* was replaced by objectfs.delivery.method=tokena (objectfs.delivery.tokena.*). See docs/cdn.md." -}}
{{- end -}}
{{- if hasKey .Values.objectfs "signingMethod" -}}
{{- fail "objectfs.signingMethod was replaced by objectfs.delivery.method (s3|cloudfront). See docs/cdn.md." -}}
{{- end -}}
{{- if hasKey .Values.objectfs "presignedUrls" -}}
{{- fail "objectfs.presignedUrls.* moved under objectfs.delivery (method + minFileSize/expiry/whitelist). See docs/cdn.md." -}}
{{- end -}}
{{- $m := .Values.objectfs.delivery.method -}}
{{- $valid := list "streaming" "s3" "cloudfront" "tokena" -}}
{{- if not (has $m $valid) -}}
{{- fail (printf "objectfs.delivery.method must be one of %v, got %q." $valid $m) -}}
{{- end -}}
{{- if and (ne $m "streaming") (not .Values.objectfs.enabled) -}}
{{- fail (printf "objectfs.delivery.method=%q requires objectfs.enabled=true." $m) -}}
{{- end -}}
{{- /* sizeThreshold: unset = auto; if set it must be a non-negative integer. */ -}}
{{- $st := .Values.objectfs.sizeThreshold -}}
{{- if not (kindIs "invalid" $st) -}}
{{- $isnum := or (kindIs "float64" $st) (kindIs "int64" $st) (kindIs "int" $st) -}}
{{- if or (not $isnum) (lt ($st | int64) 0) -}}
{{- fail (printf "objectfs.sizeThreshold must be a non-negative integer (bytes) or unset for auto; got %v." $st) -}}
{{- end -}}
{{- end -}}
{{- if eq $m "cloudfront" -}}
{{- $cf := .Values.objectfs.delivery.cloudfront -}}
{{- if or (empty $cf.domain) (empty $cf.keyPairId) -}}
{{- fail "objectfs.delivery.cloudfront.domain and .keyPairId are required for method=cloudfront." -}}
{{- end -}}
{{- if and (empty .Values.auth.cloudfrontPrivateKey) (empty $cf.existingSecret) (empty .Values.objectfs.existingSecret) (empty .Values.auth.existingSecret) -}}
{{- fail "method=cloudfront needs the private key: set auth.cloudfrontPrivateKey or an existingSecret holding 'cloudfront-private-key'." -}}
{{- end -}}
{{- end -}}
{{- if eq $m "tokena" -}}
{{- $t := .Values.objectfs.delivery.tokena -}}
{{- if empty $t.domain -}}
{{- fail "objectfs.delivery.tokena.domain is required for method=tokena." -}}
{{- end -}}
{{- if and (empty .Values.auth.cdnSigningKey) (empty $t.existingSecret) (empty .Values.objectfs.existingSecret) (empty .Values.auth.existingSecret) -}}
{{- fail "method=tokena needs the signing key: set auth.cdnSigningKey or an existingSecret holding 'cdn-signing-key'." -}}
{{- end -}}
{{- end -}}
{{- end -}}
