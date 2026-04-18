#!/usr/bin/env bash
# ─────────────────────────────────────────────
# bootstrap-argocd.sh — Install ArgoCD and apply root App-of-Apps
# Usage: ./scripts/bootstrap-argocd.sh --env dev
# ─────────────────────────────────────────────
set -euo pipefail

ENV=""
while [[ $# -gt 0 ]]; do
  case $1 in
    --env) ENV="$2"; shift 2 ;;
    *) echo "Unknown: $1"; exit 1 ;;
  esac
done

[[ -z "$ENV" ]] && { echo "Usage: $0 --env <dev|staging|prod>"; exit 1; }

ARGOCD_VERSION="v2.10.5"
ARGOCD_NS="argocd"

echo "🚀 Bootstrapping ArgoCD for env: ${ENV}"

# Create namespace
kubectl create namespace "${ARGOCD_NS}" --dry-run=client -o yaml | kubectl apply -f -

# Install ArgoCD
kubectl apply -n "${ARGOCD_NS}" \
  -f "https://raw.githubusercontent.com/argoproj/argo-cd/${ARGOCD_VERSION}/manifests/install.yaml"

echo "⏳ Waiting for ArgoCD to be ready..."
kubectl -n "${ARGOCD_NS}" wait --for=condition=available deployment/argocd-server --timeout=300s

# Apply root App-of-Apps
kubectl apply -f argocd/bootstrap/root-app.yaml

# Get initial admin password
echo ""
echo "✅ ArgoCD installed!"
echo ""
echo "Admin password:"
kubectl -n argocd get secret argocd-initial-admin-secret \
  -o jsonpath="{.data.password}" | base64 -d && echo

echo ""
echo "Port-forward to access UI:"
echo "  kubectl -n argocd port-forward svc/argocd-server 8080:443"
echo "  Then open: https://localhost:8080"
