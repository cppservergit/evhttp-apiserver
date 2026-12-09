# MicroK8s Deployment for `apiserver`

This directory contains [apiserver.yaml](apiserver.yaml), a single-file Kubernetes manifest for deploying `apiserver` on MicroK8s behind Traefik (`Ingress`, HTTPS-only).

## 1. Build and Export the Docker Image to `.tgz`

From the repository root:

```bash
docker build -t apiserver:latest .
docker save apiserver:latest | gzip > apiserver.tgz
```

## 2. Import the Image into MicroK8s

Copy `apiserver.tgz` to your MicroK8s host (if building on another machine), then import it into MicroK8s's local containerd image store:

```bash
gunzip -c apiserver.tgz | microk8s ctr image import -
```

Verify the image is available in MicroK8s:

```bash
microk8s ctr images ls | grep apiserver
```

> **Note:** `apiserver.yaml` sets `image: apiserver:latest` with `imagePullPolicy: Never` so MicroK8s uses the locally imported image instead of attempting to pull from a remote registry.

## 3. Configure `apiserver.yaml`

Before applying, update the placeholder values in [apiserver.yaml](apiserver.yaml):

- **`Secret` (`apiserver-secret`)**: Replace all `CHANGE_ME` values (`DB_0`, `DB_1`, `JWT_SECRET`, `TELEMETRY_API_KEY`, `API_USER`, `API_PASS`, `REMOTE_API_KEY`). Do not commit real credentials to version control.
- **`ConfigMap` (`apiserver-config`)**: Adjust non-sensitive settings (`LOGIN_PROVIDER`, `API_URL`, `CORS_ALLOWED_ORIGINS`, `TRUST_PROXY_IP`, etc.) for your environment.
- **`TLSOption` (`ingress/default`) & `Ingress` (`apiserver-ingress`, HTTPS only)**:
  - Enforces TLS 1.3 minimum globally on Traefik (preserving hybrid post-quantum `X25519MLKEM768` key exchange and preventing TLS 1.2 downgrade).
  - Routed exclusively through Traefik's `websecure` entrypoint with TLS enabled (`traefik.ingress.kubernetes.io/router.entrypoints: websecure`, `traefik.ingress.kubernetes.io/router.tls: "true"`).
  - In development, Traefik serves its built-in default self-signed certificate automatically — no TLS secret is required.
  - For production with `cert-manager`, uncomment `cert-manager.io/cluster-issuer` and `spec.tls` in [apiserver.yaml](apiserver.yaml), and set `host` to your domain.

## 4. Deploy

```bash
microk8s kubectl apply -f k8s/apiserver.yaml
```

Check rollout and pod status:

```bash
microk8s kubectl rollout status deployment/apiserver -n apiserver
microk8s kubectl get pods,svc,ingress -n apiserver
```

## 5. Updating the Image

After building, exporting, and re-importing a new `apiserver.tgz` with the same `apiserver:latest` tag, restart the deployment to pick up the updated image:

```bash
microk8s kubectl rollout restart deployment/apiserver -n apiserver
```
