# =============================================================================
# Inputs. Defaults reflect the user's existing Huawei Cloud account
# (region ap-southeast-4 / AP-Jakarta, VPC vpc-rahadiangg, zone onhuawei.cloud,
# enterprise project rahadiangg). Secrets have NO defaults — supply via a
# git-ignored *.tfvars or -var. Everything is pay-per-use and single-AZ.
# =============================================================================

variable "region" {
  description = "Huawei Cloud region (AP-Jakarta)."
  type        = string
  default     = "ap-southeast-4"
}

variable "scm_endpoint" {
  description = "CCM/SCM endpoint. SCM isn't hosted in AP-Jakarta; international accounts use AP-Singapore."
  type        = string
  default     = "https://scm.ap-southeast-1.myhuaweicloud.com"
}

variable "availability_zone" {
  description = "Single AZ used for every zonal resource."
  type        = string
  default     = "ap-southeast-4a"
}

# --- Reuse-or-create: enterprise project -------------------------------------
variable "create_enterprise_project" {
  type    = bool
  default = false
}
variable "enterprise_project_name" {
  type    = string
  default = "rahadiangg"
}

# --- Reuse-or-create: VPC ----------------------------------------------------
variable "create_vpc" {
  type    = bool
  default = false
}
variable "existing_vpc_name" {
  type    = string
  default = "vpc-rahadiangg"
}
variable "vpc_cidr" {
  description = "Only used when create_vpc = true."
  type        = string
  default     = "192.168.0.0/16"
}

# --- Reuse-or-create: subnet (default: create a fresh subnet in the VPC) ------
variable "create_subnet" {
  type    = bool
  default = true
}
variable "subnet_name" {
  type    = string
  default = "moodle-subnet"
}
variable "subnet_cidr" {
  description = "Must be a free range inside the VPC CIDR."
  type        = string
  default     = "192.168.64.0/24"
}
variable "subnet_gateway" {
  type    = string
  default = "192.168.64.1"
}

variable "container_network_cidr" {
  description = "CCE container (pod) network; must not overlap the VPC. Opened on RDS/DCS/SFS SGs."
  type        = string
  default     = "172.16.0.0/16"
}

# --- Reuse-or-create: DNS zone -----------------------------------------------
variable "create_dns_zone" {
  type    = bool
  default = false
}
variable "dns_zone_name" {
  description = "Public zone, trailing dot required."
  type        = string
  default     = "onhuawei.cloud."
}

# --- Reuse-or-create: SCM certificate (default: reuse the one already pushed) -
variable "create_scm_certificate" {
  type    = bool
  default = false
}
variable "existing_scm_certificate_id" {
  description = "SCM certificate ID for *.onhuawei.cloud (used by ELB ingress TLS + CDN)."
  type        = string
  default     = ""
}
variable "scm_certificate_name" {
  type    = string
  default = "moodle-onhuawei-cloud"
}
variable "scm_certificate_body" {
  description = "PEM cert chain, only when create_scm_certificate = true."
  type        = string
  default     = ""
}
variable "scm_certificate_private_key" {
  description = "PEM private key, only when create_scm_certificate = true."
  type        = string
  default     = ""
  sensitive   = true
}

# --- Cluster -----------------------------------------------------------------
variable "cluster_name" {
  type    = string
  default = "moodle"
}
variable "cluster_flavor" {
  description = "cce.s1.small = single-master (cheapest)."
  type        = string
  default     = "cce.s1.small"
}
variable "cluster_version" {
  description = "Empty = provider default (latest supported)."
  type        = string
  default     = null
}

# --- Worker nodes (individual cce_node so each gets a traffic EIP) ------------
variable "node_count" {
  type    = number
  default = 2
}
variable "node_flavor" {
  description = "Explicit ECS flavor for nodes. Empty = auto-pick a normal flavor matching node_vcpus/node_memory in the AZ."
  type        = string
  default     = ""
}
variable "node_vcpus" {
  description = "Used to auto-pick node_flavor when it's empty."
  type        = number
  default     = 4
}
variable "node_memory" {
  description = "GB. Used to auto-pick node_flavor when it's empty."
  type        = number
  default     = 8
}
variable "node_os" {
  description = "Node image. Must be supported by the cluster's CCE version."
  type        = string
  default     = "Huawei Cloud EulerOS 2.0"
}
variable "node_password" {
  description = "Root/login password for the worker ECSs."
  type        = string
  sensitive   = true
}
variable "node_root_volume_size" {
  type    = number
  default = 50
}
variable "node_data_volume_size" {
  type    = number
  default = 100
}
variable "node_bandwidth_size" {
  description = "Per-node EIP bandwidth cap (Mbit/s); traffic-billed, so this only caps rate."
  type        = number
  default     = 300
}

# --- SFS Turbo (shared moodledata, RWX) --------------------------------------
variable "sfs_name" {
  type    = string
  default = "moodle-data"
}
variable "sfs_size" {
  description = "GiB. STANDARD minimum is 500."
  type        = number
  default     = 500
}

# --- RDS for PostgreSQL (single instance, no replica) ------------------------
variable "rds_name" {
  type    = string
  default = "moodle-pg"
}
variable "rds_pg_version" {
  type    = string
  default = "16"
}
variable "rds_volume_size" {
  type    = number
  default = 40
}
variable "rds_root_password" {
  description = "RDS admin (root) password."
  type        = string
  sensitive   = true
}
variable "db_name" {
  type    = string
  default = "moodle"
}
variable "db_user" {
  type    = string
  default = "moodle"
}
variable "db_user_password" {
  description = "Password for the moodle DB account (-> Secret db-password)."
  type        = string
  sensitive   = true
}

# --- DCS Redis (standalone single-node) --------------------------------------
variable "dcs_name" {
  type    = string
  default = "moodle-redis"
}
variable "redis_version" {
  type    = string
  default = "6.0"
}
variable "dcs_capacity" {
  description = "GB. Smallest single-node options: 0.125, 0.25, 0.5, 1, 2."
  type        = number
  default     = 1
}
variable "redis_password" {
  description = "DCS auth password (-> Secret redis-password)."
  type        = string
  sensitive   = true
}

# --- OBS bucket + access credentials -----------------------------------------
variable "obs_bucket_name" {
  description = "Globally-unique OBS bucket name."
  type        = string
}
variable "create_obs_user" {
  description = "true: create a dedicated IAM user + access key with OBS access. false: use the existing AK/SK below."
  type        = bool
  default     = false
}
variable "obs_user_password" {
  description = "Login password for the created OBS IAM user (only when create_obs_user = true)."
  type        = string
  default     = ""
  sensitive   = true
}
variable "existing_s3_access_key" {
  description = "OBS access key (-> Secret s3-access-key) when create_obs_user = false."
  type        = string
  default     = ""
  sensitive   = true
}
variable "existing_s3_secret_key" {
  description = "OBS secret key (-> Secret s3-secret-key) when create_obs_user = false."
  type        = string
  default     = ""
  sensitive   = true
}

# --- ELB ---------------------------------------------------------------------
variable "elb_name" {
  type    = string
  default = "moodle-elb"
}

# --- CDN (reuse-or-create) ---------------------------------------------------
variable "create_cdn" {
  type    = bool
  default = true
}
variable "cdn_https_enabled" {
  description = "Serve the CDN over HTTPS using the SCM cert. Default off — SCM-cert binding on CDN needs the cert name/push sorted; token-auth works over HTTP meanwhile."
  type        = bool
  default     = false
}
variable "site_tls_enabled" {
  description = "Terminate TLS for the Moodle site at the ELB (needs a moodle-tls secret or LB cert). Default off = HTTP."
  type        = bool
  default     = false
}
variable "cdn_domain_name" {
  type    = string
  default = "cdn.onhuawei.cloud"
}
variable "cdn_certificate_name" {
  description = "Label for the CDN HTTPS cert (3-32 chars). Required when cdn_https_enabled."
  type        = string
  default     = "moodle-cdn"
}
variable "existing_cdn_domain" {
  description = "When create_cdn = false."
  type        = string
  default     = ""
}
variable "existing_cdn_cname" {
  description = "When create_cdn = false."
  type        = string
  default     = ""
}
variable "create_cdn_dns" {
  description = "Create the cdn CNAME recordset (skip if reusing a CDN whose DNS already exists)."
  type        = bool
  default     = true
}
variable "cdn_signing_key" {
  description = "Method-A token signing key, 16-32 alphanumeric. MUST equal the chart's cdn-signing-key Secret."
  type        = string
  sensitive   = true
}
variable "cdn_validity" {
  description = "Token validity window (seconds). MUST equal objectfs.delivery.tokena.validity."
  type        = number
  default     = 1800
}

# --- DNS / site --------------------------------------------------------------
variable "site_host" {
  type    = string
  default = "moodle.onhuawei.cloud"
}

# --- Rendered values (image used by the chart; pulled from Docker Hub) --------
variable "image_repository" {
  type    = string
  default = "docker.io/rahadiangg/moodle"
}
variable "image_tag" {
  type    = string
  default = "4.5.11-r0"
}
