# Firewall E2E Infrastructure
# Manages: DynamoDB table, IAM OIDC provider, IAM roles for GitHub Actions

terraform {
  required_version = ">= 1.9"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  region = var.aws_region
}

# --- Variables ---

variable "aws_region" {
  description = "AWS region for all resources"
  type        = string
  default     = "us-east-1"
}

variable "github_org" {
  description = "GitHub organization or user"
  type        = string
  default     = "jkozina"
}

variable "github_repo_e2e" {
  description = "GitHub repo name for E2E infra"
  type        = string
  default     = "firewall-e2e-infra"
}

variable "github_repo_policy" {
  description = "GitHub repo name for firewall policy"
  type        = string
  default     = "openshift-firewalling"
}

variable "eks_cluster_name" {
  description = "EKS cluster name"
  type        = string
  default     = "firewall-e2e"
}

# --- DynamoDB ---

resource "aws_dynamodb_table" "service_definitions" {
  name         = "ServiceDefinitions"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "name"

  attribute {
    name = "name"
    type = "S"
  }

  tags = {
    Project     = "firewall-e2e"
    ManagedBy   = "terraform"
  }
}

# --- GitHub OIDC Provider ---

data "tls_certificate" "github" {
  url = "https://token.actions.githubusercontent.com/.well-known/openid-configuration"
}

resource "aws_iam_openid_connect_provider" "github" {
  url             = "https://token.actions.githubusercontent.com"
  client_id_list  = ["sts.amazonaws.com"]
  thumbprint_list = data.tls_certificate.github.certificates[*].sha1_fingerprint

  tags = {
    Project   = "firewall-e2e"
    ManagedBy = "terraform"
  }
}

# --- IAM Role: ci-e2e ---
# Used by GitHub Actions in both the E2E infra repo and policy repo

data "aws_caller_identity" "current" {}

resource "aws_iam_role" "ci_e2e" {
  name = "firewall-ci-e2e"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Federated = aws_iam_openid_connect_provider.github.arn
        }
        Action = "sts:AssumeRoleWithWebIdentity"
        Condition = {
          StringLike = {
            "token.actions.githubusercontent.com:sub" = [
              "repo:${var.github_org}/${var.github_repo_e2e}:*",
              "repo:${var.github_org}/${var.github_repo_policy}:*",
            ]
          }
          StringEquals = {
            "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com"
          }
        }
      }
    ]
  })

  tags = {
    Project   = "firewall-e2e"
    ManagedBy = "terraform"
  }
}

# DynamoDB access policy
resource "aws_iam_role_policy" "ci_dynamodb" {
  name = "dynamodb-service-definitions"
  role = aws_iam_role.ci_e2e.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "dynamodb:GetItem",
          "dynamodb:PutItem",
          "dynamodb:DeleteItem",
          "dynamodb:Scan",
        ]
        Resource = aws_dynamodb_table.service_definitions.arn
      }
    ]
  })
}

# EKS access policy
resource "aws_iam_role_policy" "ci_eks" {
  name = "eks-access"
  role = aws_iam_role.ci_e2e.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "eks:DescribeCluster",
          "eks:ListClusters",
        ]
        Resource = "arn:aws:eks:${var.aws_region}:${data.aws_caller_identity.current.account_id}:cluster/${var.eks_cluster_name}"
      }
    ]
  })
}

# --- Outputs ---

output "dynamodb_table_name" {
  value = aws_dynamodb_table.service_definitions.name
}

output "dynamodb_table_arn" {
  value = aws_dynamodb_table.service_definitions.arn
}

output "ci_role_arn" {
  value       = aws_iam_role.ci_e2e.arn
  description = "Set this as AWS_E2E_ROLE_ARN secret in both GitHub repos"
}

output "oidc_provider_arn" {
  value = aws_iam_openid_connect_provider.github.arn
}
