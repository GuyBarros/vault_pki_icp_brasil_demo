# The EBS CSI driver provisions the Vault Raft and audit volumes.
module "ebs_csi_irsa" {
  source  = "terraform-aws-modules/iam/aws//modules/iam-role-for-service-accounts-eks"
  version = "~> 5.0"

  role_name             = "${var.cluster_name}-ebs-csi-driver"
  attach_ebs_csi_policy = true

  oidc_providers = {
    main = {
      provider_arn               = module.eks.oidc_provider_arn
      namespace_service_accounts = ["kube-system:ebs-csi-controller-sa"]
    }
  }
}

# Vault pods assume this role through IRSA to use the auto-unseal key.
module "vault_irsa" {
  count = var.deploy_vault ? 1 : 0

  source  = "terraform-aws-modules/iam/aws//modules/iam-role-for-service-accounts-eks"
  version = "~> 5.0"

  role_name = "${var.cluster_name}-vault"

  role_policy_arns = {
    kms = aws_iam_policy.vault_kms[0].arn
  }

  oidc_providers = {
    main = {
      provider_arn               = module.eks.oidc_provider_arn
      namespace_service_accounts = ["${local.vault_ns}:vault"]
    }
  }
}

resource "aws_iam_policy" "vault_kms" {
  count = var.deploy_vault ? 1 : 0

  name        = "${var.cluster_name}-vault-kms"
  description = "Vault auto-unseal with the ${var.cluster_name} KMS key."

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "kms:Decrypt",
          "kms:Encrypt",
          "kms:DescribeKey",
        ]
        Resource = aws_kms_key.vault[0].arn
      },
    ]
  })
}
