output "aws_region" {
  description = "AWS region of the lab."
  value       = var.aws_region
}

output "cluster_name" {
  description = "EKS cluster name."
  value       = module.eks.cluster_name
}

output "cluster_endpoint" {
  description = "EKS API endpoint. Vault uses it for Kubernetes auth when Vault runs outside the cluster."
  value       = module.eks.cluster_endpoint
}

output "cluster_ca_certificate" {
  description = "PEM CA of the EKS API."
  value       = base64decode(module.eks.cluster_certificate_authority_data)
}

output "configure_kubectl" {
  description = "Adds the cluster to your kubeconfig."
  value       = "aws eks update-kubeconfig --region ${var.aws_region} --name ${module.eks.cluster_name}"
}

output "ecr_repository_url" {
  description = "ECR repository for the application image."
  value       = aws_ecr_repository.app.repository_url
}

output "image_platform" {
  description = "Platform to build the application image for, matching the node group."
  value       = local.image_platform
}

output "postgres_address" {
  description = "RDS hostname, used by Vault and by the application."
  value       = aws_db_instance.postgres.address
}

output "postgres_port" {
  description = "RDS port."
  value       = aws_db_instance.postgres.port
}

output "postgres_database" {
  description = "Database that holds the demo table."
  value       = aws_db_instance.postgres.db_name
}

output "postgres_admin_username" {
  description = "RDS master user that Vault uses to manage dynamic roles."
  value       = aws_db_instance.postgres.username
}

output "postgres_admin_password" {
  description = "RDS master password. Passed to the Vault configuration; it is in this state file."
  value       = random_password.postgres_admin.result
  sensitive   = true
}

output "vault_in_cluster" {
  description = "Whether this configuration runs Vault in the cluster."
  value       = var.deploy_vault
}

output "vault_kubernetes_namespace" {
  description = "Kubernetes namespace of the in-cluster Vault, or null."
  value       = var.deploy_vault ? local.vault_ns : null
}

output "vault_internal_address" {
  description = "Vault address inside the cluster, used by the Vault Secrets Operator and in PKI AIA and CRL URLs, or null."
  value       = var.deploy_vault ? local.vault_address : null
}

output "vault_ca_cert" {
  description = "PEM CA of the in-cluster Vault listener, or null."
  value       = var.deploy_vault ? tls_self_signed_cert.vault_ca[0].cert_pem : null
}
