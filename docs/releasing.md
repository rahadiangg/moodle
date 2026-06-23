# Releasing

Two deliverables ship on **independent clocks**, each from its own git tag:

| Deliverable | Git tag         | Workflow             | Publishes to                                |
|-------------|-----------------|----------------------|---------------------------------------------|
| Image       | `image/v<moodle>-r<rev>` | `image-release.yml`  | `docker.io/rahadiangg/moodle`               |
| Helm chart  | `chart/v<semver>`        | `chart-release.yml`  | `oci://docker.io/rahadiangg/moodle-chart`   |

Every push/PR (no tag) runs `ci.yml` — lint + render (across DB types) and a no-push
image build on **both amd64 and arm64** (native runners) — so tags only ever release
already-validated code. (The CDN plugin's PHPUnit suite runs in its own repo's CI, not here.)

## Why image version ≠ chart version

The image tracks the **Moodle upstream version** plus our own rebuild counter; the
chart tracks **its own template changes**. They move independently — a chart-only
change (e.g. a new value) needs no image rebuild, and an image rebuild (Moodle
patch, base-OS CVE) needs no chart change. So they are versioned and released
separately. The chart *declares* which image it targets via `appVersion` +
`image.tag`; it is not versioned together with the image. This is the standard
downstream-packager model (cf. Bitnami).

## Image tags

Format: `<moodle-version>-r<rev>`

- `<moodle-version>` — exact upstream Moodle version (e.g. `4.5.11`).
- `-r<rev>` — **our** rebuild counter for that same Moodle version, bumped on a
  Dockerfile change, plugin bump, or base-OS CVE rebuild. (SemVer build metadata
  uses `+`, which Docker tags forbid, hence `-rN`.)

The single image always carries the CDN signer plugin — cloned from its own repo
([`moodle-local_objectfs_cdn`](https://github.com/rahadiangg/moodle-local_objectfs_cdn))
at the pinned `CDNPLUGIN_REF` tag in the `Dockerfile`, inert unless the chart enables
it. There is **no separate CDN image variant**. Shipping a new plugin version is a
`CDNPLUGIN_REF` bump + an `-r<rev>` image release.

### Rolling aliases (advance-only)

On each `image/*` release the workflow also moves a cascade of moving tags, but
**only forward** — it computes the newest version per line from the git tags, so a
backport rebuild of an older patch never drags an alias backward:

```
4.5.11-r3   immutable, never reassigned   ← pin this in prod
4.5.11      → newest rev of that patch
4.5         → newest patch+rev in the 4.5 line   ← LTS track
4           → newest in 4.x
```

No `latest` is published (ambiguous once a 5.x line exists). A future
`image/v5.0.0-r0` gets its own `5.0.0`/`5.0`/`5` aliases and leaves `4.5`/`4`
untouched.

## Chart versions

Independent SemVer. **MAJOR tracks the Moodle line:** `1.x` → Moodle 4.5,
a future `2.x` → Moodle 5.x. `appVersion` always names the exact Moodle version.

Bump rules:

| Change                                   | Bump   |
|------------------------------------------|--------|
| New blessed image (appVersion/tag only)  | patch  |
| Chart bugfix                             | patch  |
| Chart feature (new value/behavior)       | minor  |
| New Moodle line                          | major  |

`chart-release.yml` fails if the `chart/vX.Y.Z` tag doesn't equal
`charts/Chart.yaml: version`, so a tag can't ship an unbumped chart.

> The chart is **named `moodle-chart`** so `helm push` lands at
> `rahadiangg/moodle-chart` (Docker Hub allows only two-level repo paths). In-cluster
> resource/label names stay `moodle` via `nameOverride: moodle` in `values.yaml`.

## The release flow

**Cut a new image** (e.g. Moodle 4.5.12 patch):

1. The workflow derives the Moodle version from the git tag and passes it as
   `--build-arg MOODLE_IMAGE_TAG=v4.5.12`, so a pure patch needs **no code change**.
   Only edit the `Dockerfile` when something else changes (plugin branches, base
   tweaks); keeping its `ARG MOODLE_IMAGE_TAG` default current is nice for local
   builds but not required for CI.
2. Tag and push: `git tag image/v4.5.12-r0 && git push origin image/v4.5.12-r0`.
3. CI builds a multi-arch manifest (amd64 + arm64) and pushes `4.5.12-r0` + advance-only aliases.

### Multi-arch build (how `image-release.yml` works)

The image is a **manifest list** covering `linux/amd64` + `linux/arm64`:

1. **prepare** — validates the tag, computes the advance-only aliases, and runs two
   guards: a **base-image preflight** (`erseco/alpine-moodle:v<moodle>` must publish
   *both* arch manifests — this is why arm64 was unreliable before) and the
   immutability guard (refuse to overwrite an existing `-r<rev>`).
2. **build** (matrix) — each arch builds **natively** on its own runner
   (`ubuntu-24.04` / `ubuntu-24.04-arm`, **no QEMU**) and pushes **by digest**.
   `provenance`/`sbom` are **off** so the digests merge cleanly and the result is
   also Huawei-SWR-compatible.
3. **merge** — `docker buildx imagetools create` assembles the manifest list, tags it
   with the immutable tag + aliases, and verifies the published manifest is multi-arch.

> GitHub's `ubuntu-24.04-arm` hosted runners are free for **public** repos; private
> repos must enable arm64 hosted runners. If unavailable, change the arm64 matrix leg
> to a QEMU build (`docker/setup-qemu-action` + `platforms: linux/arm64` on `ubuntu-24.04`)
> — keep the prepare preflight either way.

**Bless it into the chart** (the manual link between the two clocks):

1. Bump `charts/Chart.yaml: appVersion: "4.5.12"` and `charts/values.yaml:
   image.tag: "4.5.12-r0"`, bump `version:` per the rules above, commit.
2. Tag and push: `git tag chart/v1.1.1 && git push origin chart/v1.1.1`.
3. CI lints/renders, packages, and pushes the OCI chart.

**Chart-only change** (no image): bump `version:` only, tag `chart/vX.Y.Z`.

## Parallel lines (when Moodle 5.x lands)

Stay on a single `main` and let the git tag carry the line — the workflows derive
everything from the tag, so `image/v5.0.0-r0` and `chart/v2.0.0` Just Work
alongside the 4.5 releases. Cut a frozen `4.5` branch only if the two lines'
Dockerfile/chart diverge enough that one tree can't cleanly serve both (e.g. the
CDN plugin / ObjectFS pins become incompatible), or you want 4.5 to be
security-only. A shared fix then costs a backport (two chart releases, e.g.
`2.0.1` + `1.1.3`).

## Required repo configuration (one-time)

- **Secrets:** `DOCKERHUB_USERNAME`, `DOCKERHUB_TOKEN` (a write-scoped Docker Hub
  access token).
- **Docker Hub repos:** `rahadiangg/moodle` (image) and `rahadiangg/moodle-chart`
  (chart) — created on first push; make them public if the artifacts should be
  openly pullable.
