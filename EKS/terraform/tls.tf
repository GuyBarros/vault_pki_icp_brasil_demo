# Listener certificate for the in-cluster Vault. This CA only signs Vault's own
# listener; it is unrelated to the PKI engine and the ICP-Brasil chain.

resource "tls_private_key" "vault_ca" {
  count = var.deploy_vault ? 1 : 0

  algorithm = "RSA"
  rsa_bits  = 2048
}

resource "tls_self_signed_cert" "vault_ca" {
  count = var.deploy_vault ? 1 : 0

  private_key_pem = tls_private_key.vault_ca[0].private_key_pem

  subject {
    common_name  = "${var.cluster_name} Vault listener CA"
    organization = "Vault Demo"
  }

  validity_period_hours = 87600
  is_ca_certificate     = true

  allowed_uses = [
    "cert_signing",
    "crl_signing",
    "digital_signature",
    "key_encipherment",
  ]
}

resource "tls_private_key" "vault" {
  count = var.deploy_vault ? 1 : 0

  algorithm = "RSA"
  rsa_bits  = 2048
}

resource "tls_cert_request" "vault" {
  count = var.deploy_vault ? 1 : 0

  private_key_pem = tls_private_key.vault[0].private_key_pem

  subject {
    common_name  = "vault.${local.vault_ns}.svc"
    organization = "Vault Demo"
  }

  dns_names = concat(
    [
      "localhost",
      "vault",
      "vault.${local.vault_ns}",
      "vault.${local.vault_ns}.svc",
      "vault.${local.vault_ns}.svc.cluster.local",
      "vault-active",
      "vault-active.${local.vault_ns}",
      "vault-active.${local.vault_ns}.svc",
      "vault-active.${local.vault_ns}.svc.cluster.local",
    ],
    flatten([
      for i in local.vault_replicas : [
        "vault-${i}.vault-internal",
        "vault-${i}.vault-internal.${local.vault_ns}",
        "vault-${i}.vault-internal.${local.vault_ns}.svc",
        "vault-${i}.vault-internal.${local.vault_ns}.svc.cluster.local",
      ]
    ]),
  )

  # The lab script reaches Vault through kubectl port-forward on 127.0.0.1.
  ip_addresses = ["127.0.0.1"]
}

resource "tls_locally_signed_cert" "vault" {
  count = var.deploy_vault ? 1 : 0

  cert_request_pem   = tls_cert_request.vault[0].cert_request_pem
  ca_private_key_pem = tls_private_key.vault_ca[0].private_key_pem
  ca_cert_pem        = tls_self_signed_cert.vault_ca[0].cert_pem

  validity_period_hours = 8760

  allowed_uses = [
    "client_auth",
    "digital_signature",
    "key_encipherment",
    "server_auth",
  ]
}
