#!/usr/bin/env bash
# Remove the EKS laboratory started by EKS/eks-lab.sh, including the AWS
# infrastructure (EKS, RDS, ECR, VPC, KMS key scheduled for deletion).
#
# With the in-cluster Vault, the Vault configuration goes away with the cluster,
# so terraform/ is not destroyed separately. With deploy_vault = false, export
# VAULT_ADDR and VAULT_TOKEN so the demo namespace is removed from that Vault.
#
# AUTO_APPROVE=true destroys EKS/terraform without asking.

set -euo pipefail

eks_dir="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$eks_dir/.." && pwd)"
infra="$eks_dir/terraform"
state_dir="$eks_dir/.state"
vault_state="$state_dir/vault-config.tfstate"
generated="$eks_dir/kubernetes/generated"
namespace="vault-demo"

for tool in terraform aws kubectl python3; do
  if ! command -v "$tool" >/dev/null 2>&1; then
    echo "$tool is required." >&2
    exit 1
  fi
done

approve=()
case "${AUTO_APPROVE:-false}" in
  true|TRUE|1) approve=(-auto-approve) ;;
esac

terraform -chdir="$infra" init -input=false >/dev/null
outputs_json="$(terraform -chdir="$infra" output -json 2>/dev/null || echo '{}')"
tf_out() {
  printf '%s' "$outputs_json" | python3 -c '
import json, sys
value = json.load(sys.stdin).get(sys.argv[1], {}).get("value")
if value is None:
    value = ""
elif isinstance(value, bool):
    value = str(value).lower()
sys.stdout.write(str(value))
' "$1"
}

region="$(tf_out aws_region)"
cluster="$(tf_out cluster_name)"
vault_in_cluster="$(tf_out vault_in_cluster)"
vault_ns="$(tf_out vault_kubernetes_namespace)"
destroy_ok=1

if [[ "$vault_in_cluster" != "true" && -s "$vault_state" ]]; then
  if [[ -z "${VAULT_ADDR:-}" || -z "${VAULT_TOKEN:-}" ]]; then
    echo "Vault runs outside the cluster. Export VAULT_ADDR and VAULT_TOKEN so terraform/ can remove the demo namespace from it." >&2
    exit 1
  fi
  echo "==> Force-revoking dynamic database leases in Vault namespace demo."
  if command -v vault >/dev/null 2>&1; then
    VAULT_NAMESPACE=demo vault lease revoke -force -prefix database/creds || true
  fi
  echo "==> Destroying the demo namespace in ${VAULT_ADDR}."
  terraform -chdir="$root/terraform" init -input=false >/dev/null
  if ! terraform -chdir="$root/terraform" destroy -input=false -auto-approve -state="$vault_state"; then
    destroy_ok=0
    echo "terraform/ destroy failed. The AWS lab will still be removed, and ${vault_state} will be kept." >&2
  fi
fi

context=""
if [[ -n "$cluster" ]] && aws eks describe-cluster --region "$region" --name "$cluster" >/dev/null 2>&1; then
  aws eks update-kubeconfig --region "$region" --name "$cluster" >/dev/null
  context="$(kubectl config current-context)"
fi

if [[ -n "$context" ]]; then
  kctl() {
    kubectl --context "$context" "$@"
  }

  # Deleting the namespace deletes the application's load balancer. It must be
  # gone before Terraform removes the VPC, or the subnets cannot be deleted.
  echo "==> Deleting ${namespace} and its load balancer."
  kctl delete namespace "$namespace" --ignore-not-found --wait=true --timeout=10m
  kctl delete clusterrolebinding vault-demo-token-reviewer --ignore-not-found

  if [[ "$vault_in_cluster" == "true" ]]; then
    # StatefulSet volumes outlive helm uninstall. Remove them while the EBS
    # CSI driver is still running, so the EBS volumes are deleted too.
    echo "==> Deleting the Vault StatefulSet and its EBS volumes."
    kctl -n "$vault_ns" delete statefulset vault --ignore-not-found --wait=true --timeout=5m
    kctl -n "$vault_ns" delete pvc --all --wait=true --timeout=5m
    for _ in $(seq 1 60); do
      remaining="$(kctl get pv -o jsonpath='{range .items[?(@.spec.storageClassName=="vault-gp3")]}{.metadata.name}{"\n"}{end}' 2>/dev/null || true)"
      if [[ -z "$remaining" ]]; then
        break
      fi
      sleep 5
    done
  fi
fi

echo "==> Destroying EKS/terraform."
if ! terraform -chdir="$infra" destroy -input=false ${approve[@]+"${approve[@]}"}; then
  echo "EKS/terraform destroy failed. Local lab state in ${state_dir} was kept." >&2
  exit 1
fi

if [[ "$destroy_ok" -eq 1 ]]; then
  rm -f "$vault_state" "$vault_state.backup" "$state_dir/vault-init.json" "$state_dir/vault-ca.pem" "$state_dir/port-forward.log"
  rmdir "$state_dir" 2>/dev/null || true
fi
rm -rf "$generated"

cat <<EOF

EKS lab is down.
  The KMS key is scheduled for deletion; AWS keeps it for 7 days.
  Run ./EKS/eks-lab.sh to deploy it again.

EOF

if [[ "$destroy_ok" -ne 1 ]]; then
  exit 1
fi
