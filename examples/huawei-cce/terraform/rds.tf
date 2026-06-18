# =============================================================================
# RDS for PostgreSQL — single instance, no HA, no read replica, pay-per-use.
# The chart's migrate Job creates the schema, but the database + role must
# pre-exist, so we create them here (database owned by the moodle account).
# =============================================================================

data "huaweicloud_rds_flavors" "pg" {
  db_type       = "PostgreSQL"
  db_version    = var.rds_pg_version
  instance_mode = "single"
  vcpus         = 2
  memory        = 4
}

resource "huaweicloud_rds_instance" "this" {
  name                  = var.rds_name
  flavor                = data.huaweicloud_rds_flavors.pg.flavors[0].name
  vpc_id                = local.vpc_id
  subnet_id             = local.subnet_id
  security_group_id     = huaweicloud_networking_secgroup.rds.id
  availability_zone     = [var.availability_zone]
  enterprise_project_id = local.eps_id
  charging_mode         = "postPaid"

  db {
    type     = "PostgreSQL"
    version  = var.rds_pg_version
    port     = 5432
    password = var.rds_root_password
  }

  volume {
    type = "CLOUDSSD"
    size = var.rds_volume_size
  }
}

resource "huaweicloud_rds_pg_account" "moodle" {
  instance_id = huaweicloud_rds_instance.this.id
  name        = var.db_user
  password    = var.db_user_password
}

resource "huaweicloud_rds_pg_database" "moodle" {
  instance_id = huaweicloud_rds_instance.this.id
  name        = var.db_name
  owner       = huaweicloud_rds_pg_account.moodle.name
}
