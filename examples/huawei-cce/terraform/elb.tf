# =============================================================================
# Dedicated ELB for the CCE ingress. Smallest L7 flavor, single AZ, pay-per-use,
# with an auto-created traffic-billed EIP. The chart's ingress references this
# ELB by id (kubernetes.io/elb.id); CCE attaches the listeners. The EIP is the
# public entry point and the target of the moodle.onhuawei.cloud A record.
# =============================================================================

data "huaweicloud_elb_flavors" "l7" {
  type = "L7"
}

# HTTPS at the LB: the CCE ingress annotation kubernetes.io/elb.tls-certificate-ids
# needs an ELB certificate id (^[0-9a-z]{32}$), NOT the SCM id (scs...). So export
# the SCM/CCM cert and create an ELB certificate from it.
data "huaweicloud_ccm_certificate_export" "site" {
  count          = var.site_tls_enabled ? 1 : 0
  certificate_id = local.scm_certificate_id
}

resource "huaweicloud_elb_certificate" "site" {
  count                 = var.site_tls_enabled ? 1 : 0
  name                  = "${var.cluster_name}-site"
  type                  = "server"
  certificate           = data.huaweicloud_ccm_certificate_export.site[0].entire_certificate
  private_key           = data.huaweicloud_ccm_certificate_export.site[0].private_key
  enterprise_project_id = local.eps_id
}

resource "huaweicloud_elb_loadbalancer" "this" {
  name                  = var.elb_name
  vpc_id                = local.vpc_id
  ipv4_subnet_id        = local.ipv4_subnet_id
  availability_zone     = [var.availability_zone]
  l7_flavor_id          = data.huaweicloud_elb_flavors.l7.ids[0]
  enterprise_project_id = local.eps_id
  charging_mode         = "postPaid"

  # Auto-create + bind a traffic-billed EIP.
  iptype                = "5_bgp"
  bandwidth_charge_mode = "traffic"
  bandwidth_size        = 300
  sharetype             = "PER"
}
