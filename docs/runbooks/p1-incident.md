# 🚨 P1 Incident Runbook — EKS / AWS

**P1 = production down or degraded for > 5% of users | MTTR target: < 30 minutes**

---

## Severity Classification

| Severity | Criteria | Response time |
|---|---|---|
| P1 | Production outage, data loss risk, SLO breach > 1% | Immediate, < 5 min |
| P2 | Significant degradation, single service failing | < 15 min |
| P3 | Minor issue, workaround available | Next business day |

---

## Step 1 — Declare Incident (2 min)

```
Slack #incidents:
"[P1 DECLARED] <brief description>
Affected: <service/feature>
Started: <time>
Impact: <user impact>
IC: @<your-name>"
```

Assign:
- **Incident Commander (IC)** — coordinates, owns comms
- **Technical Lead** — drives investigation
- **Comms lead** (for customer-facing issues)

---

## Step 2 — Triage (5 min)

### Check SLO Dashboard first
```
Grafana → SLO Overview → which service is breaching?
```

### Check recent deployments
```bash
# Any ArgoCD sync in last 30 min?
argocd app history <service-name> --server argocd.internal

# Recent Argo Rollouts?
kubectl -n production get rollouts
kubectl -n production rollout status rollout/<service>
```

### Check pod health
```bash
kubectl -n production get pods | grep -v Running
kubectl -n production describe pod <pod-name>
kubectl -n production logs <pod-name> --previous   # logs from crashed pod
```

### Check node health
```bash
kubectl get nodes
kubectl describe node <node-name>    # look for pressure conditions
```

### Check Karpenter
```bash
kubectl -n kube-system logs -l app.kubernetes.io/name=karpenter --tail=100
kubectl get nodeclaim    # pending node claims
```

---

## Step 3 — Common Issues & Fixes

### 🔴 Pods in CrashLoopBackOff
```bash
kubectl -n production logs <pod> --previous
kubectl -n production describe pod <pod>
# Common causes: bad config, OOM, failed health check
```
**Fix:** Check recent deployment. If bad deploy → rollback:
```bash
argocd app rollback <service> --server argocd.internal
# or
git revert <commit-sha> && git push   # ArgoCD auto-syncs
```

---

### 🔴 Pods stuck in Pending
```bash
kubectl -n production describe pod <pod>   # look for "Insufficient cpu/memory"
kubectl get nodeclaim   # is Karpenter provisioning?
kubectl -n kube-system logs -l app=karpenter --tail=50
```
**Fix:** Check EC2 quotas in us-east-1. Check Karpenter NodePool limits.

---

### 🔴 High error rate (5xx) — not a deployment issue
```bash
# Trace errors in Grafana → Explore → Tempo
# Filter by service + status=ERROR

# Check Istio circuit breaker status
kubectl -n production exec -it <pod> -- curl localhost:15000/clusters | grep ejected
```
**Fix:** Check upstream dependencies (DB, external APIs). Check circuit breaker state.

---

### 🔴 High latency / p99 spike
```bash
# Grafana → Explore → Tempo → filter by latency > 2s
# Look for DB slow queries, external timeouts

# Check RDS metrics
aws cloudwatch get-metric-data \
  --metric-data-queries file://rds-query.json \
  --region us-east-1
```
**Fix:** Check Aurora CloudWatch → `DatabaseConnections`, `ReadLatency`. Check connection pool exhaustion.

---

### 🔴 Terraform state lock stuck
```bash
# Check who holds lock
aws dynamodb get-item \
  --table-name terraform-state-lock-prod \
  --key '{"LockID": {"S": "mycompany-tfstate-prod/eks-platform/prod/terraform.tfstate"}}' \
  --region us-east-1

# Verify NO pipeline is running (GitHub Actions)
# Check S3 state file last-modified timestamp

# Force unlock ONLY after above checks
terraform force-unlock <LOCK_ID>
```

---

## Step 4 — Escalation Path

| Time elapsed | Action |
|---|---|
| 0–15 min | IC + tech lead investigating |
| 15 min | Bring in domain expert (DB, security, networking) |
| 30 min | Notify VP Engineering |
| 1 hour | Customer communications if user-facing |
| 2 hours | Full exec escalation |

---

## Step 5 — Resolution & Communication

```
Slack #incidents:
"[P1 RESOLVED] <service> restored.
Root cause: <brief>
Duration: <X> min
Users affected: <estimate>
Fix applied: <what was done>
Postmortem: <link — due within 48 hours>"
```

---

## Step 6 — Blameless Postmortem (within 48 hours)

Template: [postmortem-template.md](postmortem-template.md)

**Required sections:**
- Timeline (what happened when)
- Root cause (5 Whys)
- Contributing factors
- What went well
- Action items (with owner + due date)

**Culture rule:** Postmortems are blameless. We fix systems, not people.

---

*Owner: Platform Team | Review: Quarterly*
