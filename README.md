# Firewall E2E Infrastructure

AWS infrastructure and test suite for end-to-end validation of the firewall rendering pipeline.

This repo works alongside the [firewall policy repo](https://github.com/jkozina/openshift-firewalling), which contains the rendering pipeline, templates, and cluster configurations.

## Architecture

```
Policy Repo (openshift-firewalling)        This Repo (firewall-e2e-infra)
+-------------------------------+          +---------------------------+
| vars.yml -> render.py ->      |          | Terraform (DynamoDB, IAM) |
| clusters/*/output/            |          | Test pods (deploy/)       |
|   nftables-configmap.yaml  <--+-- ArgoCD | E2E tests (tests/)        |
|   nftables-daemonset.yaml     |   syncs  | CI workflow               |
+-------------------------------+          +---------------------------+
```

ArgoCD watches the policy repo's `clusters/<tenant>/<cluster>/output/` folder and syncs the ConfigMap + DaemonSet to EKS. This repo manages the test infrastructure and DynamoDB.

## Prerequisites

- AWS CLI v2 configured with credentials
- `eksctl` >= 0.200
- `kubectl` >= 1.31
- Terraform >= 1.9
- Python 3.12+

## Quick Start

```bash
# 1. Deploy DynamoDB table and IAM roles
cd terraform
terraform init && terraform apply
./seed.sh
cd ..

# 2. Create EKS cluster
eksctl create cluster \
  --name firewall-e2e \
  --region us-east-1 \
  --version 1.31 \
  --node-type t3.medium \
  --nodes 2 \
  --node-ami-family AmazonLinux2023 \
  --managed

# 3. Create namespace and deploy test pods
kubectl create namespace firewall-system
kubectl apply -f deploy/

# 4. Install ArgoCD
kubectl create namespace argocd
kubectl apply -n argocd -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml
kubectl -n argocd rollout status deployment argocd-server

# 5. Create ArgoCD applications
argocd app create firewall-rules \
  --repo https://github.com/jkozina/openshift-firewalling.git \
  --path clusters/lab/tenant-papa/output \
  --dest-server https://kubernetes.default.svc \
  --dest-namespace firewall-system \
  --sync-policy automated --self-heal

argocd app create firewall-e2e-tests \
  --repo https://github.com/jkozina/firewall-e2e-infra.git \
  --path deploy \
  --dest-server https://kubernetes.default.svc \
  --dest-namespace firewall-system \
  --sync-policy automated --self-heal

# 6. Run E2E tests
pip install boto3 pytest
python -m pytest tests/ -v
```

## Tearing Down

```bash
# Remove EKS (stops all compute costs)
eksctl delete cluster --name firewall-e2e --region us-east-1

# Remove DynamoDB + IAM (optional, near-zero cost when idle)
cd terraform && terraform destroy
```

## Cost

| Resource | Monthly Cost |
|----------|-------------|
| EKS control plane | ~$73 |
| 2x t3.medium nodes | ~$60 |
| DynamoDB (on-demand) | < $1 |
| NAT Gateway | ~$32 |
| **Total** | **~$166/mo** |

Shut down the EKS cluster when not testing to save ~$133/mo. DynamoDB persists at near-zero cost.
