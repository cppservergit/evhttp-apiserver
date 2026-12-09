#!/usr/bin/env bash
set -euo pipefail

sudo snap remove --purge microk8s

MICROK8S_CHANNEL="1.36/stable"
NAMESPACE="ingress"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
VALUES_FILE="${SCRIPT_DIR}/traefik-values.yaml"

if [[ ! -f "${VALUES_FILE}" ]]; then
  echo "ERROR: ${VALUES_FILE} not found." >&2
  exit 1
fi

echo "==> Seeding MicroK8s launch configuration (TLS 1.3 min + hostpath-storage)..."
sudo mkdir -p /var/snap/microk8s/common
sudo tee /var/snap/microk8s/common/.microk8s.yaml >/dev/null <<'EOF'
---
version: 0.2.0
extraKubeAPIServerArgs:
  --tls-min-version: VersionTLS13
extraKubeletArgs:
  --tls-min-version: VersionTLS13
addons:
  - name: hostpath-storage
EOF

echo "==> Installing MicroK8s (${MICROK8S_CHANNEL}) and kubectl..."
sudo snap install microk8s --classic --channel="${MICROK8S_CHANNEL}"
sudo snap install kubectl --classic

echo "==> Adding ${USER} to microk8s group..."
sudo usermod -a -G microk8s "${USER}"
mkdir -p "${HOME}/.kube"
sudo chown -R "${USER}:${USER}" "${HOME}/.kube"

echo "==> Waiting for MicroK8s to become ready..."
sudo microk8s status --wait-ready

echo "==> Exporting kubeconfig to ${HOME}/.kube/config..."
sudo microk8s config > "${HOME}/.kube/config"
chmod 600 "${HOME}/.kube/config"

echo "==> Installing Traefik via official Helm chart..."
sudo microk8s helm repo add traefik https://traefik.github.io/charts
sudo microk8s helm repo update

sudo microk8s helm upgrade --install traefik traefik/traefik \
  --namespace "${NAMESPACE}" \
  --create-namespace \
  --values "${VALUES_FILE}" \
  --wait

echo "==> Verifying installation..."
kubectl get pods -n "${NAMESPACE}" -o wide
kubectl get ingressclass

echo ""
echo "Done. Run 'newgrp microk8s' (or open a new shell) to use microk8s without sudo."
