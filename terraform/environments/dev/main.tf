# ─────────────────────────────────────────────
# Dev Environment — cheap, fast, single-AZ
# ─────────────────────────────────────────────

terraform {
  required_version = ">= 1.7"
  required_providers {
    aws        = { source = "hashicorp/aws", version = "~> 5.40" }
    helm       = { source = "hashicorp/helm", version = "~> 2.12" }
    kubernetes = { source = "hashicorp/kubernetes", version = "~> 2.27" }
  }
  backend "s3" { encrypt = true }
}

provider "aws" {
  region = "us-east-1"
  default_tags {
    tags = local.common_tags
  }
}

locals {
  env          = "dev"
  cluster_name = "eks-platform-dev"
  common_tags = {
    env         = "dev"
    managed-by  = "terraform"
    team        = "platform"
    cost-center = "platform-eng"
  }
}

module "vpc" {
  source = "../../modules/vpc"

  cluster_name    = local.cluster_name
  env             = local.env
  vpc_cidr        = "10.1.0.0/16"
  public_subnets  = ["10.1.1.0/24"]
  private_subnets = ["10.1.10.0/24"]
  intra_subnets   = ["10.1.20.0/24"]
  common_tags     = local.common_tags
}

module "eks" {
  source = "../../modules/eks"

  cluster_name       = local.cluster_name
  cluster_version    = "1.29"
  env                = local.env
  vpc_id             = module.vpc.vpc_id
  private_subnet_ids = module.vpc.private_subnet_ids
  intra_subnet_ids   = module.vpc.intra_subnet_ids

  # Minimal for dev — Karpenter handles burst with Spot
  system_node_min     = 1
  system_node_max     = 3
  system_node_desired = 1

  common_tags = local.common_tags
}

module "karpenter" {
  source = "../../modules/karpenter"

  cluster_name      = module.eks.cluster_name
  oidc_provider_arn = module.eks.oidc_provider_arn
  common_tags       = local.common_tags

  depends_on = [module.eks]
}
