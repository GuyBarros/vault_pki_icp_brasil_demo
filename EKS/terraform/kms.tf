resource "aws_kms_key" "vault" {
  count = var.deploy_vault ? 1 : 0

  description             = "Vault auto-unseal for ${var.cluster_name}"
  deletion_window_in_days = 7
  enable_key_rotation     = true
}

resource "aws_kms_alias" "vault" {
  count = var.deploy_vault ? 1 : 0

  name          = "alias/${var.cluster_name}-vault-unseal"
  target_key_id = aws_kms_key.vault[0].key_id
}
