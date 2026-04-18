# ─────────────────────────────────────────────
# CloudFront + WAF — Next.js Frontend
# Static assets cached 1yr, SSR routes bypass cache
# WAF: rate limiting, SQLi, XSS protection
# ─────────────────────────────────────────────

# WAF Web ACL (must be in us-east-1 for CloudFront)
resource "aws_wafv2_web_acl" "main" {
  provider    = aws.us_east
  name        = "app-waf-${var.env}"
  description = "WAF for CloudFront — rate limit + OWASP rules"
  scope       = "CLOUDFRONT"

  default_action {
    allow {}
  }

  # Rate limit — 2000 req per 5 min per IP
  rule {
    name     = "RateLimitRule"
    priority = 1
    action { block {} }
    statement {
      rate_based_statement {
        limit              = 2000
        aggregate_key_type = "IP"
      }
    }
    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "RateLimitRule"
      sampled_requests_enabled   = true
    }
  }

  # AWS Managed Rules — Core rule set (SQLi, XSS, etc.)
  rule {
    name     = "AWSManagedRulesCommonRuleSet"
    priority = 2
    override_action { none {} }
    statement {
      managed_rule_group_statement {
        name        = "AWSManagedRulesCommonRuleSet"
        vendor_name = "AWS"
      }
    }
    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "AWSManagedRulesCommonRuleSet"
      sampled_requests_enabled   = true
    }
  }

  # Known bad inputs rule set
  rule {
    name     = "AWSManagedRulesKnownBadInputsRuleSet"
    priority = 3
    override_action { none {} }
    statement {
      managed_rule_group_statement {
        name        = "AWSManagedRulesKnownBadInputsRuleSet"
        vendor_name = "AWS"
      }
    }
    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "KnownBadInputs"
      sampled_requests_enabled   = true
    }
  }

  visibility_config {
    cloudwatch_metrics_enabled = true
    metric_name                = "AppWAF"
    sampled_requests_enabled   = true
  }

  tags = var.common_tags
}

# CloudFront Distribution
resource "aws_cloudfront_distribution" "nextjs" {
  enabled             = true
  is_ipv6_enabled     = true
  default_root_object = "index.html"
  aliases             = ["app.${var.domain_name}"]
  price_class         = "PriceClass_100"    # US + Europe (cheapest)
  web_acl_id          = aws_wafv2_web_acl.main.arn

  # ── Origin: EKS ALB (SSR / API routes) ──────────────────────────
  origin {
    domain_name = var.alb_dns_name
    origin_id   = "alb-origin"
    custom_origin_config {
      http_port              = 80
      https_port             = 443
      origin_protocol_policy = "https-only"
      origin_ssl_protocols   = ["TLSv1.2"]
      origin_read_timeout    = 30
      origin_keepalive_timeout = 5
    }
    custom_header {
      name  = "X-CloudFront-Secret"
      value = var.cloudfront_secret     # ALB checks this header — blocks direct ALB access
    }
  }

  # ── Default behavior — dynamic routes (SSR), short cache ─────────
  default_cache_behavior {
    target_origin_id       = "alb-origin"
    viewer_protocol_policy = "redirect-to-https"
    allowed_methods        = ["GET", "HEAD", "OPTIONS", "PUT", "POST", "PATCH", "DELETE"]
    cached_methods         = ["GET", "HEAD"]
    compress               = true
    min_ttl                = 0
    default_ttl            = 0        # no caching for SSR
    max_ttl                = 0

    forwarded_values {
      query_string = true
      headers      = ["Authorization", "Accept", "Accept-Language"]
      cookies {
        forward = "all"
      }
    }
  }

  # ── Static assets — cache 1 year (filenames are content-hashed) ──
  ordered_cache_behavior {
    path_pattern           = "/_next/static/*"
    target_origin_id       = "alb-origin"
    viewer_protocol_policy = "redirect-to-https"
    allowed_methods        = ["GET", "HEAD"]
    cached_methods         = ["GET", "HEAD"]
    compress               = true
    min_ttl                = 31536000
    default_ttl            = 31536000
    max_ttl                = 31536000

    forwarded_values {
      query_string = false
      cookies { forward = "none" }
    }
  }

  # ── Public assets (images, fonts) — cache 1 day ──────────────────
  ordered_cache_behavior {
    path_pattern           = "/public/*"
    target_origin_id       = "alb-origin"
    viewer_protocol_policy = "redirect-to-https"
    allowed_methods        = ["GET", "HEAD"]
    cached_methods         = ["GET", "HEAD"]
    compress               = true
    min_ttl                = 0
    default_ttl            = 86400
    max_ttl                = 604800

    forwarded_values {
      query_string = false
      cookies { forward = "none" }
    }
  }

  viewer_certificate {
    acm_certificate_arn      = var.acm_certificate_arn
    ssl_support_method       = "sni-only"
    minimum_protocol_version = "TLSv1.2_2021"
  }

  restrictions {
    geo_restriction {
      restriction_type = "none"
    }
  }

  # Route 53 record
  tags = var.common_tags
}

# Route 53 ALIAS → CloudFront
resource "aws_route53_record" "app" {
  zone_id = var.hosted_zone_id
  name    = "app.${var.domain_name}"
  type    = "A"

  alias {
    name                   = aws_cloudfront_distribution.nextjs.domain_name
    zone_id                = aws_cloudfront_distribution.nextjs.hosted_zone_id
    evaluate_target_health = false
  }
}
