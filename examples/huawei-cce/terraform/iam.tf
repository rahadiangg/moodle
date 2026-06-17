# =============================================================================
# Optional: a dedicated IAM user + permanent access key scoped to OBS, so the
# chart's s3-access-key / s3-secret-key aren't your root credentials. Disabled
# by default (create_obs_user=false) — then the existing_s3_* vars are used.
# IAM is global; these resources ignore region/enterprise project.
# =============================================================================

resource "huaweicloud_identity_user" "obs" {
  count    = var.create_obs_user ? 1 : 0
  name     = "${var.cluster_name}-obs"
  password = var.obs_user_password
  enabled  = true
}

# Grant OBS access on the enterprise project.
data "huaweicloud_identity_role" "obs" {
  count = var.create_obs_user ? 1 : 0
  name  = "OBS OperateAccess"
}

resource "huaweicloud_identity_user_role_assignment" "obs" {
  count                 = var.create_obs_user ? 1 : 0
  user_id               = huaweicloud_identity_user.obs[0].id
  role_id               = data.huaweicloud_identity_role.obs[0].id
  enterprise_project_id = local.eps_id
}

resource "huaweicloud_identity_access_key" "obs" {
  count   = var.create_obs_user ? 1 : 0
  user_id = huaweicloud_identity_user.obs[0].id
}

locals {
  s3_access_key = var.create_obs_user ? huaweicloud_identity_access_key.obs[0].id : var.existing_s3_access_key
  s3_secret_key = var.create_obs_user ? huaweicloud_identity_access_key.obs[0].secret : var.existing_s3_secret_key
}
