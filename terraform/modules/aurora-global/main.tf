# ─────────────────────────────────────────────
# Aurora Global Database — Multi-Region DR
# Primary: us-east-1 | Standby: us-west-2
# RTO < 5 minutes on regional failover
# ─────────────────────────────────────────────

# Global cluster spans both regions
resource "aws_rds_global_cluster" "main" {
  global_cluster_identifier = "app-global-${var.env}"
  engine                    = "aurora-postgresql"
  engine_version            = "16.4"
  database_name             = var.database_name
  storage_encrypted         = true
  deletion_protection       = var.env == "prod" ? true : false
}

# ── Primary cluster (us-east-1) ───────────────────────────────────────
resource "aws_rds_cluster" "primary" {
  provider = aws.us_east

  global_cluster_identifier = aws_rds_global_cluster.main.id
  cluster_identifier        = "app-primary-${var.env}"
  engine                    = "aurora-postgresql"
  engine_version            = "16.4"
  database_name             = var.database_name
  master_username           = var.master_username
  master_password           = random_password.db_password.result
  db_subnet_group_name      = var.primary_subnet_group
  vpc_security_group_ids    = var.primary_security_group_ids
  storage_encrypted         = true
  kms_key_id                = var.primary_kms_key_arn

  backup_retention_period = 35    # 35 days of backups
  preferred_backup_window = "03:00-04:00"  # 3 AM UTC

  enabled_cloudwatch_logs_exports = ["postgresql"]

  performance_insights_enabled          = true
  performance_insights_retention_period = 7

  deletion_protection = var.env == "prod" ? true : false

  tags = var.common_tags
}

resource "aws_rds_cluster_instance" "primary" {
  count      = var.env == "prod" ? 3 : 1
  provider   = aws.us_east
  identifier = "app-primary-${var.env}-${count.index}"

  cluster_identifier   = aws_rds_cluster.primary.id
  instance_class       = var.db_instance_class
  engine               = "aurora-postgresql"
  publicly_accessible  = false

  performance_insights_enabled = true
  monitoring_interval          = 30
  monitoring_role_arn          = var.rds_monitoring_role_arn

  tags = var.common_tags
}

# ── Standby cluster (us-west-2) — read-only until promoted ───────────
resource "aws_rds_cluster" "standby" {
  provider = aws.us_west

  global_cluster_identifier = aws_rds_global_cluster.main.id
  cluster_identifier        = "app-standby-${var.env}"
  engine                    = "aurora-postgresql"
  engine_version            = "16.4"
  db_subnet_group_name      = var.standby_subnet_group
  vpc_security_group_ids    = var.standby_security_group_ids
  storage_encrypted         = true
  kms_key_id                = var.standby_kms_key_arn

  # No master credentials — inherited from global cluster
  skip_final_snapshot = true

  tags = var.common_tags
}

resource "aws_rds_cluster_instance" "standby" {
  count    = var.env == "prod" ? 2 : 1
  provider = aws.us_west

  identifier         = "app-standby-${var.env}-${count.index}"
  cluster_identifier = aws_rds_cluster.standby.id
  instance_class     = var.db_instance_class
  engine             = "aurora-postgresql"
  publicly_accessible = false

  tags = var.common_tags
}

# ── Route 53 — auto-failover DNS ─────────────────────────────────────
resource "aws_route53_record" "db_primary" {
  zone_id = var.hosted_zone_id
  name    = "db.${var.domain_name}"
  type    = "CNAME"
  ttl     = 60    # low TTL for fast failover

  set_identifier = "primary"
  failover_routing_policy {
    type = "PRIMARY"
  }

  records        = [aws_rds_cluster.primary.endpoint]
  health_check_id = aws_route53_health_check.primary_db.id
}

resource "aws_route53_record" "db_standby" {
  zone_id = var.hosted_zone_id
  name    = "db.${var.domain_name}"
  type    = "CNAME"
  ttl     = 60

  set_identifier = "standby"
  failover_routing_policy {
    type = "SECONDARY"
  }

  records = [aws_rds_cluster.standby.endpoint]
}

resource "aws_route53_health_check" "primary_db" {
  fqdn              = aws_rds_cluster.primary.endpoint
  port              = 5432
  type              = "TCP"
  failure_threshold = 3
  request_interval  = 10

  tags = var.common_tags
}

# ── S3 Cross-Region Replication ───────────────────────────────────────
resource "aws_s3_bucket_replication_configuration" "app_data" {
  role   = var.s3_replication_role_arn
  bucket = var.primary_s3_bucket_id

  rule {
    id     = "replicate-all"
    status = "Enabled"

    destination {
      bucket        = "arn:aws:s3:::${var.standby_s3_bucket}"
      storage_class = "STANDARD_IA"

      replication_time {
        status  = "Enabled"
        time { minutes = 15 }
      }
      metrics {
        status = "Enabled"
        event_threshold { minutes = 15 }
      }
    }
  }
}

# ── Random password (stored in Secrets Manager) ───────────────────────
resource "random_password" "db_password" {
  length           = 32
  special          = true
  override_special = "!#$%&*()-_=+[]{}<>?"
}

resource "aws_secretsmanager_secret" "db_password" {
  name                    = "/${var.env}/aurora/master-password"
  recovery_window_in_days = 7
  tags                    = var.common_tags
}

resource "aws_secretsmanager_secret_version" "db_password" {
  secret_id     = aws_secretsmanager_secret.db_password.id
  secret_string = jsonencode({
    username = var.master_username
    password = random_password.db_password.result
    host     = aws_rds_cluster.primary.endpoint
    port     = 5432
    dbname   = var.database_name
  })
}
