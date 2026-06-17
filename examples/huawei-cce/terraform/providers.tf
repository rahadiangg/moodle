# Provider + backend. Credentials come from the environment so they never live in
# code or state-adjacent files:  export HW_ACCESS_KEY=...  HW_SECRET_KEY=...
# (HW_REGION_NAME optional; var.region is authoritative here).
terraform {
  required_version = ">= 1.3.0"
  required_providers {
    huaweicloud = {
      source  = "huaweicloud/huaweicloud"
      version = ">= 1.64.0"
    }
    local = {
      source  = "hashicorp/local"
      version = ">= 2.4.0"
    }
  }
}

provider "huaweicloud" {
  region = var.region
  # access_key / secret_key intentionally omitted — supplied via HW_ACCESS_KEY /
  # HW_SECRET_KEY environment variables.
  #
  # CCM/SCM (certificate manager) is NOT hosted in every region — AP-Jakarta
  # (ap-southeast-4) has no scm endpoint, so point it at AP-Singapore where
  # international accounts' certificates live.
  endpoints = {
    scm = var.scm_endpoint
  }
}
