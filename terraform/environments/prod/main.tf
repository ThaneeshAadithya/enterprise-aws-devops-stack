# ─────────────────────────────────────────────
# Production Environment
# us-east-1 primary | us-west-2 DR
# ─────────────────────────────────────────────

terraform {
  required_version = ">= 1.7"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.40"
    }
    helm = {
      source  = "hashicorp/helm"
      version = "~> 2.12"
    }
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "~> 2.27"
    }
  }

  backend "s3" {
    # Populated via -backend-config flags (see scripts/bootstrap-backend.sh)
    encrypt        = true
    use_lockfile   = true   # native S3 locking (TF 1.7+)
  }
}

provider "aws" {
  region = "us-east-1"
  alias  = "us_east"
  default_tags {
    tags = local.common_tags
  }
}

provider "aws" {
  region = "us-west-2"
  alias  = "us_west"
  default_tags {
    tags = local.common_tags
  }
}

locals {
  env          = "prod"
  cluster_name = "eks-platform-prod"
  common_tags = {
    env        = "prod"
    managed-by = "terraform"
    team       = "platform"
    cost-center = "platform-eng"
  }
}

# ── VPC ───────────────────────────────────────────────────────────────
module "vpc" {
  source = "../../modules/vpc"

  cluster_name    = local.cluster_name
  env             = local.env
  vpc_cidr        = "10.0.0.0/16"
  public_subnets  = ["10.0.1.0/24", "10.0.2.0/24", "10.0.3.0/24"]
  private_subnets = ["10.0.10.0/24", "10.0.11.0/24", "10.0.12.0/24"]
  intra_subnets   = ["10.0.20.0/24", "10.0.21.0/24", "10.0.22.0/24"]
  common_tags     = local.common_tags
}

# ── EKS Cluster ───────────────────────────────────────────────────────
module "eks" {
  source = "../../modules/eks"

  cluster_name       = local.cluster_name
  cluster_version    = "1.29"
  env                = local.env
  vpc_id             = module.vpc.vpc_id
  private_subnet_ids = module.vpc.private_subnet_ids
  intra_subnet_ids   = module.vpc.intra_subnet_ids

  system_node_min     = 3
  system_node_max     = 9
  system_node_desired = 3

  common_tags = local.common_tags
}

# ── Karpenter ─────────────────────────────────────────────────────────
module "karpenter" {
  source = "../../modules/karpenter"

  cluster_name       = module.eks.cluster_name
  oidc_provider_arn  = module.eks.oidc_provider_arn
  common_tags        = local.common_tags

  depends_on = [module.eks]
}

# ── Aurora Global (Primary) ───────────────────────────────────────────
module "aurora_global" {
  source = "../../modules/aurora-global"

  env                       = local.env
  database_name             = "appdb"
  master_username           = "dbadmin"
  db_instance_class         = "db.r8g.xlarge"
  primary_subnet_group      = module.vpc.private_subnet_ids[0]
  primary_security_group_ids = [module.eks.node_security_group_id]
  standby_subnet_group      = "standby-subnet-group-id"   # created in us-west-2
  standby_security_group_ids = ["sg-standby-id"]
  primary_kms_key_arn       = aws_kms_key.rds.arn
  standby_kms_key_arn       = aws_kms_key.rds_dr.arn
  hosted_zone_id            = data.aws_route53_zone.main.zone_id
  domain_name               = "internal.mycompany.com"
  s3_replication_role_arn   = aws_iam_role.s3_replication.arn
  primary_s3_bucket_id      = aws_s3_bucket.app_data.id
  standby_s3_bucket         = "mycompany-app-data-dr"
  rds_monitoring_role_arn   = aws_iam_role.rds_monitoring.arn
  common_tags               = local.common_tags

  providers = {
    aws.us_east = aws.us_east
    aws.us_west = aws.us_west
  }
}

# ── KMS Keys ─────────────────────────────────────────────────────────
resource "aws_kms_key" "rds" {
  description             = "RDS encryption key — prod us-east-1"
  deletion_window_in_days = 30
  enable_key_rotation     = true
  tags                    = local.common_tags
}

resource "aws_kms_key" "rds_dr" {
  provider                = aws.us_west
  description             = "RDS encryption key — prod us-west-2 DR"
  deletion_window_in_days = 30
  enable_key_rotation     = true
  tags                    = local.common_tags
}

data "aws_route53_zone" "main" {
  name         = "mycompany.com"
  private_zone = false
}
