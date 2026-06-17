# =============================================================================
# OBS bucket for ObjectFS (Moodle filedir). Private — the CDN pulls with
# authorization; the bucket is never public. Single-AZ (no cross-AZ redundancy).
# =============================================================================

resource "huaweicloud_obs_bucket" "this" {
  bucket                = var.obs_bucket_name
  acl                   = "private"
  storage_class         = "STANDARD"
  region                = var.region
  enterprise_project_id = local.eps_id
}
