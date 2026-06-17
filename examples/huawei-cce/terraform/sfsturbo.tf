# =============================================================================
# SFS Turbo — the ReadWriteMany volume for moodledata (required even with
# ObjectFS). STANDARD minimum is 500 GiB. Outputs (id + mount address) feed the
# csi-sfsturbo-subpath StorageClass in the parent example folder.
# =============================================================================

resource "huaweicloud_sfs_turbo" "this" {
  name                  = var.sfs_name
  size                  = var.sfs_size
  share_proto           = "NFS"
  share_type            = "STANDARD"
  vpc_id                = local.vpc_id
  subnet_id             = local.subnet_id
  security_group_id     = huaweicloud_networking_secgroup.sfs.id
  availability_zone     = var.availability_zone
  enterprise_project_id = local.eps_id
}
