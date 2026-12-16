#!/usr/bin/env bash
# Deploy the laboratory on Amazon EKS with an RDS for PostgreSQL database.
#
#   1. EKS/terraform: VPC, EKS, RDS, ECR, the Vault Secrets Operator and, by
#      default, Vault Enterprise in the cluster.
#   2. Build the application image for the node platform and push it to ECR.
#   3. Initialize the in-cluster Vault (once) and reach it through a port-forward.
#   4. Create the demo table in RDS.
#   5. Apply terraform/ (the same Vault configuration as the other labs) with
#      RDS as the database and Kubernetes auth enabled.
#   6. Apply EKS/kubernetes, an overlay of deploy/kubernetes.
#
# Environment:
#   AUTO_APPROVE=true        apply EKS/terraform without asking
#   APP_ALLOWED_CIDRS        comma-separated CIDRs allowed to reach the app's load
#                            balancer; default is this machine's public IP /32
#   VAULT_LOCAL_PORT         local port for the Vault port-forward (default 18200)
#   VAULT_ADDR, VAULT_TOKEN  required only with deploy_vault = false
#   VAULT_CACERT, VAULT_SKIP_VERIFY, KUBERNETES_VAULT_ADDRESS
#                            external Vault only: TLS trust, and the address the
#                            operator pods use when it differs from VAULT_ADDR

set -euo pipefail

eks_dir="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$eks_dir/.." && pwd)"
infra="$eks_dir/terraform"
state_dir="$eks_dir/.state"
vault_state="$state_dir/vault-config.tfstate"
vault_vars="$state_dir/vault-config.tfvars.json"
init_file="$state_dir/vault-init.json"
ca_file="$state_dir/vault-ca.pem"
generated="$eks_dir/kubernetes/generated"
namespace="vault-demo"

for tool in terraform aws kubectl python3 curl openssl; do
  if ! command -v "$tool" >/dev/null 2>&1; then
    echo "$tool is required." >&2
    exit 1
  fi
done

builder=""
if command -v podman >/dev/null 2>&1; then
  builder="podman"
elif command -v docker >/dev/null 2>&1; then
  builder="docker"
else
  echo "podman or docker is required to build the application image." >&2
  exit 1
fi

if [[ "${TF_VAR_vault_namespace:-demo}" != "demo" ]]; then
  echo "The Kubernetes manifests use Vault namespace demo. Unset TF_VAR_vault_namespace or set it to demo." >&2
  exit 1
fi

umask 077
mkdir -p "$state_dir" "$generated"

port_forward_pid=""
cleanup() {
  if [[ -n "$port_forward_pid" ]]; then
    kill "$port_forward_pid" >/dev/null 2>&1 || true
  fi
  rm -f "$vault_vars"
}
trap cleanup EXIT

approve=()
case "${AUTO_APPROVE:-false}" in
  true|TRUE|1) approve=(-auto-approve) ;;
esac

echo "==> Applying EKS/terraform (VPC, EKS, RDS, ECR, operator, Vault). The first run takes about 20 minutes."
terraform -chdir="$infra" init -input=false
terraform -chdir="$infra" apply -input=false ${approve[@]+"${approve[@]}"}

outputs_json="$(terraform -chdir="$infra" output -json)"
tf_out() {
  printf '%s' "$outputs_json" | python3 -c '
import json, sys
value = json.load(sys.stdin)[sys.argv[1]]["value"]
if value is None:
    value = ""
elif isinstance(value, bool):
    value = str(value).lower()
sys.stdout.write(str(value))
' "$1"
}

region="$(tf_out aws_region)"
cluster="$(tf_out cluster_name)"
repository="$(tf_out ecr_repository_url)"
platform="$(tf_out image_platform)"
postgres_host="$(tf_out postgres_address)"
postgres_port="$(tf_out postgres_port)"
postgres_db="$(tf_out postgres_database)"
postgres_user="$(tf_out postgres_admin_username)"
postgres_password="$(tf_out postgres_admin_password)"
vault_in_cluster="$(tf_out vault_in_cluster)"

echo "==> Adding ${cluster} to kubeconfig."
aws eks update-kubeconfig --region "$region" --name "$cluster" >/dev/null
context="$(kubectl config current-context)"
kctl() {
  kubectl --context "$context" "$@"
}

echo "==> Building the application for ${platform} and pushing it to ECR."
tag="$(date -u +%Y%m%d%H%M%S)"
image="${repository}:${tag}"
registry="${repository%%/*}"
aws ecr get-login-password --region "$region" | "$builder" login --username AWS --password-stdin "$registry"
"$builder" build --platform "$platform" -t "$image" "$root/app"
"$builder" push "$image"

wait_for_port() {
  python3 - "$1" "$2" <<'PY'
import socket, sys, time
host, port = sys.argv[1], int(sys.argv[2])
for _ in range(30):
    try:
        with socket.create_connection((host, port), 2):
            raise SystemExit(0)
    except OSError:
        time.sleep(1)
raise SystemExit(1)
PY
}

if [[ "$vault_in_cluster" == "true" ]]; then
  vault_ns="$(tf_out vault_kubernetes_namespace)"
  tf_out vault_ca_cert >"$ca_file"

  echo "==> Waiting for vault-0 in namespace ${vault_ns}."
  for _ in $(seq 1 60); do
    if kctl -n "$vault_ns" get pod vault-0 >/dev/null 2>&1; then
      break
    fi
    sleep 5
  done
  kctl -n "$vault_ns" wait --for=jsonpath='{.status.phase}'=Running pod/vault-0 --timeout=600s

  # vault status exits 2 when Vault is sealed or not initialized.
  status_json="$(kctl -n "$vault_ns" exec vault-0 -- vault status -format=json 2>/dev/null || true)"
  initialized="$(printf '%s' "$status_json" | python3 -c '
import json, sys
try:
    print(str(json.load(sys.stdin).get("initialized", False)).lower())
except ValueError:
    print("unknown")
')"
  case "$initialized" in
    false)
      echo "==> Initializing Vault. Recovery key and root token: ${init_file}"
      kctl -n "$vault_ns" exec vault-0 -- vault operator init \
        -recovery-shares=1 -recovery-threshold=1 -format=json >"$init_file"
      ;;
    true)
      echo "Vault is already initialized."
      ;;
    *)
      echo "Could not read vault status from vault-0:" >&2
      kctl -n "$vault_ns" logs vault-0 --tail=30 >&2 || true
      exit 1
      ;;
  esac

  if [[ -z "${VAULT_TOKEN:-}" ]]; then
    if [[ ! -s "$init_file" ]]; then
      echo "Vault is initialized, but ${init_file} is missing. Export VAULT_TOKEN with a root or admin token." >&2
      exit 1
    fi
    VAULT_TOKEN="$(python3 -c 'import json, sys; print(json.load(open(sys.argv[1]))["root_token"])' "$init_file")"
  fi

  echo "==> Waiting for Vault to unseal with KMS and elect a leader."
  kctl -n "$vault_ns" wait --for=condition=Ready pod/vault-0 --timeout=300s
  active=""
  for _ in $(seq 1 60); do
    active="$(kctl -n "$vault_ns" get pods -l vault-active=true -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || true)"
    if [[ -n "$active" ]]; then
      break
    fi
    sleep 5
  done
  if [[ -z "$active" ]]; then
    echo "No active Vault pod in ${vault_ns}." >&2
    exit 1
  fi

  local_port="${VAULT_LOCAL_PORT:-18200}"
  kctl -n "$vault_ns" port-forward --address 127.0.0.1 "pod/${active}" "${local_port}:8200" \
    >"$state_dir/port-forward.log" 2>&1 &
  port_forward_pid=$!
  if ! wait_for_port 127.0.0.1 "$local_port"; then
    echo "The Vault port-forward did not open on 127.0.0.1:${local_port}." >&2
    cat "$state_dir/port-forward.log" >&2 || true
    exit 1
  fi

  unset VAULT_NAMESPACE
  export VAULT_ADDR="https://127.0.0.1:${local_port}"
  export VAULT_CACERT="$ca_file"
  export VAULT_SKIP_VERIFY=false
  export VAULT_TOKEN

  vault_address="$(tf_out vault_internal_address)"
  operator_vault_addr="$vault_address"
  operator_skip_verify=false
  cp "$ca_file" "$generated/vault-ca.crt"
  # Vault is a pod, so it calls the API server from inside the cluster.
  kubernetes_host="https://kubernetes.default.svc"
else
  if [[ -z "${VAULT_ADDR:-}" || -z "${VAULT_TOKEN:-}" ]]; then
    echo "deploy_vault is false. Export VAULT_ADDR and VAULT_TOKEN for the Vault this lab should configure." >&2
    exit 1
  fi
  vault_address="$VAULT_ADDR"
  operator_vault_addr="${KUBERNETES_VAULT_ADDRESS:-$VAULT_ADDR}"
  operator_skip_verify=false
  case "${VAULT_SKIP_VERIFY:-false}" in
    true|TRUE|1) operator_skip_verify=true ;;
  esac
  if [[ -n "${VAULT_CACERT:-}" ]]; then
    cp "$VAULT_CACERT" "$generated/vault-ca.crt"
  else
    : >"$generated/vault-ca.crt"
  fi
  # Vault is outside the cluster, so it calls the public EKS endpoint.
  kubernetes_host="$(tf_out cluster_endpoint)"
fi

echo "==> Creating ${namespace} and the token reviewer account."
kctl apply -f "$root/deploy/kubernetes/namespace.yaml"
kctl apply -f "$root/deploy/kubernetes/vault-reviewer.yaml"
kctl apply -f "$eks_dir/kubernetes/vault-auth-token.yaml"
reviewer_jwt=""
for _ in $(seq 1 30); do
  reviewer_jwt="$(kctl -n "$namespace" get secret vault-auth-token -o jsonpath='{.data.token}' 2>/dev/null || true)"
  if [[ -n "$reviewer_jwt" ]]; then
    break
  fi
  sleep 2
done
if [[ -z "$reviewer_jwt" ]]; then
  echo "The vault-auth-token Secret has no token." >&2
  exit 1
fi
reviewer_jwt="$(printf '%s' "$reviewer_jwt" | python3 -c 'import base64, sys; print(base64.b64decode(sys.stdin.read()).decode())')"

echo "==> Creating the demo table in RDS (${postgres_host})."
printf '%s' "$postgres_password" | kctl -n "$namespace" create secret generic rds-admin \
  --from-file=PGPASSWORD=/dev/stdin --dry-run=client -o yaml | kctl apply -f - >/dev/null
kctl -n "$namespace" create configmap rds-init \
  --from-file=init.sql="$root/deploy/postgres/init.sql" --dry-run=client -o yaml | kctl apply -f - >/dev/null
kctl -n "$namespace" delete job rds-init --ignore-not-found --wait=true >/dev/null
kctl apply -f - <<EOF
apiVersion: batch/v1
kind: Job
metadata:
  name: rds-init
  namespace: ${namespace}
spec:
  backoffLimit: 6
  template:
    spec:
      restartPolicy: OnFailure
      securityContext:
        runAsNonRoot: true
        runAsUser: 70
        seccompProfile:
          type: RuntimeDefault
      containers:
        - name: psql
          image: docker.io/library/postgres:17-alpine
          command: ["psql", "-v", "ON_ERROR_STOP=1", "-f", "/init/init.sql"]
          env:
            - name: PGHOST
              value: "${postgres_host}"
            - name: PGPORT
              value: "${postgres_port}"
            - name: PGDATABASE
              value: "${postgres_db}"
            - name: PGUSER
              value: "${postgres_user}"
            - name: PGSSLMODE
              value: require
            - name: PGCONNECT_TIMEOUT
              value: "10"
          envFrom:
            - secretRef:
                name: rds-admin
          securityContext:
            allowPrivilegeEscalation: false
            capabilities:
              drop: ["ALL"]
          volumeMounts:
            - name: init
              mountPath: /init
              readOnly: true
      volumes:
        - name: init
          configMap:
            name: rds-init
EOF
if ! kctl -n "$namespace" wait --for=condition=complete job/rds-init --timeout=300s; then
  echo "The RDS seed job did not finish:" >&2
  kctl -n "$namespace" logs job/rds-init --tail=30 >&2 || true
  exit 1
fi
kctl -n "$namespace" delete job rds-init --wait=false >/dev/null
kctl -n "$namespace" delete secret rds-admin >/dev/null
kctl -n "$namespace" delete configmap rds-init >/dev/null

echo "==> Applying terraform/ to ${VAULT_ADDR} in Vault namespace demo."
# A -var-file outranks a terraform.tfvars left over from another lab. It holds
# the RDS password and the reviewer token, so it is removed when this exits.
EKS_VAULT_ADDRESS="$vault_address" \
EKS_KUBERNETES_HOST="$kubernetes_host" \
EKS_KUBERNETES_CA="$(tf_out cluster_ca_certificate)" \
EKS_REVIEWER_JWT="$reviewer_jwt" \
EKS_POSTGRES_HOST="$postgres_host" \
EKS_POSTGRES_PORT="$postgres_port" \
EKS_POSTGRES_DB="$postgres_db" \
EKS_POSTGRES_USER="$postgres_user" \
EKS_POSTGRES_PASSWORD="$postgres_password" \
python3 - "$vault_vars" <<'PY'
import json, os, sys
env = os.environ
values = {
    "vault_namespace": "demo",
    "vault_address": env["EKS_VAULT_ADDRESS"],
    "enable_kubernetes_auth": True,
    "kubernetes_host": env["EKS_KUBERNETES_HOST"],
    "kubernetes_ca_cert": env["EKS_KUBERNETES_CA"],
    "kubernetes_token_reviewer_jwt": env["EKS_REVIEWER_JWT"],
    "postgres_host": env["EKS_POSTGRES_HOST"],
    "postgres_port": int(env["EKS_POSTGRES_PORT"]),
    "postgres_database": env["EKS_POSTGRES_DB"],
    "postgres_admin_username": env["EKS_POSTGRES_USER"],
    "postgres_admin_password": env["EKS_POSTGRES_PASSWORD"],
    "postgres_sslmode": "require",
}
with open(sys.argv[1], "w") as handle:
    json.dump(values, handle)
PY
terraform -chdir="$root/terraform" init -input=false
terraform -chdir="$root/terraform" apply -input=false -auto-approve \
  -state="$vault_state" -var-file="$vault_vars"

allowed_cidrs="${APP_ALLOWED_CIDRS:-}"
if [[ -z "$allowed_cidrs" ]]; then
  public_ip="$(curl -fsS --max-time 10 https://checkip.amazonaws.com | tr -d '[:space:]' || true)"
  if [[ ! "$public_ip" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo "Could not find this machine's public IP. Set APP_ALLOWED_CIDRS, for example 203.0.113.10/32." >&2
    exit 1
  fi
  allowed_cidrs="${public_ip}/32"
fi

echo "==> Applying EKS/kubernetes. The load balancer accepts ${allowed_cidrs}."
python3 - "$generated/patches.yaml" "$image" "$postgres_host" "$operator_vault_addr" \
  "$operator_skip_verify" "$allowed_cidrs" "$generated/vault-ca.crt" <<'PY'
import json, os, sys
path, image, pg_host, vault_addr, skip, cidrs, ca_path = sys.argv[1:]
connection = {"address": vault_addr, "skipTLSVerify": skip == "true"}
if os.path.getsize(ca_path) > 0:
    connection["caCertSecretRef"] = "vault-ca"
docs = [
    {
        "apiVersion": "apps/v1",
        "kind": "Deployment",
        "metadata": {"name": "demo-app", "namespace": "vault-demo"},
        "spec": {"template": {"spec": {"containers": [{
            "name": "demo",
            "image": image,
            "env": [{"name": "POSTGRES_HOST", "value": pg_host}],
        }]}}},
    },
    {
        "apiVersion": "secrets.hashicorp.com/v1beta1",
        "kind": "VaultConnection",
        "metadata": {"name": "vault", "namespace": "vault-demo"},
        "spec": connection,
    },
    {
        "apiVersion": "v1",
        "kind": "Service",
        "metadata": {"name": "demo-app", "namespace": "vault-demo"},
        "spec": {"loadBalancerSourceRanges": [c.strip() for c in cidrs.split(",") if c.strip()]},
    },
]
with open(path, "w") as handle:
    handle.write("\n---\n".join(json.dumps(doc, indent=2) for doc in docs) + "\n")
PY
kctl apply -k "$eks_dir/kubernetes"
kctl -n "$namespace" rollout status deploy/demo-app --timeout=300s

echo "==> Waiting for the ICP-Brasil secret."
for _ in $(seq 1 30); do
  if kctl -n "$namespace" get secret icp-cert >/dev/null 2>&1; then
    break
  fi
  sleep 2
done
if ! kctl -n "$namespace" exec deploy/demo-app -- test -f /vault/secrets/icp.json >/dev/null 2>&1; then
  echo "Restarting the application so it mounts icp.json."
  kctl -n "$namespace" rollout restart deploy/demo-app
  kctl -n "$namespace" rollout status deploy/demo-app --timeout=300s
fi

echo "==> Waiting for the load balancer."
lb_host=""
for _ in $(seq 1 60); do
  lb_host="$(kctl -n "$namespace" get svc demo-app -o jsonpath='{.status.loadBalancer.ingress[0].hostname}' 2>/dev/null || true)"
  if [[ -n "$lb_host" ]]; then
    break
  fi
  sleep 5
done

cat <<EOF

EKS lab is up.
  UI:         http://${lb_host:-<pending>}:8085
  HTTPS:      https://${lb_host:-<pending>}:8443  (certificate from the Vault PKI engine)
              A new load balancer name can take a few minutes to resolve.
  Cluster:    ${cluster} (${region}), kubectl context ${context}
  PostgreSQL: ${postgres_host}:${postgres_port} (RDS), sslmode=require
  Vault:      ${vault_address}, namespace demo
EOF
if [[ "$vault_in_cluster" == "true" ]]; then
  cat <<EOF
  Vault root token and recovery key: ${init_file}

  To use the Vault CLI or UI from this machine:
    kubectl -n ${vault_ns} port-forward svc/vault ${local_port}:8200
    export VAULT_ADDR=https://127.0.0.1:${local_port} VAULT_CACERT=${ca_file}
    export VAULT_TOKEN=\$(python3 -c 'import json; print(json.load(open("${init_file}"))["root_token"])')
EOF
fi
echo
