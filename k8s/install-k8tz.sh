#!/usr/bin/env bash
set -euo pipefail

TIMEZONE="${1:-$(timedatectl show --property=Timezone --value 2>/dev/null || echo 'America/Caracas')}"
NAMESPACE="k8tz"

echo "==> Adding k8tz Helm repository..."
sudo microk8s helm repo add k8tz https://k8tz.github.io/k8tz/ --force-update
sudo microk8s helm repo update k8tz

echo "==> Installing k8tz (timezone: ${TIMEZONE})..."
sudo microk8s helm upgrade --install k8tz k8tz/k8tz \
  --set timezone="${TIMEZONE}" \
  --set webhook.failurePolicy=Ignore \
  --wait

echo "==> Verifying k8tz controller pod..."
sudo microk8s kubectl get pods -n "${NAMESPACE}" -o wide

# Testing timezone injection with a temporary busybox pod
# sudo microk8s kubectl run tz-test --rm --attach --quiet --restart=Never --image=busybox -- date

# Force recreation of traefik ingress pod
# kubectl delete pod -l app.kubernetes.io/name=traefik -n ingress
