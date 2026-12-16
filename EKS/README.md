# EKS and RDS

This directory runs the Kubernetes lab on Amazon EKS. Amazon RDS for PostgreSQL replaces the in-cluster PostgreSQL. The application, the Vault Secrets Operator resources, and the Vault configuration in `../terraform` are the same ones the other labs use.

The cluster layout follows `terraform-aws-eks-vault`: a three-AZ VPC with a single NAT gateway, EKS with a managed Graviton node group, and Vault Enterprise in the cluster with Raft on EBS, AWS KMS auto-unseal through IRSA, and a TLS listener.

![Amazon EKS lab architecture](../assets/architecture-eks.svg)

```text
                 AWS, one region
  ┌─────────────────────────────────────────────────────────────────┐
  │ VPC 10.0.0.0/16                                                 │
  │                                                                 │
  │  public subnets     Classic Load Balancer :8085 / :8443         │
  │                       │  (source ranges: APP_ALLOWED_CIDRS)     │
  │  private subnets    EKS managed nodes                           │
  │                       ├─ vault-demo: demo-app ◀── Secrets ──┐   │
  │                       ├─ vault-secrets-operator-system ─────┘   │
  │                       └─ vault: vault-0..2 (Raft, EBS gp3) ─▶ KMS
  │                               │                                 │
  │  database subnets   RDS PostgreSQL 17 (private, TLS required)   │
  │                       ▲ master user: Vault                      │
  │                       └ dynamic roles: demo-app                 │
  └─────────────────────────────────────────────────────────────────┘
       ECR: <cluster>/demo-app (image built by eks-lab.sh)
```

## Layout

```text
EKS/terraform/        VPC, EKS, RDS, ECR, KMS, IRSA, Vault Enterprise (Helm), Vault Secrets Operator (Helm)
EKS/kubernetes/       Kustomize overlay of deploy/kubernetes for EKS and RDS
EKS/eks-lab.sh        Applies EKS/terraform, pushes the image, initializes Vault, seeds RDS, applies terraform/ and the overlay
EKS/eks-teardown.sh   Removes the Kubernetes resources and destroys EKS/terraform
```

## Requirements

- Terraform 1.10 or newer, the AWS CLI, kubectl, Python 3, curl, OpenSSL, and Podman or Docker
- AWS credentials that can create a VPC, EKS, RDS, ECR, KMS keys, and IAM roles
- A Vault Enterprise license. `../terraform` creates the Vault namespace `demo`, which is an Enterprise feature
- The `vault` CLI only to destroy `../terraform` against an external Vault

This lab creates billable resources: an EKS control plane, three `t4g.medium` nodes, a NAT gateway, a `db.t4g.micro` RDS instance, a Classic Load Balancer, and EBS volumes. Run the teardown when you are done.

## Deploy

```bash
cp EKS/terraform/terraform.tfvars.example EKS/terraform/terraform.tfvars
# set vault_license, and aws_region or cluster_name if you need to
./EKS/eks-lab.sh
```

The script asks before it applies `EKS/terraform`. `AUTO_APPROVE=true` skips that prompt. The first apply takes about 20 minutes, mostly EKS and RDS.

After the infrastructure is up, the script:

1. Adds the cluster to your kubeconfig with `aws eks update-kubeconfig` and makes it the current context.
2. Builds `app/` for the node platform (`linux/arm64` by default), tags it with a UTC timestamp, and pushes it to the ECR repository.
3. Initializes Vault on `vault-0` with one recovery key, and writes the root token and the recovery key to `EKS/.state/vault-init.json`. KMS unseals every replica. The other replicas join through `retry_join`.
4. Opens `kubectl port-forward` from `127.0.0.1:18200` to the active Vault pod, and trusts the listener CA from the Terraform output. Set `VAULT_LOCAL_PORT` to use another port.
5. Creates the `vault-demo` namespace, the `vault-auth` reviewer account, and a long-lived reviewer token Secret.
6. Runs a one-off Job that creates the `registros` table in RDS from `deploy/postgres/init.sql`, then deletes the Job and the Secret that held the master password.
7. Applies `../terraform` with RDS as the database, `sslmode=require`, and Kubernetes auth pointed at `https://kubernetes.default.svc`. Its state is `EKS/.state/vault-config.tfstate`, so it does not collide with the Podman, Nomad, or Kubernetes labs.
8. Writes `EKS/kubernetes/generated/` (image, RDS address, Vault address and CA, load balancer source ranges) and applies the overlay.

It prints the load balancer URL when it finishes. A new load balancer hostname can take a few minutes to resolve.

- UI: `http://<load balancer>:8085`
- HTTPS with the Vault-issued service certificate: `https://<load balancer>:8443`

The load balancer accepts only `APP_ALLOWED_CIDRS`, a comma-separated list. By default this is the public IP of the machine running the script, as reported by `https://checkip.amazonaws.com`, as a `/32`.

## What changes on EKS

| | Kubernetes lab | EKS lab |
| --- | --- | --- |
| PostgreSQL | Deployment in `vault-demo` | RDS, private database subnets, TLS required |
| Vault admin user for PostgreSQL | `vault` / `vault-lab-password` | RDS master user `vault`, random 32-character password in `EKS/terraform` state |
| Application image | built locally and loaded into kind or minikube | pushed to ECR, `imagePullPolicy: Always` |
| `POSTGRES_HOST` | `postgres` | the RDS endpoint, with `POSTGRES_SSLMODE=require` |
| Application Service | NodePort, published on 127.0.0.1 | LoadBalancer, restricted to `APP_ALLOWED_CIDRS` |
| Reviewer token | 24-hour token from `kubectl create token` | `kubernetes.io/service-account-token` Secret, no expiry |
| VaultConnection | `skipTLSVerify: true` | in-cluster Vault address, trusts the listener CA through `caCertSecretRef` |

`../terraform` gained one variable, `postgres_sslmode`. Its default is `disable`, so the other labs behave as before.

Rotation works as described in the top-level README. With the port-forward from the script's closing message:

```bash
export VAULT_ADDR=https://127.0.0.1:18200 VAULT_CACERT=EKS/.state/vault-ca.pem
export VAULT_TOKEN=$(python3 -c 'import json; print(json.load(open("EKS/.state/vault-init.json"))["root_token"])')
vault lease revoke -namespace=demo -prefix database/creds/demo-app
```

## Variables

The common ones. See `terraform/variables.tf` for the rest.

| Variable | Default | |
| --- | --- | --- |
| `aws_region` | `us-west-2` | |
| `cluster_name` | `vault-pki-demo` | Prefix for every AWS resource |
| `cluster_version` | `1.37` | |
| `node_architecture` | `arm64` | `x86_64` switches to `t3.medium` and a `linux/amd64` image |
| `node_desired_size` | `3` | Keep at least `vault_replicas`; the Vault chart places one replica per node |
| `deploy_vault` | `true` | Run Vault Enterprise in the cluster |
| `vault_license` | | Required when `deploy_vault` is true |
| `vault_image_tag` | `2.2.2-ent` | |
| `vault_replicas` | `3` | 1, 3, or 5 |
| `vault_chart_version` | `0.35.0` | |
| `vso_chart_version` | `2.0.0` | |
| `postgres_engine_version` | `17` | |
| `postgres_instance_class` | `db.t4g.micro` | |

## Using a Vault you already have

Set `deploy_vault = false`, then export `VAULT_ADDR` and `VAULT_TOKEN` before running the script. `VAULT_CACERT` is copied into the operator's CA Secret. `VAULT_SKIP_VERIFY=true` sets `skipTLSVerify` on the VaultConnection. Set `KUBERNETES_VAULT_ADDRESS` when the operator pods need a different address than `VAULT_ADDR`.

That Vault needs a network path to two things. One is the RDS instance, which is private to the VPC: use HVN peering or a Transit Gateway for HCP Vault Dedicated, or VPC peering. The other is the public EKS API endpoint, for TokenReview. The RDS security group allows only the VPC's private subnets. Add a rule for the Vault network.

## Teardown

```bash
./EKS/eks-teardown.sh
```

The teardown deletes the `vault-demo` namespace first, which removes the load balancer while the VPC still exists. With the in-cluster Vault, it then deletes the Vault StatefulSet and its volumes while the EBS CSI driver is still running. Then it destroys `EKS/terraform`. The Vault configuration is not destroyed separately, because it goes away with the cluster. With an external Vault, it runs `terraform destroy` on `../terraform` first, which needs `VAULT_ADDR` and `VAULT_TOKEN`.

The ECR repository is deleted with its images. RDS is deleted without a final snapshot. The KMS key enters its 7-day deletion window. `EKS/.state/` (root token, Vault CA, Vault configuration state) is removed after a clean destroy.

## Security notes

This is a laboratory, with the same boundary as the rest of the repository.

- `EKS/.state/vault-init.json` holds the Vault root token and recovery key. It is gitignored and written with mode 600.
- `EKS/terraform` state holds the RDS master password, the Vault listener CA key, and the license. `EKS/.state/vault-config.tfstate` holds the PKI CA keys, the ICP-Brasil lab private key, the RDS password, and the reviewer token. Both are gitignored.
- The EKS API endpoint is public, as in the reference cluster. Vault is reachable only through `kubectl port-forward`. RDS is not publicly accessible.
