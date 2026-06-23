# =============================================================================
# Moodle (erseco/alpine-moodle) + Catalyst ObjectFS + local_aws (AWS SDK)
# -----------------------------------------------------------------------------
# Plugin CODE is baked in here (reproducible, survives pod restarts/scaling and
# does NOT depend on GitHub being reachable during autoscale). Plugin SETTINGS
# (bucket, keys, endpoint) are applied at runtime via Moosh from the Helm chart.
#
# Target: Moodle 4.5 LTS (branch 405) — chosen because Catalyst ObjectFS
# officially supports it (supported = [404, 405]); no 5.x branch exists yet.
#
# VERIFIED against erseco/alpine-moodle:v4.5.11 (2026-06):
#   * Moodle source is baked at /var/www/html, OWNED BY nobody:nobody.
#   * 4.5 has NO /public restructure, so plugins go under
#     /var/www/html/{admin/tool,local} (the /public layout is 5.0+ only).
#   * Moosh is bundled at /usr/local/bin/moosh (we do not install it).
#   * config.php is generated at runtime; dataroot=/var/www/moodledata.
# =============================================================================

# Pin to a concrete Moodle version: https://hub.docker.com/r/erseco/alpine-moodle/tags
ARG MOODLE_IMAGE_TAG=v4.5.11
FROM erseco/alpine-moodle:${MOODLE_IMAGE_TAG} AS runtime

# Plugin branches. ObjectFS MOODLE_404_STABLE declares supported=[404,405] and
# is its default/most-maintained branch. local_aws has no per-version stable
# branch (it is just the AWS SDK); master is the rolling branch. Verify:
#   https://github.com/catalyst/moodle-tool_objectfs/branches
#   https://github.com/catalyst/moodle-local_aws/branches
ARG OBJECTFS_BRANCH=MOODLE_404_STABLE
ARG LOCALAWS_BRANCH=master

# CDN signer plugin — a standalone, open-source plugin repo, pinned to a release
# tag. Subclasses ObjectFS (no patch to it); inert until the Helm chart activates
# it (objectfs.delivery.method=tokena). Repo:
#   https://github.com/rahadiangg/moodle-local_objectfs_cdn
ARG CDNPLUGIN_REPO=https://github.com/rahadiangg/moodle-local_objectfs_cdn.git
ARG CDNPLUGIN_REF=v1.0.0

# Moodle 4.5 code root (admin/tool, local, lib/setup.php live directly here).
ARG MOODLE_WWWROOT=/var/www/html

USER root
RUN set -eux; \
    apk add --no-cache --virtual .build-deps git; \
    \
    # ObjectFS: redirects Moodle's filedir -> S3-compatible storage (Huawei OBS)
    git clone --depth 1 --branch "${OBJECTFS_BRANCH}" \
        https://github.com/catalyst/moodle-tool_objectfs.git \
        "${MOODLE_WWWROOT}/admin/tool/objectfs"; \
    \
    # local_aws: ships the AWS SDK for PHP that ObjectFS's S3 client needs
    git clone --depth 1 --branch "${LOCALAWS_BRANCH}" \
        https://github.com/catalyst/moodle-local_aws.git \
        "${MOODLE_WWWROOT}/local/aws"; \
    \
    # CDN signer plugin: external repo, pinned tag. Subclasses ObjectFS (no patch);
    # inert until the chart activates it (objectfs.delivery.method=tokena).
    git clone --depth 1 --branch "${CDNPLUGIN_REF}" \
        "${CDNPLUGIN_REPO}" \
        "${MOODLE_WWWROOT}/local/objectfs_cdn"; \
    \
    # Drop VCS metadata and build deps; fix ownership to match the rest of the tree
    rm -rf "${MOODLE_WWWROOT}/admin/tool/objectfs/.git" \
           "${MOODLE_WWWROOT}/local/aws/.git" \
           "${MOODLE_WWWROOT}/local/objectfs_cdn/.git"; \
    apk del .build-deps; \
    chown -R nobody:nobody \
        "${MOODLE_WWWROOT}/admin/tool/objectfs" \
        "${MOODLE_WWWROOT}/local/aws" \
        "${MOODLE_WWWROOT}/local/objectfs_cdn"

# Sanity-check at build time that the plugins landed where Moodle will load them.
RUN test -f "${MOODLE_WWWROOT}/admin/tool/objectfs/version.php" \
 && test -d "${MOODLE_WWWROOT}/local/aws/sdk" \
 && test -f "${MOODLE_WWWROOT}/local/objectfs_cdn/classes/client.php" \
 && test -f "${MOODLE_WWWROOT}/local/objectfs_cdn/classes/file_system.php"

# -----------------------------------------------------------------------------
# Templatize the PHP-FPM pool so the Helm chart can tune it per pod (this is the
# connection-storm lever at scale). The base image hardcodes pm.max_children=100;
# the erseco entrypoint runs `envsubst` over www.conf at boot, so we replace the
# literals with ${...} placeholders and ship ENV defaults that preserve current
# behavior. The single quotes + \$ keep the placeholder literal past both the
# Docker parser and the build shell, so envsubst can fill it at runtime.
# -----------------------------------------------------------------------------
USER root
RUN set -eux; \
    conf=/etc/php83/php-fpm.d/www.conf; \
    sed -i \
      -e 's|^pm = .*|pm = \${PHP_FPM_PM}|' \
      -e 's|^pm.max_children = .*|pm.max_children = \${PHP_FPM_MAX_CHILDREN}|' \
      -e 's|^pm.max_requests = .*|pm.max_requests = \${PHP_FPM_MAX_REQUESTS}|' \
      "$conf"; \
    grep -E '^pm(\s*=|\.max_children|\.max_requests)' "$conf"

# Quote human-input args in the base image's install script. Upstream passes
# `--fullname=$MOODLE_SITENAME` etc. UNQUOTED, so a site name with spaces (e.g.
# "Pesona Edukasi") breaks first install with "Unrecognised options". Targeted
# (only the human-input args); the grep guard fails the build if the upstream
# script is renamed/changed so the patch can't silently no-op.
USER root
RUN set -eux; \
    s=/docker-entrypoint-init.d/02-configure-moodle.sh; \
    sed -i \
      -e 's/--fullname=\$MOODLE_SITENAME/--fullname="$MOODLE_SITENAME"/g' \
      -e 's/--adminpass=\$MOODLE_PASSWORD/--adminpass="$MOODLE_PASSWORD"/g' \
      -e 's/--username=\$MOODLE_USERNAME/--username="$MOODLE_USERNAME"/g' \
      -e 's/--password=\$MOODLE_PASSWORD/--password="$MOODLE_PASSWORD"/g' \
      -e 's/--email=\$MOODLE_EMAIL/--email="$MOODLE_EMAIL"/g' \
      "$s"; \
    grep -qF -- '--fullname="$MOODLE_SITENAME"' "$s"; \
    grep -qF -- '--adminpass="$MOODLE_PASSWORD"' "$s"

# Defaults match the stock image (ondemand/100); the chart overrides via env.
ENV PHP_FPM_PM=ondemand \
    PHP_FPM_MAX_CHILDREN=100 \
    PHP_FPM_MAX_REQUESTS=2000

USER nobody

# CI builds/pushes this as a MULTI-ARCH manifest (linux/amd64 + linux/arm64) on an
# `image/v<moodle>-r<rev>` tag — each arch builds natively, then a merge job
# assembles the manifest list. See docs/releasing.md. Manual build from the project
# root (on Apple Silicon, --platform linux/arm64 builds natively). Huawei SWR rejects
# buildx attestation manifests, so disable them there:
#   docker buildx build --platform linux/amd64,linux/arm64 --provenance=false --sbom=false \
#     -t <registry>/moodle:4.5.11-r1 --push .
#
# The CDN signer plugin is developed and tested in its own repo
# (https://github.com/rahadiangg/moodle-local_objectfs_cdn); its PHPUnit suite +
# CI live there, so this image no longer carries a test stage.
