# 🔒 Terraform State Lock Runbook

When a CI/CD pipeline crashes mid-apply, the DynamoDB lock remains held.
**Never force-unlock blindly.** Follow this process.

---

## Step 1 — Read the lock metadata
```bash
aws dynamodb get-item \
  --table-name terraform-state-lock-<ENV> \
  --key '{"LockID": {"S": "<BUCKET>/<KEY>"}}' \
  --region us-east-1
```
Check: **Who holds it? When was it acquired? What operation?**

## Step 2 — Verify no pipeline is actively running
Check GitHub Actions / Jenkins — not just assume. A running pipeline will re-corrupt state if you unlock mid-apply.

## Step 3 — Check S3 state file last-modified timestamp
```bash
aws s3 ls s3://<BUCKET>/<KEY> --region us-east-1
```
If the timestamp is **older than the lock** → the apply likely crashed and is not running.

## Step 4 — Pull and inspect current state
```bash
terraform state list
```
Does it match AWS reality? If drift exists, reconcile before proceeding.

## Step 5 — Force unlock
```bash
terraform force-unlock <LOCK_ID>
```

## Step 6 — Run terraform plan before any apply
```bash
terraform plan
```
Confirm no unexpected drift before proceeding with any apply.

---

**What we built after our first state lock incident:**
- S3 versioning on all state buckets (restore to any point)
- DynamoDB lock TTL monitoring alert (> 30 min → notify #platform-eng)
- CI pipeline sends Slack notification on crash — even mid-apply
