#!/usr/bin/env bash
# ==============================================================================
# bootstrap.sh - Idempotent OCI Ubuntu VM Bootstrap for Kong OSS 3.7 DB-less
# Unlocks OCI's default Ubuntu iptables REJECT rules for TCP 80, 443, 8000
# ==============================================================================
set -euo pipefail

export DEBIAN_FRONTEND=noninteractive

# 1. Open OCI Ubuntu host-level iptables rules idempotently
for port in 80 443 8000; do
  if ! iptables -C INPUT -p tcp --dport "${port}" -j ACCEPT 2>/dev/null; then
    iptables -I INPUT 1 -p tcp --dport "${port}" -j ACCEPT
  fi
done

# 2. Install Docker Engine & Compose Plugin if not yet installed
if ! command -v docker >/dev/null 2>&1; then
  apt-get update -y
  apt-get install -y ca-certificates curl gnupg jq iptables-persistent
  install -m 0755 -d /etc/apt/keyrings
  curl -fsSL https://download.docker.com/linux/ubuntu/gpg | gpg --dearmor --yes -o /etc/apt/keyrings/docker.gpg
  chmod a+r /etc/apt/keyrings/docker.gpg

  # shellcheck disable=SC1091
  echo \
    "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/ubuntu \
    $(. /etc/os-release && echo "${VERSION_CODENAME}") stable" > /etc/apt/sources.list.d/docker.list

  apt-get update -y
  apt-get install -y docker-ce docker-ce-cli containerd.io docker-compose-plugin
  systemctl enable --now docker
fi

if command -v netfilter-persistent >/dev/null 2>&1; then
  netfilter-persistent save || true
fi

cd /opt/velocart-gateway
docker compose up -d
