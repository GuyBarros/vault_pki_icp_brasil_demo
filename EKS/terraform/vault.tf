# Vault Enterprise on EKS, modelled on terraform-aws-eks-vault: Raft storage on
# EBS, AWS KMS auto-unseal through IRSA, and a TLS listener. The demo needs
# Enterprise because the Vault configuration in ../../terraform creates a
# Vault namespace. Vault is initialized by ../eks-lab.sh, not by Terraform.

resource "kubernetes_namespace_v1" "vault" {
  count = var.deploy_vault ? 1 : 0

  metadata {
    name = local.vault_ns
  }

  depends_on = [module.eks]
}

resource "kubernetes_secret_v1" "vault_tls" {
  count = var.deploy_vault ? 1 : 0

  metadata {
    name      = "vault-tls"
    namespace = kubernetes_namespace_v1.vault[0].metadata[0].name
  }

  data = {
    "vault.crt" = tls_locally_signed_cert.vault[0].cert_pem
    "vault.key" = tls_private_key.vault[0].private_key_pem
    "vault.ca"  = tls_self_signed_cert.vault_ca[0].cert_pem
  }
}

resource "kubernetes_secret_v1" "vault_license" {
  count = var.deploy_vault ? 1 : 0

  metadata {
    name      = "vault-enterprise-license"
    namespace = kubernetes_namespace_v1.vault[0].metadata[0].name
  }

  data = {
    license = var.vault_license
  }

  lifecycle {
    precondition {
      condition     = var.vault_license != null && var.vault_license != ""
      error_message = "vault_license is required when deploy_vault is true. The demo creates a Vault namespace, which needs Vault Enterprise."
    }
  }
}

# Delete, not Retain: teardown should not leave EBS volumes behind.
resource "kubernetes_storage_class_v1" "vault" {
  count = var.deploy_vault ? 1 : 0

  metadata {
    name = "vault-gp3"
  }

  storage_provisioner    = "ebs.csi.aws.com"
  reclaim_policy         = "Delete"
  allow_volume_expansion = true
  volume_binding_mode    = "WaitForFirstConsumer"

  parameters = {
    type      = "gp3"
    encrypted = "true"
    fsType    = "ext4"
  }

  depends_on = [module.eks]
}

locals {
  vault_tls_dir = "/vault/userconfig/vault-tls"

  vault_retry_join = join("\n", [
    for i in local.vault_replicas : <<-EOT
      retry_join {
        leader_api_addr         = "https://vault-${i}.vault-internal:8200"
        leader_ca_cert_file     = "${local.vault_tls_dir}/vault.ca"
        leader_client_cert_file = "${local.vault_tls_dir}/vault.crt"
        leader_client_key_file  = "${local.vault_tls_dir}/vault.key"
      }
    EOT
  ])

  vault_server_config = var.deploy_vault ? join("\n", [
    <<-EOT
    ui = true

    listener "tcp" {
      tls_disable     = 0
      address         = "[::]:8200"
      cluster_address = "[::]:8201"
      tls_cert_file   = "${local.vault_tls_dir}/vault.crt"
      tls_key_file    = "${local.vault_tls_dir}/vault.key"
    }

    storage "raft" {
      path = "/vault/data"
    EOT
    ,
    local.vault_retry_join,
    <<-EOT
    }

    seal "awskms" {
      region     = "${var.aws_region}"
      kms_key_id = "${aws_kms_key.vault[0].key_id}"
    }

    service_registration "kubernetes" {}
    EOT
  ]) : ""
}

resource "helm_release" "vault" {
  count = var.deploy_vault ? 1 : 0

  name       = "vault"
  repository = "https://helm.releases.hashicorp.com"
  chart      = "vault"
  version    = var.vault_chart_version
  namespace  = kubernetes_namespace_v1.vault[0].metadata[0].name

  # Vault pods report Ready only after the lab script initializes Vault.
  wait = false

  values = [
    yamlencode({
      global = {
        enabled    = true
        tlsDisable = false
      }

      # The demo uses the Vault Secrets Operator, not the agent injector.
      injector = {
        enabled = false
      }

      server = {
        image = {
          repository = "hashicorp/vault-enterprise"
          tag        = var.vault_image_tag
        }

        enterpriseLicense = {
          secretName = kubernetes_secret_v1.vault_license[0].metadata[0].name
          secretKey  = "license"
        }

        serviceAccount = {
          create = true
          name   = "vault"
          annotations = {
            "eks.amazonaws.com/role-arn" = module.vault_irsa[0].iam_role_arn
          }
        }

        extraEnvironmentVars = {
          AWS_REGION   = var.aws_region
          VAULT_CACERT = "${local.vault_tls_dir}/vault.ca"
        }

        volumes = [
          {
            name = "userconfig-vault-tls"
            secret = {
              secretName  = kubernetes_secret_v1.vault_tls[0].metadata[0].name
              defaultMode = 420
            }
          },
        ]

        volumeMounts = [
          {
            name      = "userconfig-vault-tls"
            mountPath = local.vault_tls_dir
            readOnly  = true
          },
        ]

        ha = {
          enabled  = true
          replicas = var.vault_replicas
          raft = {
            enabled   = true
            setNodeId = true
            config    = local.vault_server_config
          }
        }

        dataStorage = {
          enabled      = true
          size         = "10Gi"
          storageClass = kubernetes_storage_class_v1.vault[0].metadata[0].name
          accessMode   = "ReadWriteOnce"
        }

        resources = {
          requests = {
            cpu    = "250m"
            memory = "256Mi"
          }
          limits = {
            memory = "512Mi"
          }
        }
      }

      # Reached with kubectl port-forward; not published outside the cluster.
      ui = {
        enabled     = true
        serviceType = "ClusterIP"
      }
    })
  ]

  depends_on = [
    module.eks,
    module.ebs_csi_irsa,
  ]
}
