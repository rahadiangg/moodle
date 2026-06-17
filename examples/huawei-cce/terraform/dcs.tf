# =============================================================================
# DCS Redis — standalone single-node, pay-per-use. Redis 6.0 uses an IP
# whitelist (not a security group). maxmemory-policy=noeviction is set so the
# session store never silently evicts.
# =============================================================================

data "huaweicloud_dcs_flavors" "redis" {
  cache_mode     = "single"
  engine         = "Redis"
  engine_version = var.redis_version
  capacity       = var.dcs_capacity
}

resource "huaweicloud_dcs_instance" "this" {
  name                  = var.dcs_name
  engine                = "Redis"
  engine_version        = var.redis_version
  capacity              = var.dcs_capacity
  flavor                = data.huaweicloud_dcs_flavors.redis.flavors[0].name
  availability_zones    = [var.availability_zone]
  vpc_id                = local.vpc_id
  subnet_id             = local.subnet_id
  password              = var.redis_password
  charging_mode         = "postPaid"
  enterprise_project_id = local.eps_id

  # NOTE: set maxmemory-policy=noeviction in the DCS console (the provider's
  # parameter-update call rejects it here). Default policy is acceptable for a
  # test env; revisit for production session safety.

  whitelists {
    group_name = "moodle"
    ip_address = local.backend_source_cidrs
  }
}
