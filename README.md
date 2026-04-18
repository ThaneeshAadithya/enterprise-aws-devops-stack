# 🚀 Enterprise AWS DevOps Stack

Production-grade platform for 30+ microservices — EKS · Karpenter · KEDA · Istio · Argo CD · OpenTelemetry · Grafana LGTM · OPA · Chaos Engineering · Multi-region DR

[![Terraform](https://img.shields.io/badge/Terraform-1.7+-7F77DD?logo=terraform)](https://www.terraform.io)
[![EKS](https://img.shields.io/badge/EKS-1.29-orange?logo=amazonaws)](https://aws.amazon.com/eks)
[![ArgoCD](https://img.shields.io/badge/ArgoCD-2.10-green?logo=argo)](https://argoproj.github.io/cd)
[![Istio](https://img.shields.io/badge/Istio-1.21-blue?logo=istio)](https://istio.io)
[![License](https://img.shields.io/badge/License-MIT-yellow)](LICENSE)

---

## 📐 Architecture Overview

```
┌─────────────────────────────────────────────────────────────────────┐
│                            AWS Account                               │
│                                                                      │
│  Web User → CloudFront → S3 (static) + ALB (SSR/ISR pods)          │
│  Mobile   → API Gateway + Cognito → Istio Ingress → EKS            │
│                                                                      │
│  ┌────────────────────────────────────────────────────────────┐     │
│  │                    VPC (3 AZs)                              │     │
│  │   Public Subnets │ Private Subnets │ Intra (Control Plane) │     │
│  │                                                             │     │
│  │   ┌──────────────────────────────────────────────────┐    │     │
│  │   │              EKS Cluster (prod)                   │    │     │
│  │   │  ┌────────────┐  ┌────────────┐  ┌───────────┐  │    │     │
│  │   │  │  Managed   │  │ Karpenter  │  │  Istio    │  │    │     │
│  │   │  │ Node Group │  │ NodePools  │  │  Mesh     │  │    │     │
│  │   │  └────────────┘  └────────────┘  └───────────┘  │    │     │
│  │   │                                                   │    │     │
│  │   │  Add-ons: ArgoCD · Karpenter · AWS LBC            │    │     │
│  │   │           KEDA · OTel Collector · Prometheus      │    │     │
│  │   │           Grafana LGTM · Falco · OPA Gatekeeper   │    │     │
│  │   └──────────────────────────────────────────────────┘    │     │
│  └────────────────────────────────────────────────────────────┘     │
│                                                                      │
│  Secrets Manager │ ECR │ IAM/IRSA │ Route53 │ Aurora Global        │
└─────────────────────────────────────────────────────────────────────┘

Every pod → OTel Collector → Tempo (traces) + Mimir (metrics) + Loki (logs)
```

---

## 📦 Repository Structure

```
enterprise-aws-devops-stack/
│
├── terraform/                    # All AWS infrastructure as code
│   ├── modules/
│   │   ├── vpc/                  # VPC, subnets, NAT GW, IGW
│   │   ├── eks/                  # EKS cluster + managed node groups
│   │   ├── karpenter/            # Karpenter controller + NodePools
│   │   ├── irsa/                 # IAM Roles for Service Accounts
│   │   ├── secrets-manager/      # Secrets + ESO integration
│   │   ├── rbac/                 # K8s RBAC + aws-auth
│   │   ├── cloudfront/           # CloudFront + WAF for Next.js
│   │   ├── aurora-global/        # Multi-region Aurora Global DB
│   │   └── api-gateway/          # API Gateway + Cognito for mobile
│   ├── environments/
│   │   ├── dev/
│   │   ├── staging/
│   │   └── prod/
│   └── global/                   # ECR, Route53, S3 backends
│
├── k8s/                          # Kubernetes manifests
│   ├── karpenter/                # NodePool + EC2NodeClass
│   ├── keda/                     # ScaledObjects (SQS, Kafka, Prometheus)
│   ├── istio/                    # VirtualServices, DestinationRules, PeerAuth
│   ├── rollouts/                 # Argo Rollouts canary configs
│   ├── hpa/                      # HPA + VPA configs
│   └── security/                 # PodDisruptionBudgets, NetworkPolicies
│
├── argocd/                       # GitOps deployment
│   ├── bootstrap/                # ArgoCD install + App-of-Apps
│   ├── applications/             # Per-service Application manifests
│   └── projects/                 # ArgoCD Project RBAC
│
├── observability/                # Full LGTM observability stack
│   ├── otel/                     # OpenTelemetry Collector configs
│   ├── loki/                     # Loki + Fluent Bit configs
│   ├── grafana/                  # Dashboards + datasources
│   ├── alertmanager/             # Alert routing rules
│   └── mimir/                    # Long-term metric storage
│
├── security/                     # Security as code
│   ├── opa/                      # OPA Gatekeeper policies
│   ├── falco/                    # Falco runtime security rules
│   └── kyverno/                  # Kyverno admission policies
│
├── chaos/                        # Chaos engineering experiments
├── finops/                       # Cost optimization configs
├── docs/                         # Architecture docs + ADRs + runbooks
├── scripts/                      # Helper shell scripts
└── .github/workflows/            # CI/CD pipelines
```

---

## 🌍 Multi-Environment Strategy

| Env | Cluster | Node Strategy | Min Nodes | Max Nodes |
|---|---|---|---|---|
| dev | Single-AZ | Spot (t3/t3a) | 2 | 10 |
| staging | Multi-AZ | Mixed Spot+On-demand | 3 | 20 |
| prod | Multi-AZ | On-demand critical | 6 | 100 |

---

## 🔄 Full Deployment Flow

```
Developer push to GitHub
        ↓
GitHub Actions:
  lint → test → build Docker image → Trivy CVE scan → push ECR
        ↓
argocd-image-updater detects new image in ECR
        ↓
Commits updated image tag to gitops-repo
        ↓
Argo CD detects Git change → syncs to EKS
        ↓
Argo Rollouts: 5% → 25% → 50% → 100% (canary)
  → AnalysisRun checks error rate from Prometheus
  → Auto-rollback if error rate > 1%
        ↓
OTel Collector captures traces → Tempo
Fluent Bit ships logs → Loki
Prometheus scrapes metrics → Mimir
        ↓
Grafana: metrics + logs + traces in one pane
```

---

## 🔐 Security Layers

| Layer | Tool | What it does |
|---|---|---|
| Identity | IRSA + Cognito | Fine-grained IAM per pod; user auth |
| Secrets | Secrets Manager + ESO | Zero hard-coded secrets |
| Network | Istio mTLS + NetworkPolicies | Encrypted service-to-service; default-deny |
| Admission | OPA Gatekeeper + Kyverno | Block non-compliant workloads at deploy time |
| Runtime | Falco | Detect syscall-level intrusions in real time |
| Image | Trivy in CI | Zero critical CVEs reach production |
| Nodes | IMDSv2 + Pod Security Standards | Restrict dangerous container capabilities |

---

## 🧰 Prerequisites

```bash
terraform  >= 1.7
aws-cli    >= 2.13
kubectl    >= 1.29
helm       >= 3.14
argocd     >= 2.10
istioctl   >= 1.21
```

---

## 🚀 Quick Start

### 1. Bootstrap Terraform state backend
```bash
./scripts/bootstrap-backend.sh --env dev --region us-east-1
```

### 2. Deploy infrastructure
```bash
cd terraform/environments/dev
terraform init -backend-config="bucket=mycompany-tfstate-dev" \
               -backend-config="key=eks-platform/dev/terraform.tfstate" \
               -backend-config="region=us-east-1"
terraform plan -out=tfplan
terraform apply tfplan
```

### 3. Connect kubectl
```bash
aws eks update-kubeconfig --name eks-platform-dev --region us-east-1
kubectl get nodes
```

### 4. Bootstrap Argo CD
```bash
./scripts/bootstrap-argocd.sh --env dev
```

### 5. Install Istio
```bash
./scripts/bootstrap-istio.sh --env dev
```

### 6. Deploy observability stack
```bash
./scripts/bootstrap-observability.sh --env dev
```

---

## 📊 Key Metrics This Stack Achieves

| Metric | Target |
|---|---|
| Platform uptime | 99.9%+ |
| Node provision time | < 60 seconds (Karpenter) |
| Deployment frequency | Multiple per day |
| Rollback time | < 5 minutes (git revert) |
| MTTD (incident detection) | < 5 minutes (SLO alerting) |
| P1 recovery (MTTR) | < 30 minutes |
| Env provisioning | < 30 minutes (Terraform) |
| Compute savings | 40-70% (Spot + Graviton) |
| DR RTO | < 5 minutes (warm standby) |

---

## 📚 Documentation

- [Architecture Decision Records](docs/adr/)
- [Onboarding Guide](docs/onboarding.md)
- [DR Runbook](docs/runbooks/dr-failover.md)
- [P1 Incident Runbook](docs/runbooks/p1-incident.md)
- [Cost Optimization Guide](docs/finops.md)

---

## 📄 License

MIT — see [LICENSE](LICENSE)
