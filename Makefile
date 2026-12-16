# Entry points for the laboratory. Each runtime target runs the matching script
# and passes the environment through. "make help" lists the targets.
#
# make up (Podman) needs one of:
#   VAULT_ADDR and VAULT_TOKEN   use a Vault you already have
#   VAULT_LICENSE                start the bundled dev-mode Vault Enterprise

SHELL := /bin/bash
.DEFAULT_GOAL := up

# The labs share terraform/terraform.tfstate, so never run targets in parallel.
.NOTPARALLEL:

COMPOSE_PROJECT_NAME ?= vault-pki-demo
export COMPOSE_PROJECT_NAME

# Same choice as scripts/podman-lab.sh. Expanded only by the targets that use it.
COMPOSE = $(shell if podman compose version >/dev/null 2>&1; then echo podman compose; else echo docker compose; fi) \
	--project-name "$(COMPOSE_PROJECT_NAME)" --profile local-vault -f deploy/podman/compose.yaml

VENV := .venv

##@ Podman (default)

.PHONY: up
up: podman-up ## Deploy the Podman lab (same as podman-up)

.PHONY: down
down: podman-down ## Remove the Podman lab (same as podman-down)

.PHONY: podman-up
podman-up: check-podman-env ## Deploy with Podman or Docker Compose
	@./scripts/podman-lab.sh

.PHONY: podman-down
podman-down: ## Remove the Podman lab and its Vault configuration
	@./scripts/podman-teardown.sh

.PHONY: status
status: ## Show the Podman lab containers
	@$(COMPOSE) ps

.PHONY: logs
logs: ## Follow the Podman lab logs
	@$(COMPOSE) logs -f

##@ Other runtimes

.PHONY: k8s-up
k8s-up: check-vault ## Deploy to the current kubectl context
	@./scripts/kubernetes-lab.sh

.PHONY: k8s-down
k8s-down: ## Remove the Kubernetes lab
	@./scripts/kubernetes-teardown.sh

.PHONY: nomad-up
nomad-up: check-vault ## Deploy to Nomad
	@./scripts/nomad-lab.sh

.PHONY: nomad-down
nomad-down: ## Remove the Nomad lab
	@./scripts/nomad-teardown.sh

.PHONY: eks-up
eks-up: ## Deploy to Amazon EKS and RDS (creates billable AWS resources)
	@./EKS/eks-lab.sh

.PHONY: eks-down
eks-down: ## Destroy the EKS lab and its AWS resources
	@./EKS/eks-teardown.sh

##@ Development

.PHONY: test
test: $(VENV)/.requirements ## Run the application tests
	@PYTHONPATH=app $(VENV)/bin/python -m unittest discover -s app/tests

$(VENV)/.requirements: app/requirements.txt
	@test -x $(VENV)/bin/python || python3 -m venv $(VENV)
	@$(VENV)/bin/python -m pip install -q -r $<
	@touch $@

.PHONY: validate
validate: ## Check Terraform formatting and validate terraform/
	@terraform -chdir=terraform fmt -check -recursive
	@terraform -chdir=terraform init -backend=false -input=false
	@terraform -chdir=terraform validate

.PHONY: diagrams
diagrams: ## Regenerate the architecture diagrams
	@python3 assets/generate.py

.PHONY: slides
slides: ## Rebuild the presentation in both languages
	@cd presentation && npm install && npm run build

##@ Help

.PHONY: help
help: ## List the targets
	@awk 'BEGIN { FS = ":.*## " } \
		/^##@ / { printf "\n%s\n", substr($$0, 5) } \
		/^[a-z0-9-]+:.*## / { printf "  make %-12s %s\n", $$1, $$2 }' $(firstword $(MAKEFILE_LIST))

# Environment checks. They never print the values.

.PHONY: check-podman-env
check-podman-env:
	@if [[ -n "$${VAULT_ADDR:-}" && -n "$${VAULT_TOKEN:-}" ]]; then \
		echo "Found VAULT_ADDR and VAULT_TOKEN. Using that Vault."; \
	elif [[ -n "$${VAULT_ADDR:-}" ]]; then \
		echo "VAULT_ADDR is set but VAULT_TOKEN is not. Set both, or unset VAULT_ADDR and set VAULT_LICENSE." >&2; exit 1; \
	elif [[ -n "$${VAULT_TOKEN:-}" ]]; then \
		echo "VAULT_TOKEN is set but VAULT_ADDR is not. Set both, or unset VAULT_TOKEN and set VAULT_LICENSE." >&2; exit 1; \
	elif [[ -n "$${VAULT_LICENSE:-}" ]]; then \
		echo "Found VAULT_LICENSE. Starting the bundled dev-mode Vault."; \
	else \
		echo "No Vault configured. Do one of these, then run make up again:" >&2; \
		echo "  export VAULT_ADDR=https://vault.example:8200 VAULT_TOKEN=...   # use your own Vault" >&2; \
		echo "  export VAULT_LICENSE=\"\$$(cat /path/to/vault.hclic)\"             # start a local one" >&2; \
		exit 1; \
	fi

.PHONY: check-vault
check-vault:
	@if [[ -z "$${VAULT_ADDR:-}" || -z "$${VAULT_TOKEN:-}" ]]; then \
		echo "Set VAULT_ADDR and VAULT_TOKEN. This lab configures a Vault you already have." >&2; exit 1; \
	fi
