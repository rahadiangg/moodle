# =============================================================================
# DNS records in the existing public zone onhuawei.cloud:
#   moodle.onhuawei.cloud  A     -> ELB EIP   (the Moodle site)
#   cdn.onhuawei.cloud     CNAME -> CDN cname (file delivery)
# =============================================================================

resource "huaweicloud_dns_recordset" "site" {
  zone_id = local.zone_id
  name    = "${var.site_host}."
  type    = "A"
  ttl     = 300
  records = [huaweicloud_elb_loadbalancer.this.ipv4_eip]
}

resource "huaweicloud_dns_recordset" "cdn" {
  count   = var.create_cdn_dns ? 1 : 0
  zone_id = local.zone_id
  name    = "${var.cdn_domain_name}."
  type    = "CNAME"
  ttl     = 300
  records = ["${local.cdn_cname}."]
}
