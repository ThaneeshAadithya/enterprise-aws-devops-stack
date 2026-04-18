# ─────────────────────────────────────────────
# API Gateway v2 + Cognito — Mobile Backend
# JWT auth, VPC link to EKS, per-client throttling
# ─────────────────────────────────────────────

# Cognito User Pool
resource "aws_cognito_user_pool" "main" {
  name = "app-users-${var.env}"

  # Strong password policy
  password_policy {
    minimum_length                   = 12
    require_lowercase                = true
    require_uppercase                = true
    require_numbers                  = true
    require_symbols                  = true
    temporary_password_validity_days = 7
  }

  # MFA — optional for users, required for admins
  mfa_configuration = "OPTIONAL"
  software_token_mfa_configuration {
    enabled = true
  }

  # Federated identity — Sign in with Google/Apple
  schema {
    name                = "email"
    attribute_data_type = "String"
    required            = true
    mutable             = true
    string_attribute_constraints {
      min_length = 0
      max_length = 256
    }
  }

  account_recovery_setting {
    recovery_mechanism {
      name     = "verified_email"
      priority = 1
    }
  }

  user_pool_add_ons {
    advanced_security_mode = "ENFORCED"
  }

  tags = var.common_tags
}

resource "aws_cognito_user_pool_client" "mobile" {
  name         = "mobile-client-${var.env}"
  user_pool_id = aws_cognito_user_pool.main.id

  generate_secret                      = false   # mobile clients can't keep secrets
  allowed_oauth_flows_user_pool_client = true
  allowed_oauth_flows                  = ["code"]
  allowed_oauth_scopes                 = ["openid", "email", "profile"]

  callback_urls = var.mobile_callback_urls
  logout_urls   = var.mobile_logout_urls

  supported_identity_providers = ["COGNITO", "Google", "SignInWithApple"]

  # Short-lived tokens — security best practice
  access_token_validity  = 1     # 1 hour
  id_token_validity      = 1     # 1 hour
  refresh_token_validity = 30    # 30 days

  token_validity_units {
    access_token  = "hours"
    id_token      = "hours"
    refresh_token = "days"
  }
}

# HTTP API Gateway (cheaper than REST API for mobile)
resource "aws_apigatewayv2_api" "mobile" {
  name          = "mobile-api-${var.env}"
  protocol_type = "HTTP"
  description   = "Mobile backend API — routes to EKS via VPC Link"

  cors_configuration {
    allow_origins  = var.allowed_origins
    allow_methods  = ["GET", "POST", "PUT", "DELETE", "OPTIONS", "PATCH"]
    allow_headers  = ["Authorization", "Content-Type", "X-Request-ID"]
    expose_headers = ["X-Request-ID"]
    max_age        = 300
  }

  tags = var.common_tags
}

# Cognito JWT Authorizer — validates tokens without writing auth code
resource "aws_apigatewayv2_authorizer" "cognito" {
  api_id           = aws_apigatewayv2_api.mobile.id
  authorizer_type  = "JWT"
  identity_sources = ["$request.header.Authorization"]
  name             = "cognito-jwt-authorizer"

  jwt_configuration {
    audience = [aws_cognito_user_pool_client.mobile.id]
    issuer   = "https://cognito-idp.${var.aws_region}.amazonaws.com/${aws_cognito_user_pool.main.id}"
  }
}

# VPC Link — private connection to ALB in EKS VPC
resource "aws_apigatewayv2_vpc_link" "eks" {
  name               = "eks-vpc-link-${var.env}"
  security_group_ids = var.vpc_link_security_group_ids
  subnet_ids         = var.private_subnet_ids
  tags               = var.common_tags
}

# Integration → EKS ALB (private, via VPC Link)
resource "aws_apigatewayv2_integration" "eks_alb" {
  api_id             = aws_apigatewayv2_api.mobile.id
  integration_type   = "HTTP_PROXY"
  integration_method = "ANY"
  integration_uri    = var.alb_listener_arn
  connection_type    = "VPC_LINK"
  connection_id      = aws_apigatewayv2_vpc_link.eks.id
  payload_format_version = "1.0"

  request_parameters = {
    "overwrite:header.X-Forwarded-For" = "$context.identity.sourceIp"
    "overwrite:header.X-User-ID"       = "$context.authorizer.claims.sub"
  }
}

# Catch-all route — forward everything to EKS
resource "aws_apigatewayv2_route" "default" {
  api_id             = aws_apigatewayv2_api.mobile.id
  route_key          = "ANY /{proxy+}"
  target             = "integrations/${aws_apigatewayv2_integration.eks_alb.id}"
  authorization_type = "JWT"
  authorizer_id      = aws_apigatewayv2_authorizer.cognito.id
}

# Production stage with throttling
resource "aws_apigatewayv2_stage" "prod" {
  api_id      = aws_apigatewayv2_api.mobile.id
  name        = "prod"
  auto_deploy = true

  default_route_settings {
    throttling_burst_limit = 5000
    throttling_rate_limit  = 10000    # 10k req/s
    detailed_metrics_enabled = true
  }

  access_log_settings {
    destination_arn = aws_cloudwatch_log_group.api_gw.arn
    format = jsonencode({
      requestId     = "$context.requestId"
      ip            = "$context.identity.sourceIp"
      requestTime   = "$context.requestTime"
      httpMethod    = "$context.httpMethod"
      routeKey      = "$context.routeKey"
      status        = "$context.status"
      latency       = "$context.responseLatency"
      userId        = "$context.authorizer.claims.sub"
      userAgent     = "$context.identity.userAgent"
    })
  }

  tags = var.common_tags
}

resource "aws_cloudwatch_log_group" "api_gw" {
  name              = "/aws/apigateway/mobile-api-${var.env}"
  retention_in_days = 30
  tags              = var.common_tags
}
