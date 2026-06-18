# =============================================================================
# CCE Standard cluster (single master) + individual worker nodes, each with a
# pay-per-use, traffic-billed EIP (no NAT). We use huaweicloud_cce_node rather
# than a node pool because only the single-node resource exposes inline EIP
# creation. The cluster gets its own traffic EIP for kubectl/helm access.
# =============================================================================

# Public API endpoint EIP so helm/kubectl work from outside the VPC.
resource "huaweicloud_vpc_eip" "cluster_api" {
  enterprise_project_id = local.eps_id
  publicip {
    type = "5_bgp"
  }
  bandwidth {
    name        = "${var.cluster_name}-cce-api"
    size        = 5
    share_type  = "PER"
    charge_mode = "traffic"
  }
}

resource "huaweicloud_cce_cluster" "this" {
  name                   = var.cluster_name
  flavor_id              = var.cluster_flavor
  cluster_version        = var.cluster_version
  vpc_id                 = local.vpc_id
  subnet_id              = local.subnet_id
  container_network_type = "vpc-router"
  container_network_cidr = var.container_network_cidr
  eip                    = huaweicloud_vpc_eip.cluster_api.address
  enterprise_project_id  = local.eps_id
}

# Auto-pick a node flavor available in the AZ (e.g. AP-Jakarta has s7n.xlarge.2,
# not s6.xlarge.2) unless var.node_flavor is set explicitly.
data "huaweicloud_compute_flavors" "node" {
  availability_zone = var.availability_zone
  performance_type  = "normal"
  cpu_core_count    = var.node_vcpus
  memory_size       = var.node_memory
}

resource "huaweicloud_cce_node" "this" {
  count             = var.node_count
  cluster_id        = huaweicloud_cce_cluster.this.id
  name              = "${var.cluster_name}-node-${count.index + 1}"
  flavor_id         = var.node_flavor != "" ? var.node_flavor : data.huaweicloud_compute_flavors.node.ids[0]
  availability_zone = var.availability_zone
  os                = var.node_os
  password          = var.node_password

  root_volume {
    size       = var.node_root_volume_size
    volumetype = "SSD"
  }
  data_volumes {
    size       = var.node_data_volume_size
    volumetype = "SSD"
  }

  # Per-node EIP — pay-per-use, billed by traffic (matches the chosen no-NAT model).
  iptype                = "5_bgp"
  bandwidth_charge_mode = "traffic"
  bandwidth_size        = var.node_bandwidth_size
  sharetype             = "PER"
}
