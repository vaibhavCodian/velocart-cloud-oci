# ==============================================================================
# VeloCart Cloud POC (OCI Edition) - Developer & Operations Makefile
# OCI Account: vaibhavCodian | User: vaibhavshukla.try@gmail.com
# ==============================================================================
SHELL := /usr/bin/env bash
.DEFAULT_GOAL := help

.PHONY: help bootstrap infra-apply build-images gitops-sync kong-sync smoke-test evidence teardown local-up local-down test

help: ## Display available VeloCart OCI automation commands
	@echo "VeloCart Cloud POC (OCI Edition - Tenancy: vaibhavCodian)"
	@echo "-------------------------------------------------------------------------"
	@grep -E '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) | sort | \
		awk 'BEGIN {FS = ":.*?## "}; {printf "\033[36m%-18s\033[0m %s\n", $$1, $$2}'

bootstrap: ## Step 01: Auto-discover OCI OCIDs, Compartment, SSH Keys & OCIR Repos
	./setup/01_oci_bootstrap.sh

infra-apply: ## Step 02: Provision OCI VCN, Subnets, OKE Basic Cluster & Kong DMZ VM
	./setup/02_terraform_apply.sh

build-images: ## Step 03: Build & push all 4 container images to OCIR (arch-matched)
	./setup/03_build_push_images.sh

gitops-sync: ## Step 04: Configure OKE kubeconfig, Argo CD, PG16, Kafka KRaft & Apps
	./setup/04_argocd_gitops.sh

kong-sync: ## Step 05: Push kong.yml to OCI DMZ VM, unlock iptables & reload Kong
	./setup/05_kong_gateway_sync.sh

smoke-test: ## Step 06: Run live checkout -> Kafka KRaft -> fulfillment smoke test
	./setup/06_smoke_test_and_sim.sh

evidence: ## Step 07: Capture OKE, HPA, Kong & Kafka proof for Vultr PDF report
	./setup/07_capture_evidence.sh

teardown: ## Step 99: Cleanly delete K8s OCI LoadBalancers and terraform destroy
	./setup/99_teardown.sh

local-up: ## Run full 3-tier + Kafka KRaft + Kong stack locally via Docker Compose
	docker compose -f docker-compose.local.yml up --build -d
	@echo "Local VeloCart Edge Gateway ready at: http://localhost:8000"

local-down: ## Stop local Docker Compose stack and remove volumes
	docker compose -f docker-compose.local.yml down -v

test: ## Execute Python unit tests for Order Service
	python3 -m unittest discover -s app/order-service -p "test_*.py"
