# 🧑‍💻 Platform Onboarding Guide — New Engineer

Welcome to the platform! This guide gets you from zero to deploying your first service in under 30 minutes.

---

## 1. Tools to Install

```bash
# AWS CLI
brew install awscli
aws configure --profile mycompany

# kubectl
brew install kubectl

# Helm
brew install helm

# ArgoCD CLI
brew install argocd

# Terraform (for platform engineers)
brew install terraform

# Istio CLI
brew install istioctl

# k9s — terminal Kubernetes UI (highly recommended)
brew install k9s
```

---

## 2. Connect to the Cluster

```bash
# Dev cluster
aws eks update-kubeconfig \
  --name eks-platform-dev \
  --region us-east-1 \
  --profile mycompany \
  --alias dev

# Staging
aws eks update-kubeconfig \
  --name eks-platform-staging \
  --region us-east-1 \
  --profile mycompany \
  --alias staging

# Verify
kubectl --context dev get nodes
```

---

## 3. Deploy Your First Service

Your service needs a Helm values file in the GitOps repo:

```
gitops-repo/
└── environments/
    ├── dev/
    │   └── my-service/
    │       └── values.yaml    ← create this
    ├── staging/
    │   └── my-service/
    │       └── values.yaml
    └── prod/
        └── my-service/
            └── values.yaml
```

**Minimal values.yaml:**

```yaml
replicaCount: 2

image:
  repository: 123456789.dkr.ecr.us-east-1.amazonaws.com/my-service
  tag: "sha-abc1234"
  pullPolicy: IfNotPresent

service:
  type: ClusterIP
  port: 8080

resources:
  requests:
    cpu: 100m
    memory: 128Mi
  limits:
    cpu: 500m
    memory: 512Mi

livenessProbe:
  httpGet:
    path: /health/live
    port: 8080
  initialDelaySeconds: 30

readinessProbe:
  httpGet:
    path: /health/ready
    port: 8080
  initialDelaySeconds: 10

podDisruptionBudget:
  enabled: true
  minAvailable: "50%"

serviceAccount:
  create: true
  annotations:
    eks.amazonaws.com/role-arn: "arn:aws:iam::123456789:role/my-service-irsa"
```

Open a PR to `gitops-repo`. ArgoCD deploys automatically on merge.

---

## 4. Check Your Deployment

```bash
# Watch pods come up
kubectl -n production get pods -l app=my-service -w

# Check logs
kubectl -n production logs -l app=my-service --tail=100 -f

# Check ArgoCD sync status
argocd app get my-service --server argocd.internal

# Open k9s (best way to explore)
k9s --context dev
```

---

## 5. Access Grafana Dashboards

- **Grafana:** https://grafana.internal
- **Default dashboards:**
  - `SLO Overview` — error rates + latency for all services
  - `Kubernetes / Pods` — CPU, memory, restarts per pod
  - `Karpenter` — node provisioning events
  - `ArgoCD` — deployment history

---

## 6. Rules Every Engineer Follows

| Rule | Why |
|---|---|
| Never `kubectl edit` in production | ArgoCD will revert it within 3 minutes |
| Never hardcode secrets | Use Secrets Manager + ESO |
| Always set resource limits | OPA blocks deployments without them |
| Never use `:latest` tag | OPA blocks it; tags must be git SHA |
| Always add liveness + readiness probes | Required by OPA policy |
| Rollback = `git revert` | Never manually scale or edit prod |

---

## 7. On-Call Runbooks

- [P1 Incident Response](runbooks/p1-incident.md)
- [DR Failover](runbooks/dr-failover.md)
- [Terraform State Lock](runbooks/terraform-state-lock.md)
- [ArgoCD Sync Failures](runbooks/argocd-sync-failure.md)
- [Karpenter Node Issues](runbooks/karpenter-nodes.md)

---

## 8. Who to Ask

| Topic | Slack channel |
|---|---|
| Platform / infra issues | `#platform-eng` |
| Deployment help | `#deployments` |
| Incidents | `#incidents` |
| Cost / FinOps | `#finops` |
| Security | `#security-eng` |

---

*Questions? Open a ticket or ping @platform-team in Slack.*
