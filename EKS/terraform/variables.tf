variable "aws_region" {
  description = "AWS region for the VPC, EKS cluster, RDS instance, and ECR repository."
  type        = string
  default     = "us-west-2"
}

variable "cluster_name" {
  description = "EKS cluster name. Also the prefix for the VPC, RDS instance, ECR repository, KMS key, and IAM roles."
  type        = string
  default     = "vault-pki-demo"

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{0,30}$", var.cluster_name))
    error_message = "cluster_name must start with a lowercase letter and use at most 31 lowercase letters, numbers, or hyphens."
  }
}

variable "cluster_version" {
  description = "Kubernetes version of the EKS control plane."
  type        = string
  default     = "1.37"
}

variable "vpc_cidr" {
  description = "CIDR of the laboratory VPC. Private, public, and database subnets are /24s carved from it."
  type        = string
  default     = "10.0.0.0/16"
}

variable "node_architecture" {
  description = "CPU architecture of the managed node group. The lab script builds the application image for the same platform."
  type        = string
  default     = "arm64"

  validation {
    condition     = contains(["arm64", "x86_64"], var.node_architecture)
    error_message = "node_architecture must be arm64 or x86_64."
  }
}

variable "node_instance_types" {
  description = "Instance types of the managed node group. Empty picks t4g.medium for arm64 and t3.medium for x86_64."
  type        = list(string)
  default     = []
}

variable "node_desired_size" {
  description = "Desired node count. The Vault chart spreads its replicas one per node, so keep this at least vault_replicas."
  type        = number
  default     = 3
}

variable "node_min_size" {
  description = "Minimum node count."
  type        = number
  default     = 3
}

variable "node_max_size" {
  description = "Maximum node count."
  type        = number
  default     = 5
}

variable "deploy_vault" {
  description = "Run Vault Enterprise in the cluster (Raft, KMS auto-unseal, TLS). Set false to use a Vault you already have; the lab script then needs VAULT_ADDR and VAULT_TOKEN, and that Vault must be able to reach RDS and the EKS API."
  type        = bool
  default     = true
}

variable "vault_license" {
  description = "Vault Enterprise license. Required when deploy_vault is true; the demo creates a Vault namespace, which is an Enterprise feature."
  type        = string
  default     = null
  sensitive   = true
}

variable "vault_kubernetes_namespace" {
  description = "Kubernetes namespace for the in-cluster Vault."
  type        = string
  default     = "vault"
}

variable "vault_image_tag" {
  description = "Tag of hashicorp/vault-enterprise."
  type        = string
  default     = "2.2.2-ent"
}

variable "vault_chart_version" {
  description = "Version of the hashicorp/vault Helm chart."
  type        = string
  default     = "0.35.0"
}

variable "vault_replicas" {
  description = "Vault server replicas in the Raft cluster."
  type        = number
  default     = 3

  validation {
    condition     = contains([1, 3, 5], var.vault_replicas)
    error_message = "vault_replicas must be 1, 3, or 5."
  }
}

variable "vso_chart_version" {
  description = "Version of the hashicorp/vault-secrets-operator Helm chart."
  type        = string
  default     = "2.0.0"
}

variable "postgres_engine_version" {
  description = "RDS for PostgreSQL engine version. A major version picks the current default minor."
  type        = string
  default     = "17"
}

variable "postgres_instance_class" {
  description = "RDS instance class."
  type        = string
  default     = "db.t4g.micro"
}

variable "postgres_database" {
  description = "Database that holds the demo table. Matches the application's POSTGRES_DB."
  type        = string
  default     = "demo"
}

variable "postgres_admin_username" {
  description = "RDS master user. Vault uses it to create and revoke the dynamic roles."
  type        = string
  default     = "vault"
}

variable "tags" {
  description = "Extra tags for every AWS resource."
  type        = map(string)
  default     = {}
}
