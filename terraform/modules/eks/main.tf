# ─────────────────────────────────────────────
# EKS Cluster Module
# ─────────────────────────────────────────────

module "eks" {
  source  = "terraform-aws-modules/eks/aws"
  version = "20.8.0"

  cluster_name    = var.cluster_name
  cluster_version = var.cluster_version

  vpc_id                         = var.vpc_id
  subnet_ids                     = var.private_subnet_ids
  control_plane_subnet_ids       = var.intra_subnet_ids
  cluster_endpoint_public_access = var.env == "prod" ? false : true

  # ── Cluster add-ons ───────────────────────────────────────────────
  cluster_addons = {
    coredns = {
      most_recent = true
      configuration_values = jsonencode({
        replicaCount = 2
        resources = {
          limits   = { cpu = "200m", memory = "256Mi" }
          requests = { cpu = "100m", memory = "128Mi" }
        }
      })
    }
    kube-proxy      = { most_recent = true }
    vpc-cni         = { most_recent = true }
    aws-ebs-csi-driver = { most_recent = true }
    aws-efs-csi-driver = { most_recent = true }
  }

  # ── Managed node groups (baseline — Karpenter handles burst) ──────
  eks_managed_node_groups = {
    system = {
      name           = "system-${var.env}"
      instance_types = ["m6i.large", "m6a.large"]
      capacity_type  = "ON_DEMAND"

      min_size     = var.system_node_min
      max_size     = var.system_node_max
      desired_size = var.system_node_desired

      labels = {
        role = "system"
        env  = var.env
      }

      taints = [{
        key    = "CriticalAddonsOnly"
        value  = "true"
        effect = "NO_SCHEDULE"
      }]

      update_config = {
        max_unavailable_percentage = 25
      }

      metadata_options = {
        http_endpoint               = "enabled"
        http_tokens                 = "required"  # IMDSv2 enforced
        http_put_response_hop_limit = 1
      }
    }
  }

  # ── IRSA (IAM Roles for Service Accounts) ─────────────────────────
  enable_irsa = true

  # ── Access entries (replaces aws-auth ConfigMap) ──────────────────
  enable_cluster_creator_admin_permissions = true

  # ── Logging ───────────────────────────────────────────────────────
  cluster_enabled_log_types = ["api", "audit", "authenticator", "controllerManager", "scheduler"]

  tags = merge(var.common_tags, {
    cluster = var.cluster_name
  })
}
