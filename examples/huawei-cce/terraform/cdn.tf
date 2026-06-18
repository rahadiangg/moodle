# =============================================================================
# CDN domain in front of the PRIVATE OBS bucket, with Method-A token signing.
# These settings MUST match the chart's objectfs.delivery.tokena.* and the
# cdn-signing-key Secret, or every request 403s:
#   sign_method=sha256  -> tokena.algorithm: sha256
#   sign_arg=auth_key   -> tokena.authParam: auth_key  (chart default)
#   expire_time         -> tokena.validity
#   key                 -> Secret cdn-signing-key  (16-32 alphanumeric)
# Reusable: set create_cdn=false to point DNS at an existing CDN instead.
# =============================================================================

resource "huaweicloud_cdn_domain" "this" {
  count                 = var.create_cdn ? 1 : 0
  name                  = var.cdn_domain_name
  type                  = "web"
  service_area          = "outside_mainland_china"
  enterprise_project_id = local.eps_id

  sources {
    origin          = "${var.obs_bucket_name}.obs.${var.region}.myhuaweicloud.com"
    origin_type     = "obs_bucket"
    obs_bucket_type = "private"
    active          = 1
  }

  configs {
    dynamic "https_settings" {
      for_each = var.cdn_https_enabled ? [1] : []
      content {
        https_enabled      = true
        certificate_source = 2 # 0 = own cert, 2 = SCM
        certificate_name   = var.cdn_certificate_name
        scm_certificate_id = local.scm_certificate_id
        certificate_type   = "server"
        http2_enabled      = true
      }
    }
    url_signing {
      enabled     = true
      type        = "type_a"
      sign_method = "sha256"
      match_type  = "all"
      sign_arg    = "auth_key"
      key         = var.cdn_signing_key
      time_format = "dec"
      expire_time = var.cdn_validity
    }
  }
}

locals {
  cdn_domain = var.create_cdn ? huaweicloud_cdn_domain.this[0].name : var.existing_cdn_domain
  cdn_cname  = var.create_cdn ? huaweicloud_cdn_domain.this[0].cname : var.existing_cdn_cname
}
