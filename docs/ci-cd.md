Overview

This repo includes a GitHub Actions workflow (.github/workflows/ci-cd.yml) that:
- runs frontend build & basic tests
- builds and pushes frontend/backend Docker images to ECR
- scans images with Trivy (CRITICAL/HIGH severity flagged)
- triggers Argo CD to sync the k8s manifests under /k8s

Required repository secrets (Settings → Secrets):
- AWS_ACCESS_KEY_ID, AWS_SECRET_ACCESS_KEY, AWS_REGION
- ECR_REGISTRY (e.g. 859235411343.dkr.ecr.eu-west-2.amazonaws.com)
- ARGOCD_SERVER (full URL, e.g. https://argocd.example.com)
- ARGOCD_TOKEN (API token for a service account)
- PUBLIC_URL (optional smoke-test url)

Argo CD setup (high level)
1) Install Argo CD into your cluster (example):
   kubectl create namespace argocd
   kubectl apply -n argocd -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml

2) Configure a service account / token (or use existing admin) and add ARGOCD_TOKEN to GitHub secrets.

3) Apply argocd manifests in infra/argocd:
   kubectl apply -n argocd -f infra/argocd/project.yaml
   kubectl apply -n argocd -f infra/argocd/pulsedesk-application.yaml

Notes & security
- The workflow requires AWS credentials with ECR push permissions. Use short-lived credentials or OIDC where possible.
- Prefer creating an Argo CD service account with minimal permissions that can only sync the specific Application.
- Consider adding CodeQL, Snyk, and IaC scanning (terraform validate, tflint) as additional jobs.

If you want, next actions I can do for you:
- implement OIDC-based ECR login in the workflow (no static AWS creds)
- produce the Argo CD ServiceAccount + RBAC that grants only sync rights for this app
- add terraform lint/scan jobs for infra
