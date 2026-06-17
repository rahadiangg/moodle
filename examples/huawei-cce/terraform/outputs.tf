# =============================================================================
# Outputs + generated artifacts (a filled Helm values overlay and StorageClass).
# =============================================================================

locals {
  rds_host   = huaweicloud_rds_instance.this.private_ips[0]
  redis_host = huaweicloud_dcs_instance.this.private_ip
}

# Filled Helm overlay for `helm install`.
resource "local_file" "values" {
  filename = "${path.module}/generated-values.yaml"
  content = templatefile("${path.module}/templates/generated-values.yaml.tftpl", {
    image_repository = var.image_repository
    image_tag        = var.image_tag
    site_host        = var.site_host
    rds_host         = local.rds_host
    db_name          = var.db_name
    db_user          = var.db_user
    redis_host       = local.redis_host
    obs_bucket       = var.obs_bucket_name
    region           = var.region
    cdn_domain       = local.cdn_domain
    cdn_scheme       = var.cdn_https_enabled ? "https" : "http"
    cdn_validity     = var.cdn_validity
    sfs_size         = var.sfs_size
    elb_id           = huaweicloud_elb_loadbalancer.this.id
    site_scheme      = var.site_tls_enabled ? "https" : "http"
    site_ssl_proxy   = var.site_tls_enabled
    # reverseProxy stays off: the "accessed directly" guard only fires when it's on,
    # and it isn't needed here — sslProxy alone tells Moodle TLS is terminated at the LB.
    site_reverse_proxy     = false
    site_tls_enabled       = var.site_tls_enabled
    elb_tls_certificate_id = var.site_tls_enabled ? huaweicloud_elb_certificate.site[0].id : ""
  })
}

# Filled SFS Turbo subpath StorageClass to kubectl apply before installing.
resource "local_file" "storageclass" {
  filename = "${path.module}/generated-storageclass.yaml"
  content = templatefile("${path.module}/templates/generated-storageclass.yaml.tftpl", {
    sfs_id              = huaweicloud_sfs_turbo.this.id
    sfs_export_location = huaweicloud_sfs_turbo.this.export_location
  })
}

output "cluster_id" {
  value = huaweicloud_cce_cluster.this.id
}
output "cluster_api_eip" {
  description = "Public API endpoint EIP; fetch kubeconfig from the CCE console/CLI for this cluster."
  value       = huaweicloud_vpc_eip.cluster_api.address
}
output "node_eips" {
  value = huaweicloud_cce_node.this[*].public_ip
}
output "rds_host" {
  value = local.rds_host
}
output "redis_host" {
  value = local.redis_host
}
output "obs_bucket" {
  value = huaweicloud_obs_bucket.this.bucket
}
output "obs_endpoint" {
  value = "https://obs.${var.region}.myhuaweicloud.com"
}
output "sfs_turbo_id" {
  value = huaweicloud_sfs_turbo.this.id
}
output "sfs_turbo_mount" {
  value = huaweicloud_sfs_turbo.this.export_location
}
output "elb_id" {
  value = huaweicloud_elb_loadbalancer.this.id
}
output "elb_eip" {
  value = huaweicloud_elb_loadbalancer.this.ipv4_eip
}
output "cdn_domain" {
  value = local.cdn_domain
}
output "cdn_cname" {
  value = local.cdn_cname
}
output "scm_certificate_id" {
  value = local.scm_certificate_id
}
output "site_url" {
  value = "${var.site_tls_enabled ? "https" : "http"}://${var.site_host}"
}

# Cluster admin kubeconfig (sensitive). Write it with:
#   tofu output -raw kubeconfig > kubeconfig.yaml
output "kubeconfig" {
  value     = huaweicloud_cce_cluster.this.kube_config_raw
  sensitive = true
}

# Sensitive — for the moodle-secrets Secret (s3-access-key / s3-secret-key).
output "s3_access_key" {
  value     = local.s3_access_key
  sensitive = true
}
output "s3_secret_key" {
  value     = local.s3_secret_key
  sensitive = true
}
