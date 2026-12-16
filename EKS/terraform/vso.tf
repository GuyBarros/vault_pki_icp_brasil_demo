# The application's VaultConnection, VaultAuth, and secret resources come from
# ../../deploy/kubernetes; this only installs the operator and its CRDs.
resource "helm_release" "vault_secrets_operator" {
  name             = "vault-secrets-operator"
  repository       = "https://helm.releases.hashicorp.com"
  chart            = "vault-secrets-operator"
  version          = var.vso_chart_version
  namespace        = "vault-secrets-operator-system"
  create_namespace = true

  depends_on = [module.eks]
}
