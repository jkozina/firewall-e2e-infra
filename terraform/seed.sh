#!/bin/bash
# Seed the DynamoDB ServiceDefinitions table with initial data.
# Run after terraform apply.
# Usage: ./seed.sh [region]
set -euo pipefail

REGION="${1:-us-east-1}"
TABLE="ServiceDefinitions"

echo "Seeding $TABLE in $REGION..."

# Prometheus / Grafana monitoring stack
aws dynamodb put-item \
  --table-name "$TABLE" \
  --region "$REGION" \
  --item '{
    "name": {"S": "MONITORING-E1"},
    "addresses": {"L": [
      {"S": "10.0.90.5/32"},
      {"S": "10.0.90.6/32"},
      {"S": "10.0.90.7/32"}
    ]},
    "updated_at": {"S": "2026-04-19T00:00:00Z"},
    "updated_by": {"S": "seed-script"}
  }'
echo "  MONITORING-E1 (Prometheus/Grafana)"

# Centralized logging collectors (Splunk forwarders)
aws dynamodb put-item \
  --table-name "$TABLE" \
  --region "$REGION" \
  --item '{
    "name": {"S": "LOGGING-COLLECTORS"},
    "addresses": {"L": [
      {"S": "10.0.80.10/32"},
      {"S": "10.0.80.11/32"},
      {"S": "10.0.80.12/32"},
      {"S": "10.0.80.13/32"}
    ]},
    "updated_at": {"S": "2026-04-19T00:00:00Z"},
    "updated_by": {"S": "seed-script"}
  }'
echo "  LOGGING-COLLECTORS (Splunk forwarders)"

# Vault cluster for secrets management
aws dynamodb put-item \
  --table-name "$TABLE" \
  --region "$REGION" \
  --item '{
    "name": {"S": "VAULT-SERVERS"},
    "addresses": {"L": [
      {"S": "10.0.50.20/32"},
      {"S": "10.0.50.21/32"},
      {"S": "10.0.50.22/32"}
    ]},
    "updated_at": {"S": "2026-04-19T00:00:00Z"},
    "updated_by": {"S": "seed-script"}
  }'
echo "  VAULT-SERVERS (HashiCorp Vault)"

# CI/CD runners (Jenkins/GitHub Actions self-hosted)
aws dynamodb put-item \
  --table-name "$TABLE" \
  --region "$REGION" \
  --item '{
    "name": {"S": "CI-RUNNERS"},
    "addresses": {"L": [
      {"S": "10.0.40.0/26"}
    ]},
    "updated_at": {"S": "2026-04-19T00:00:00Z"},
    "updated_by": {"S": "seed-script"}
  }'
echo "  CI-RUNNERS (Jenkins/GH Actions)"

# Container image registries
aws dynamodb put-item \
  --table-name "$TABLE" \
  --region "$REGION" \
  --item '{
    "name": {"S": "REGISTRY-SERVERS"},
    "addresses": {"L": [
      {"S": "10.0.30.50/32"},
      {"S": "10.0.30.51/32"}
    ]},
    "updated_at": {"S": "2026-04-19T00:00:00Z"},
    "updated_by": {"S": "seed-script"}
  }'
echo "  REGISTRY-SERVERS (container registries)"

# DNS resolvers (internal)
aws dynamodb put-item \
  --table-name "$TABLE" \
  --region "$REGION" \
  --item '{
    "name": {"S": "INTERNAL-DNS"},
    "addresses": {"L": [
      {"S": "10.0.2.10/32"},
      {"S": "10.0.2.11/32"}
    ]},
    "updated_at": {"S": "2026-04-19T00:00:00Z"},
    "updated_by": {"S": "seed-script"}
  }'
echo "  INTERNAL-DNS (internal resolvers)"

# NTP time sources
aws dynamodb put-item \
  --table-name "$TABLE" \
  --region "$REGION" \
  --item '{
    "name": {"S": "NTP-SERVERS"},
    "addresses": {"L": [
      {"S": "10.0.2.20/32"},
      {"S": "10.0.2.21/32"},
      {"S": "169.254.169.123/32"}
    ]},
    "updated_at": {"S": "2026-04-19T00:00:00Z"},
    "updated_by": {"S": "seed-script"}
  }'
echo "  NTP-SERVERS (time sources)"

# LDAP / Active Directory for auth
aws dynamodb put-item \
  --table-name "$TABLE" \
  --region "$REGION" \
  --item '{
    "name": {"S": "LDAP-SERVERS"},
    "addresses": {"L": [
      {"S": "10.0.5.100/32"},
      {"S": "10.0.5.101/32"}
    ]},
    "updated_at": {"S": "2026-04-19T00:00:00Z"},
    "updated_by": {"S": "seed-script"}
  }'
echo "  LDAP-SERVERS (Active Directory)"

# Backup targets (S3 gateway endpoints / NFS)
aws dynamodb put-item \
  --table-name "$TABLE" \
  --region "$REGION" \
  --item '{
    "name": {"S": "BACKUP-TARGETS"},
    "addresses": {"L": [
      {"S": "10.0.60.0/24"}
    ]},
    "updated_at": {"S": "2026-04-19T00:00:00Z"},
    "updated_by": {"S": "seed-script"}
  }'
echo "  BACKUP-TARGETS (NFS/S3 gateway)"

# Load balancer health check sources
aws dynamodb put-item \
  --table-name "$TABLE" \
  --region "$REGION" \
  --item '{
    "name": {"S": "LB-HEALTHCHECKS"},
    "addresses": {"L": [
      {"S": "10.0.20.0/24"},
      {"S": "10.0.30.0/24"}
    ]},
    "updated_at": {"S": "2026-04-19T00:00:00Z"},
    "updated_by": {"S": "seed-script"}
  }'
echo "  LB-HEALTHCHECKS (load balancer probes)"

echo ""
echo "Seeded 10 service definitions."

# Verify
echo ""
echo "Table contents:"
aws dynamodb scan --table-name "$TABLE" --region "$REGION" \
  --query 'Items[].{name:name.S,addresses:addresses.L[*].S}' \
  --output table
