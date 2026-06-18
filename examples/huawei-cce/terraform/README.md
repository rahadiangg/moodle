# Terraform — Moodle environment on Huawei Cloud (AP-Jakarta)

Reproduces the cloud prerequisites for the [Huawei CCE example](../) in one
`terraform apply`: CCE cluster + worker nodes (per-node traffic EIP, **no NAT**),
SFS Turbo (RWX moodledata), RDS PostgreSQL (single), DCS Redis (standalone), OBS
bucket, a dedicated ELB, and a CDN domain with Method-A token signing — plus the
DNS records in `onhuawei.cloud`. Everything is **pay-per-use, single-AZ, smallest
workable size**. Works with `terraform` or `tofu` (OpenTofu).

This provisions **cloud infra only** — it then writes a filled `generated-values.yaml`
and `generated-storageclass.yaml` you use to deploy the chart.

## Reuse vs create

Shared resources you already own are **reused by default**; flip a `create_*` var
to provision new ones instead:

| Resource | Default | Toggle |
|---|---|---|
| Enterprise project `rahadiangg` | reuse | `create_enterprise_project` |
| VPC `vpc-rahadiangg` | reuse | `create_vpc` |
| Subnet | **create** new in the VPC | `create_subnet` |
| DNS zone `onhuawei.cloud` | reuse | `create_dns_zone` |
| SCM certificate | reuse (`existing_scm_certificate_id`) | `create_scm_certificate` |
| CDN domain `cdn.onhuawei.cloud` | **create** | `create_cdn` |

## 1. Credentials & vars

```bash
export HW_ACCESS_KEY=...    # never goes in any file
export HW_SECRET_KEY=...
cp terraform.tfvars.example terraform.tfvars   # git-ignored; fill in the REPLACE_* + secrets
```

## 2. Apply

```bash
terraform init        # or: tofu init
terraform plan        # confirm: cluster, 2 nodes w/ traffic EIPs, SFS, RDS+db, DCS, OBS, ELB+EIP, CDN, DNS — and NO NAT gateway
terraform apply
```

## 3. Deploy Moodle (uses the generated files)

```bash
# kubeconfig for the cluster: CCE console -> Cluster -> Connection (public, via the API EIP),
# or `hcloud`/CCE CLI. Then:
kubectl apply -f generated-storageclass.yaml

kubectl create namespace moodle
kubectl -n moodle create secret generic moodle-secrets \
  --from-literal=db-password="<db_user_password>" \
  --from-literal=redis-password="<redis_password>" \
  --from-literal=admin-password="<choose-an-admin-password>" \
  --from-literal=s3-access-key="$(terraform output -raw s3_access_key)" \
  --from-literal=s3-secret-key="$(terraform output -raw s3_secret_key)" \
  --from-literal=cdn-signing-key="<cdn_signing_key>"   # SAME value as var.cdn_signing_key

# TLS secret for the ingress host (from your onhuawei.cloud cert), or wire the SCM
# cert via the CCE ELB annotation instead:
# kubectl -n moodle create secret tls moodle-tls --cert=fullchain.pem --key=privkey.pem

helm upgrade --install moodle ../../../charts -n moodle -f generated-values.yaml
helm test moodle -n moodle
```

Then `curl https://moodle.onhuawei.cloud/login/index.php` (200/303), upload a file,
and confirm it serves via a signed `cdn.onhuawei.cloud` URL.

## Notes / caveats

- **No NAT:** worker nodes pull `docker.io/rahadiangg/moodle` over their per-node
  traffic EIPs. If the Docker Hub repo is private, add an `imagePullSecret` in the
  values. OBS/RDS/DCS are reached over the internal VPC network.
- **CDN ↔ chart parity:** `cdn_signing_key`, `cdn_validity`, and `sha256`/`auth_key`
  must match the chart's `objectfs.delivery.tokena.*` and the `cdn-signing-key`
  Secret, or the CDN returns 403. The signing key must be 16–32 alphanumeric.
- **CDN cache key:** set the CDN to **ignore the `auth_key` parameter** in its cache
  key (console step if not exposed by the provider) — otherwise edge caching is
  defeated.
- **Subnet:** a new subnet is created in the existing VPC; set `subnet_cidr` to a
  free range. To reuse an existing subnet set `create_subnet=false` + `subnet_name`.
- **Flavors** (RDS/DCS/ELB) are chosen dynamically via data sources for the region;
  node/cluster flavors are vars you can tune down.

## Teardown

```bash
terraform destroy
```
SFS Turbo uses `archive-on-delete` in the StorageClass (PVC data is retained), and
the OBS bucket must be emptied before it can be destroyed.
