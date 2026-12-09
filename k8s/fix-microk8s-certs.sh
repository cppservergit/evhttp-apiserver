#!/usr/bin/env bash

set -euo pipefail

# renew microk8s certificates using the current host IP
# fixes the problem when multipass assigns a new IP to the VM and kubectl stops working

sudo microk8s refresh-certs --cert ca.crt
openssl x509 -in /var/snap/microk8s/current/certs/kubelet.crt -noout -text | grep -A1 "Subject Alternative Name"
sudo microk8s status --wait-ready
sudo microk8s config > ~/.kube/config
chmod 600 ~/.kube/config
kubectl logs -l app.kubernetes.io/name=traefik -n ingress --tail=10
