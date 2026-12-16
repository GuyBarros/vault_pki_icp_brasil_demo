data "aws_availability_zones" "available" {
  state = "available"

  filter {
    name   = "opt-in-status"
    values = ["opt-in-not-required"]
  }
}

locals {
  azs = slice(data.aws_availability_zones.available.names, 0, 3)

  node_instance_types = length(var.node_instance_types) > 0 ? var.node_instance_types : (
    var.node_architecture == "arm64" ? ["t4g.medium"] : ["t3.medium"]
  )
  node_ami_type  = var.node_architecture == "arm64" ? "AL2023_ARM_64_STANDARD" : "AL2023_x86_64_STANDARD"
  image_platform = var.node_architecture == "arm64" ? "linux/arm64" : "linux/amd64"

  vault_ns       = var.vault_kubernetes_namespace
  vault_address  = "https://vault.${local.vault_ns}.svc:8200"
  vault_replicas = range(var.vault_replicas)

  tags = merge(
    {
      Project   = "vault-pki-icp-brasil-demo"
      Cluster   = var.cluster_name
      Terraform = "true"
    },
    var.tags,
  )
}
