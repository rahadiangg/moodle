# =============================================================================
# Reuse-or-create the shared resources the account may already own, resolving a
# single local.* for each so the rest of the config never branches.
# =============================================================================

# --- Enterprise project ------------------------------------------------------
data "huaweicloud_enterprise_project" "this" {
  count = var.create_enterprise_project ? 0 : 1
  name  = var.enterprise_project_name
}
resource "huaweicloud_enterprise_project" "this" {
  count = var.create_enterprise_project ? 1 : 0
  name  = var.enterprise_project_name
}

# --- VPC ---------------------------------------------------------------------
data "huaweicloud_vpc" "this" {
  count = var.create_vpc ? 0 : 1
  name  = var.existing_vpc_name
}
resource "huaweicloud_vpc" "this" {
  count                 = var.create_vpc ? 1 : 0
  name                  = var.existing_vpc_name
  cidr                  = var.vpc_cidr
  enterprise_project_id = local.eps_id
}

# --- Subnet (default: create a fresh one inside the VPC) ----------------------
data "huaweicloud_vpc_subnet" "this" {
  count  = var.create_subnet ? 0 : 1
  name   = var.subnet_name
  vpc_id = local.vpc_id
}
resource "huaweicloud_vpc_subnet" "this" {
  count      = var.create_subnet ? 1 : 0
  name       = var.subnet_name
  cidr       = var.subnet_cidr
  gateway_ip = var.subnet_gateway
  vpc_id     = local.vpc_id
}

# --- DNS zone ----------------------------------------------------------------
data "huaweicloud_dns_zones" "this" {
  count     = var.create_dns_zone ? 0 : 1
  name      = var.dns_zone_name
  zone_type = "public"
}
resource "huaweicloud_dns_zone" "this" {
  count                 = var.create_dns_zone ? 1 : 0
  name                  = var.dns_zone_name
  zone_type             = "public"
  enterprise_project_id = local.eps_id
}

# --- SCM certificate (default: reuse the one already pushed to CCM) -----------
resource "huaweicloud_scm_certificate" "this" {
  count                 = var.create_scm_certificate ? 1 : 0
  name                  = var.scm_certificate_name
  certificate           = var.scm_certificate_body
  private_key           = var.scm_certificate_private_key
  enterprise_project_id = local.eps_id
}

locals {
  eps_id    = var.create_enterprise_project ? huaweicloud_enterprise_project.this[0].id : data.huaweicloud_enterprise_project.this[0].id
  vpc_id    = var.create_vpc ? huaweicloud_vpc.this[0].id : data.huaweicloud_vpc.this[0].id
  subnet_id = var.create_subnet ? huaweicloud_vpc_subnet.this[0].id : data.huaweicloud_vpc_subnet.this[0].id
  # Dedicated ELB / SFS want the underlying IPv4 (neutron) subnet id.
  ipv4_subnet_id     = var.create_subnet ? huaweicloud_vpc_subnet.this[0].ipv4_subnet_id : data.huaweicloud_vpc_subnet.this[0].ipv4_subnet_id
  subnet_cidr        = var.create_subnet ? var.subnet_cidr : data.huaweicloud_vpc_subnet.this[0].cidr
  zone_id            = var.create_dns_zone ? huaweicloud_dns_zone.this[0].id : data.huaweicloud_dns_zones.this[0].zones[0].id
  scm_certificate_id = var.create_scm_certificate ? huaweicloud_scm_certificate.this[0].id : var.existing_scm_certificate_id

  # Backend SGs accept traffic from the node subnet and the CCE pod network.
  backend_source_cidrs = [local.subnet_cidr, var.container_network_cidr]
}
