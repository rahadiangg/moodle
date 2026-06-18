# =============================================================================
# Security groups for the backing services. CCE manages its own node security
# groups; these gate SFS Turbo / RDS / DCS and allow traffic from the node
# subnet + the CCE pod network only. For a test env we allow-all from those two
# CIDRs (one rule per SG per CIDR) — tighten per-port for production.
# =============================================================================

resource "huaweicloud_networking_secgroup" "sfs" {
  name                  = "${var.cluster_name}-sfs"
  enterprise_project_id = local.eps_id
  delete_default_rules  = true
}

resource "huaweicloud_networking_secgroup" "rds" {
  name                  = "${var.cluster_name}-rds"
  enterprise_project_id = local.eps_id
  delete_default_rules  = true
}

resource "huaweicloud_networking_secgroup" "dcs" {
  name                  = "${var.cluster_name}-dcs"
  enterprise_project_id = local.eps_id
  delete_default_rules  = true
}

locals {
  # secgroup_id -> for each, open ingress from each backend source CIDR.
  backend_sg_rules = {
    for pair in setproduct(
      ["sfs", "rds", "dcs"],
      local.backend_source_cidrs
      ) : "${pair[0]}-${replace(pair[1], "/", "_")}" => {
      sg   = pair[0]
      cidr = pair[1]
    }
  }
  backend_sg_ids = {
    sfs = huaweicloud_networking_secgroup.sfs.id
    rds = huaweicloud_networking_secgroup.rds.id
    dcs = huaweicloud_networking_secgroup.dcs.id
  }
}

resource "huaweicloud_networking_secgroup_rule" "backend_ingress" {
  for_each          = local.backend_sg_rules
  security_group_id = local.backend_sg_ids[each.value.sg]
  direction         = "ingress"
  ethertype         = "IPv4"
  # No protocol/ports = all protocols (NFS 2049/111/20048, pg 5432, redis 6379).
  remote_ip_prefix = each.value.cidr
}
