#!/usr/bin/env bash
# ─────────────────────────────────────────────
# bootstrap-backend.sh
# Creates S3 + DynamoDB for Terraform remote state
# Usage: ./scripts/bootstrap-backend.sh --env dev --region us-east-1
# ─────────────────────────────────────────────
set -euo pipefail

ENV=""
REGION="us-east-1"

while [[ $# -gt 0 ]]; do
  case $1 in
    --env)    ENV="$2";    shift 2 ;;
    --region) REGION="$2"; shift 2 ;;
    *) echo "Unknown: $1"; exit 1 ;;
  esac
done

[[ -z "$ENV" ]] && { echo "Usage: $0 --env <env> [--region <region>]"; exit 1; }

ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
BUCKET="mycompany-tfstate-${ENV}-${ACCOUNT_ID}"
TABLE="terraform-state-lock-${ENV}"

echo "🚀 Bootstrapping Terraform backend for env: ${ENV}"
echo "   Bucket: ${BUCKET}"
echo "   Table:  ${TABLE}"
echo "   Region: ${REGION}"

# S3 bucket with versioning + encryption
if aws s3api head-bucket --bucket "${BUCKET}" 2>/dev/null; then
  echo "✅ S3 bucket already exists"
else
  aws s3api create-bucket \
    --bucket "${BUCKET}" \
    --region "${REGION}" \
    $( [[ "$REGION" != "us-east-1" ]] && echo "--create-bucket-configuration LocationConstraint=${REGION}" )

  aws s3api put-bucket-versioning \
    --bucket "${BUCKET}" \
    --versioning-configuration Status=Enabled

  aws s3api put-bucket-encryption \
    --bucket "${BUCKET}" \
    --server-side-encryption-configuration '{
      "Rules": [{
        "ApplyServerSideEncryptionByDefault": {
          "SSEAlgorithm": "AES256"
        }
      }]
    }'

  aws s3api put-public-access-block \
    --bucket "${BUCKET}" \
    --public-access-block-configuration \
      BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true

  echo "✅ S3 bucket created"
fi

# DynamoDB table for state locking
if aws dynamodb describe-table --table-name "${TABLE}" --region "${REGION}" 2>/dev/null; then
  echo "✅ DynamoDB table already exists"
else
  aws dynamodb create-table \
    --table-name "${TABLE}" \
    --attribute-definitions AttributeName=LockID,AttributeType=S \
    --key-schema AttributeName=LockID,KeyType=HASH \
    --billing-mode PAY_PER_REQUEST \
    --region "${REGION}"

  echo "✅ DynamoDB table created"
fi

echo ""
echo "✅ Backend ready. Add to terraform init:"
echo ""
echo "terraform init \\"
echo "  -backend-config=\"bucket=${BUCKET}\" \\"
echo "  -backend-config=\"key=eks-platform/${ENV}/terraform.tfstate\" \\"
echo "  -backend-config=\"region=${REGION}\" \\"
echo "  -backend-config=\"dynamodb_table=${TABLE}\""
