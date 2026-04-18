# 🚨 Disaster Recovery Runbook — Multi-Region Failover

**Target RTO: < 5 minutes | Target RPO: < 30 seconds**

> ⚠️ Run a failover drill **quarterly**. A DR plan never tested is not a plan.

---

## When to Trigger DR Failover

Trigger this runbook when **ALL** of the following are true:
- Route 53 health check for primary region (us-east-1) has been failing > 2 minutes
- At least 2 engineers have confirmed the region is unavailable (not a monitoring issue)
- Engineering manager or on-call lead has approved failover

---

## Step 1 — Verify Primary Failure (2 min)

```bash
# Check Route 53 health check status
aws route53 get-health-check-status \
  --health-check-id <PRIMARY_HEALTH_CHECK_ID> \
  --region us-east-1

# Check EKS cluster reachability
kubectl --context eks-platform-prod get nodes

# Check ALB health
aws elbv2 describe-target-health \
  --target-group-arn <TARGET_GROUP_ARN>
```

**Expected outcome:** Health check UNHEALTHY, kubectl times out, ALB targets unhealthy.

---

## Step 2 — Notify Stakeholders

```
Slack #incidents:
"[DR ACTIVATED] Initiating failover from us-east-1 to us-west-2.
Primary region degraded since <TIME>.
Estimated restoration: < 5 min.
Incident commander: @<your-name>"
```

---

## Step 3 — Promote Aurora Standby to Primary (1 min)

```bash
# Switch to DR region
export AWS_DEFAULT_REGION=us-west-2

# Promote standby cluster to writer
aws rds failover-global-cluster \
  --global-cluster-identifier app-global-prod \
  --target-db-cluster-identifier arn:aws:rds:us-west-2:123456789:cluster:app-standby-prod

# Monitor promotion status (takes ~60 seconds)
watch -n5 aws rds describe-global-clusters \
  --global-cluster-identifier app-global-prod \
  --query 'GlobalClusters[0].GlobalClusterMembers[*].{ARN:DBClusterArn,Writer:IsWriter}'
```

**Expected outcome:** us-west-2 cluster shows `IsWriter: true`

---

## Step 4 — Scale DR EKS Cluster to 100% (2 min)

```bash
# Point kubectl to DR cluster
aws eks update-kubeconfig \
  --name eks-platform-dr \
  --region us-west-2

# Karpenter will auto-provision nodes — verify
kubectl get nodes -w

# Force ArgoCD sync in DR cluster (same GitOps repo)
argocd app sync root --server argocd.dr.internal --force

# Verify all 30+ services come up healthy
kubectl get pods -n production --field-selector=status.phase!=Running
```

---

## Step 5 — DNS Failover (Automatic, verify it happened)

Route 53 failover routing triggers automatically when the health check fails.
Verify it happened:

```bash
# Confirm DNS now resolves to us-west-2 ALB
dig api.mycompany.com +short

# Should return the us-west-2 ALB IP, not us-east-1
nslookup api.mycompany.com
```

If DNS has NOT failed over automatically, force it:
```bash
aws route53 change-resource-record-sets \
  --hosted-zone-id <ZONE_ID> \
  --change-batch file://dns-failover-manual.json
```

---

## Step 6 — Validate 30+ Services (1 min)

```bash
# Check all pods running
kubectl get pods -n production | grep -v Running

# Run smoke tests against DR endpoint
./scripts/smoke-test.sh --env dr --base-url https://api.mycompany.com

# Check SLO dashboard — error rate should return to < 0.1%
# Grafana: https://grafana.dr.internal/d/slo-overview
```

---

## Step 7 — Declare RTO Met / Escalate

If all services healthy and smoke tests pass:
```
Slack #incidents:
"[DR COMPLETE] Failover to us-west-2 complete.
All 30+ services healthy. Elapsed time: <X> min.
SLO dashboard: <link>
Monitoring DR cluster."
```

If services still degraded at 10 minutes — escalate to VP Engineering.

---

## Failback — Returning to us-east-1

> Only attempt failback once us-east-1 is confirmed stable for > 30 minutes.

1. Verify primary region healthy
2. Re-sync Aurora data (verify replication lag < 1 second)
3. Promote us-east-1 back to primary writer
4. Route 53 auto-fails back when health check recovers
5. Scale DR cluster back to warm standby (20%)

---

## Post-Incident

- [ ] Write blameless postmortem within 48 hours
- [ ] Review RTO — did we meet < 5 min?
- [ ] Update this runbook with lessons learned
- [ ] Schedule next DR drill

---

*Last tested: [DATE] | RTO achieved: [X] min | Owner: Platform Team*
