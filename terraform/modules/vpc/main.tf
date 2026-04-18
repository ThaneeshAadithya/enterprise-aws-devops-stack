# ─────────────────────────────────────────────
# VPC Module — 3-AZ production-grade network
# Public + Private + Intra (control plane) subnets
# ─────────────────────────────────────────────

module "vpc" {
  source  = "terraform-aws-modules/vpc/aws"
  version = "5.5.0"

  name = "${var.cluster_name}-vpc"
  cidr = var.vpc_cidr   # e.g. "10.0.0.0/16"

  azs = slice(data.aws_availability_zones.available.names, 0, 3)

  # Public — NAT GW, ALB, bastion (if any)
  public_subnets  = var.public_subnets   # e.g. ["10.0.1.0/24", "10.0.2.0/24", "10.0.3.0/24"]

  # Private — EKS worker nodes, RDS, ElastiCache
  private_subnets = var.private_subnets  # e.g. ["10.0.10.0/24", "10.0.11.0/24", "10.0.12.0/24"]

  # Intra — EKS control plane ENIs (no internet access)
  intra_subnets   = var.intra_subnets    # e.g. ["10.0.20.0/24", "10.0.21.0/24", "10.0.22.0/24"]

  enable_nat_gateway     = true
  single_nat_gateway     = var.env == "prod" ? false : true   # HA NAT in prod
  enable_dns_hostnames   = true
  enable_dns_support     = true

  # Required tags for Karpenter and AWS Load Balancer Controller
  public_subnet_tags = {
    "kubernetes.io/role/elb"                        = 1
    "kubernetes.io/cluster/${var.cluster_name}"     = "shared"
  }

  private_subnet_tags = {
    "kubernetes.io/role/internal-elb"               = 1
    "kubernetes.io/cluster/${var.cluster_name}"     = "shared"
    "karpenter.sh/discovery"                        = var.cluster_name
  }

  tags = merge(var.common_tags, {
    "karpenter.sh/discovery" = var.cluster_name
  })
}

# ── VPC Flow Logs (security + cost analysis) ─────────────────────────
resource "aws_flow_log" "vpc" {
  vpc_id          = module.vpc.vpc_id
  traffic_type    = "ALL"
  iam_role_arn    = aws_iam_role.flow_log.arn
  log_destination = aws_cloudwatch_log_group.flow_log.arn
}

resource "aws_cloudwatch_log_group" "flow_log" {
  name              = "/aws/vpc-flow-log/${var.cluster_name}"
  retention_in_days = 30
  tags              = var.common_tags
}

data "aws_availability_zones" "available" {
  state = "available"
}
