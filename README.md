# pulse-api

A small Node.js service taken from source code to a tested, scanned, deployed and monitored state.

This README is filled in as each part is built. A section marked "Not done yet" has nothing to show.

## Run steps

### Container image

```sh
docker build -t pulse-api:local .
docker run --rm -p 8080:8080 pulse-api:local
curl http://localhost:8080/health
```

Image size, built on 31 December 2026:

| Platform | On disk | Compressed |
|---|---|---|
| linux/arm64 | 275 MB | 71 MB |
| linux/amd64 | 269 MB | 66 MB |

### AWS infrastructure

`infra/bootstrap` (state bucket, image repository, GitHub role) is applied once. `infra/app`
creates the servers: `production` has an app server and a monitoring server, `staging` only
an app server. Neither has port 22 open.

```sh
cd infra/app
cp backend.hcl.example backend.hcl   # then put in your state bucket name
terraform init -reconfigure -backend-config=backend.hcl -backend-config=production.s3.tfbackend
terraform plan -var-file=production.tfvars
terraform apply -var-file=production.tfvars
```

Run steps for Compose, deployment, Kubernetes, monitoring and the health script are not done yet.

## Architecture

Not done yet.

## Design decisions

Not done yet.

## Deployment and rollback strategy

Not done yet.

## Security considerations

Not done yet.

## Required secrets and variables

| Name | Type | Used by | Value |
|---|---|---|---|
| `AWS_ROLE_ARN` | GitHub Actions secret | release workflow | `terraform -chdir=infra/bootstrap output -raw github_actions_role_arn` |

The region and repository name are not secret and are set in the workflow.

## Monitoring

### Dashboards

Not done yet.

### Error-spike walkthrough

Not done yet.

### cAdvisor and Node Exporter mounts and privileges

Not done yet.

## Kubernetes rolling update

Not done yet.

## Changes for EKS

Not done yet.

## Monthly AWS cost estimate

Not done yet.

## What I would improve with more time

Not done yet.

## Use of AI

Not done yet.
