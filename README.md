# pulse-api

[![Release](https://github.com/tasbirul/pulse-api/actions/workflows/release.yml/badge.svg)](https://github.com/tasbirul/pulse-api/actions/workflows/release.yml)

A small Node.js service, taken from source code to a tested, scanned, deployed and monitored
state on AWS. The service is deliberately simple. The work is in everything around it.

## Highlights

- **Gated pipeline:** lint, tests with a 90% coverage gate, image build and Trivy scan before anything is published.
- **No stored cloud keys and no SSH:** GitHub Actions signs in with OIDC and deploys through SSM.
- **Safe releases:** each new image is tested before the switch, and rolled back if it is unhealthy.
- **Infrastructure as code:** Terraform for the registry, IAM, servers and logs, with remote locked state.
- **Observability:** Prometheus, Grafana, Loki, Alloy, Node Exporter and cAdvisor, with dashboards and alerts as files.
- **Kubernetes:** a rolling update and rollback under traffic, 587 requests with no failures.

## Contents

- [Architecture](#architecture)
- [Technology](#technology)
- [API](#api)
- [Getting started](#getting-started)
- [AWS deployment](#aws-deployment)
- [CI/CD pipeline](#cicd-pipeline)
- [Deployment and rollback strategy](#deployment-and-rollback-strategy)
- [Observability](#observability)
- [Kubernetes rolling update](#kubernetes-rolling-update)
- [Security considerations](#security-considerations)
- [Required secrets and variables](#required-secrets-and-variables)
- [Design decisions](#design-decisions)
- [Monthly AWS cost estimate](#monthly-aws-cost-estimate)
- [Changes for EKS](#changes-for-eks)
- [What I would improve with more time](#what-i-would-improve-with-more-time)

## Architecture

![pulse-api production architecture on AWS: delivery, live traffic, monitoring and operator access](docs/evidence/architecture.svg)

Alloy sends to the monitoring server over private IP addresses.

<details>
<summary>The same architecture as a text diagram</summary>

```mermaid
flowchart TB
  dev[Developer] -->|pull request, merge| gh[GitHub Actions]
  users[Users]
  me[Operator]

  subgraph aws[AWS, ap-southeast-2]
    ecr[(Amazon ECR)]
    subgraph a[App server t4g.micro]
      app[pulse-api container]
      ne[Node Exporter]
      ca[cAdvisor]
      alloy[Grafana Alloy]
    end
    cw[(CloudWatch Logs)]
    subgraph m[Monitoring t4g.small]
      prom[Prometheus]
      loki[Loki]
      graf[Grafana]
    end
  end

  gh -->|OIDC, push image| ecr
  gh -->|SSM Run Command| app
  ecr -->|pull| app
  users -->|HTTP 8080| app
  app -->|logs| cw
  alloy -->|scrapes| app
  alloy -->|scrapes| ne
  alloy -->|scrapes| ca
  alloy -->|metrics| prom
  alloy -->|logs| loki
  graf -->|queries| prom
  graf -->|queries| loki
  me -->|SSM port forwarding| graf
```

</details>

## Technology

| Area | Used |
|---|---|
| Application | Node.js 26, Express 5, pino, `@prometheus-io/client` |
| Container | Docker multi-stage build on Alpine, Docker Compose |
| CI/CD | GitHub Actions, Trivy, hadolint, shellcheck |
| Cloud | AWS EC2 (Graviton), ECR, IAM, SSM, CloudWatch Logs, S3 |
| Infrastructure as code | Terraform 1.17 |
| Orchestration | Kubernetes on minikube |
| Observability | Prometheus, Grafana, Loki, Grafana Alloy, Node Exporter, cAdvisor |

### Repository layout

```text
app/                    service source and tests
.github/workflows/      pull request checks, release and deploy
infra/bootstrap/        state bucket, image repository, GitHub role
infra/app/              servers, security groups, roles, logs
k8s/                    Kubernetes manifests
monitoring/             Prometheus, Loki, Alloy and Grafana settings
scripts/                deploy scripts and the health check
docs/evidence/          logs and screenshots from real runs
```

## API

| Endpoint | Returns |
|---|---|
| `GET /` | `{"message":"Hello from DevOps Task!","status":"running","version":"1.0.0"}` |
| `GET /health` | `{"status":"ok"}`; used for liveness and readiness |
| `GET /metrics` | request count, error count and a latency histogram |
| `GET /debug/error` | a deliberate 500, only when `ENABLE_DEBUG_ROUTES=true` (off by default) |

Settings come from environment variables, [listed below](#settings-that-are-not-secret). Logs are
JSON on stdout. On `SIGTERM` the service finishes open requests, then exits.

## Getting started

Requirements: Docker. The tests also need Node.js 26 (see `.nvmrc`), and the Kubernetes steps need
minikube, kubectl and openssl.

### Run the service

```sh
docker compose up --build -d        # the app on http://localhost:8080
curl http://localhost:8080/health
```

### Run it with monitoring

```sh
cp .env.example .env                # then set your own Grafana password
docker compose -f docker-compose.yml -f docker-compose.monitoring.yml up --build -d
```

Grafana is on http://localhost:3000. Prometheus, Loki, Alloy, Node Exporter and cAdvisor
publish no ports. Prometheus and Loki keep 7 days of data.

### Tests

```sh
cd app
npm ci
npm run lint
npm test          # fails below 90% line coverage
```

### Container image

```sh
docker build -t pulse-api:local .
docker run --rm -p 8080:8080 pulse-api:local
```

Image size, built on 31 December 2026:

| Platform | On disk | Compressed |
|---|---|---|
| linux/arm64 | 275 MB | 71 MB |
| linux/amd64 | 269 MB | 66 MB |

### Kubernetes (minikube)

```sh
minikube start
minikube addons enable ingress
minikube addons enable metrics-server

# Build the image and copy it into the cluster, so no registry login is needed.
docker build -t pulse-api:local .
minikube image load pulse-api:local

# The namespace first, then the certificate Secret, which is never committed.
kubectl apply -f k8s/namespace.yml
openssl req -x509 -newkey rsa:2048 -nodes -days 30 -subj /CN=pulse-api.local \
  -addext subjectAltName=DNS:pulse-api.local -keyout /tmp/tls.key -out /tmp/tls.crt
kubectl -n pulse-api create secret tls pulse-api-tls --cert=/tmp/tls.crt --key=/tmp/tls.key
rm /tmp/tls.key /tmp/tls.crt

kubectl apply -f k8s/
kubectl -n pulse-api rollout status deployment/pulse-api
```

With Docker Desktop, reach the Ingress through a port-forward, and leave it running:

```sh
kubectl -n ingress-nginx port-forward service/ingress-nginx-controller 8443:443
curl -k --resolve pulse-api.local:8443:127.0.0.1 https://pulse-api.local:8443/
```

`-k` is needed because the certificate is self-signed.

### Health script

`scripts/system_health.sh` reports CPU, memory, every mounted filesystem, load average and the
5 processes using the most memory. It needs Linux.

```sh
scripts/system_health.sh              # everything; also --cpu, --mem, --disk, --json, --help
docker run --rm -v "$PWD/scripts:/s:ro" ubuntu:26.04 /s/system_health.sh    # from macOS
```

| Exit code | Meaning |
|---|---|
| 0 | healthy |
| 1 | warning: CPU, memory or a disk at 80%, or 5-minute load at 100% of the cores |
| 2 | critical: 90%, or load at 200% |
| 3 | the script itself failed, so it is not mistaken for a warning |

To run it every 5 minutes with systemd, on a Linux host:

```sh
sudo install -m 755 scripts/system_health.sh /usr/local/bin/
sudo install -m 644 scripts/systemd/system-health.* /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now system-health.timer
journalctl -u system-health.service      # the reports
```

One line per run goes to `/var/log/system-health/system_health.log`. The script rotates it at
1 MB and keeps 5 old files. A critical result leaves the unit failed, so `systemctl --failed`
shows it.

[Test results](docs/evidence/health-script.log). It has been tested in a container, not installed
on the EC2 servers.

## AWS deployment

### Infrastructure

`infra/bootstrap` (state bucket, image repository, GitHub role) is applied once. `infra/app`
creates the servers: `production` has an app server and a monitoring server, `staging` only
an app server. Neither has port 22 open.

**First time only, for a new AWS account and repository.** Set `github_subject_prefix` in
`infra/bootstrap/variables.tf` to your repository (the command to read it is in that file).
The state bucket does not exist yet, so start with local state:

```sh
cd infra/bootstrap
mv backend.tf backend.tf.off
terraform init && terraform apply
mv backend.tf.off backend.tf
cp backend.hcl.example backend.hcl   # put in the state_bucket output
terraform init -migrate-state -backend-config=backend.hcl
gh secret set AWS_ROLE_ARN --body "$(terraform output -raw github_actions_role_arn)"
```

Then create the servers:

```sh
cd infra/app
cp backend.hcl.example backend.hcl   # then put in your state bucket name
terraform init -reconfigure -backend-config=backend.hcl -backend-config=production.s3.tfbackend
terraform plan -var-file=production.tfvars
terraform apply -var-file=production.tfvars
```

A push to `main` then deploys the app. A Git tag such as `v1.0.0`, matching the version in
`app/package.json`, gives that commit's image a version tag without rebuilding it.

### Monitoring servers

Production uses two servers. Alloy, Node Exporter and cAdvisor run beside the app and send over
private IPs to Prometheus, Loki and Grafana on the monitoring server.

```sh
scripts/deploy-monitoring.sh        # the current commit, which must be pushed; needs AWS CLI and jq
```

It works through SSM. Each server downloads that commit from this public repository and takes its
settings from `docker-compose.monitoring.yml`, with the differences in
`monitoring/compose.server.yml` and `monitoring/compose.agents.yml`. Merging to `main` deploys
only the app, so run the script again after changing anything under `monitoring/`.

Grafana has no public port. Open it through SSM, then go to http://localhost:3001. This needs the
AWS Session Manager plugin.

```sh
MONITORING_ID=$(aws ec2 describe-instances --region ap-southeast-2 \
  --filters Name=tag:Project,Values=pulse-api Name=tag:Role,Values=monitoring Name=instance-state-name,Values=running \
  --query 'Reservations[0].Instances[0].InstanceId' --output text)

# Leave this running, then open http://localhost:3001
aws ssm start-session --region ap-southeast-2 --target "$MONITORING_ID" \
  --document-name AWS-StartPortForwardingSession \
  --parameters portNumber=3000,localPortNumber=3001

# In another terminal, set MONITORING_ID again and open a shell on the server.
# The user is admin; the password was generated there.
aws ssm start-session --region ap-southeast-2 --target "$MONITORING_ID"
sudo cat /opt/pulse-api/.env
```

Prometheus (9090) and Loki (3100) have no login. Their only protection is the security group,
which lets in the app server alone, and the traffic between the servers is not encrypted.

[Results from the live servers](docs/evidence/monitoring-on-ec2.log).

## CI/CD pipeline

| Trigger | What runs |
|---|---|
| Pull request | ESLint, unit tests with coverage, hadolint, shellcheck, the health script, checks of the Compose, Prometheus and Terraform files, image build, Trivy. A CRITICAL finding fails the run |
| Push to `main` | the same checks, then build and push for `linux/amd64` and `linux/arm64` with layer caching, then deploy |
| Git tag `v*` | the same checks, then the version tag is added to that commit's image |

Images are tagged with the commit SHA, and tags cannot be overwritten. Re-running the workflow on
the same commit skips the build. Every action is pinned to a full commit SHA.

## Deployment and rollback strategy

A push to `main` runs the checks, publishes the image and then deploys it to the app server
through SSM. No SSH is used. `scripts/deploy.sh` runs on the server:

1. It starts the new image as a test container on port 8081, reachable only from the server,
   and checks `/health`. If this fails, the running app is not touched.
2. It replaces the container on port 8080 and checks `/health` again.
3. If that check fails, it starts the previous image again and the workflow run fails.

One deployment runs at a time. There is one server and one port, so each switch causes a
short outage. Removing it would need a reverse proxy or a second server behind a load balancer.

To redeploy an older image, run the Release workflow by hand and give its tag. The
`rollback_drill` option marks a healthy release as failed, to show that the rollback works.

Evidence from the live server, on 31 December 2026:

- [first deployment](docs/evidence/deploy-success.log)
- [rollback drill](docs/evidence/rollback-drill.log) (a simulated failure)
- [requests during the drill](docs/evidence/rollback-drill-polls.log): 2 of 121 failed, one at each
  of the two container switches
- [app log showing each stop and start](docs/evidence/app-log-during-drill.log)
- [container state afterwards](docs/evidence/server-after-rollback.log)

## Observability

### Dashboards

Three dashboards are loaded from `monitoring/grafana/dashboards/`. To change one, edit its file;
changes made in the browser cannot be saved.

The screenshots show the local stack on Docker Desktop on 31 December 2026, not production.
The errors in them were caused on purpose, using the debug route.

**Application**: traffic, errors, latency and the app's logs.

![Application dashboard](docs/evidence/dashboard-application.png)

**Host**: CPU, memory, load, disk and network, from Node Exporter.

![Host dashboard](docs/evidence/dashboard-host.png)

**Containers**: per-container CPU, memory, restarts and network, from cAdvisor.

![Containers dashboard](docs/evidence/dashboard-containers.png)

### Alerts

The rules are in `monitoring/prometheus/rules/alerts.yml`, each with the reason for its threshold
and duration.

| Alert | Fires when | For |
|---|---|---|
| `AppDown` | the app cannot be scraped | 1 min |
| `TelemetryMissing` | no metrics arrive from the app server | 5 min |
| `HighErrorRate` | more than 5% of requests return 5xx, with some traffic | 5 min |
| `HighLatency` | p95 latency is above 500 ms | 10 min |
| `HostMemoryHigh` | memory use is above 85% | 10 min |
| `DiskFilling` | a disk is more than 85% full | 15 min |
| `ContainerRestarting` | more than 2 restarts in 15 minutes | at once |

They show in Grafana under Alerting. Nothing sends notifications.

Test the rules with made-up data (CI does this too):

```sh
docker run --rm -v "$PWD/monitoring/prometheus:/etc/prometheus:ro" --entrypoint promtool \
  prom/prometheus:v3.17.0 test rules /etc/prometheus/tests/alerts_test.yml
```

### Error-spike walkthrough

Run on the local stack on 31 December 2026. Times are UTC, from
[the timeline](docs/evidence/error-spike-timeline.log).

**Cause it.** Start the app with the debug route, then call it repeatedly while normal traffic runs:

```sh
ENABLE_DEBUG_ROUTES=true docker compose -f docker-compose.yml -f docker-compose.monitoring.yml up -d app
while true; do curl -s -o /dev/null localhost:8080/debug/error; sleep 0.5; done   # Ctrl-C to stop
```

| Time | What happened |
|---|---|
| 05:35:59 | normal traffic starts, about 8 requests a second |
| 05:38:59 | error spike starts, about 2 failing requests a second |
| 05:40:00 | `HighErrorRate` is pending: the 5-minute error rate has passed 5% |
| 05:45:05 | `HighErrorRate` is firing |
| 05:45:50 | spike stopped |
| 05:50:05 | `HighErrorRate` clears, once the errors leave the 5-minute window |

**1. Notice.** The alert fires. On the Application dashboard the error panel is red at about 21%.

**2. Narrow down.** "Requests per second by route" shows the errors come from one route,
`/debug/error`. Latency is unchanged and the app stays up, so this is not an overload.

**3. Find the cause.** In the logs panel below, set "log level" to error. Each failure has a line
with the message `Deliberate error from /debug/error` and a stack trace.

**4. Fix and confirm.** Stop the cause and watch the error percentage fall. Then turn the debug
route off again with `docker compose -f docker-compose.yml -f docker-compose.monitoring.yml up -d app`.

![Application dashboard during the spike](docs/evidence/error-spike-dashboard.png)

![Alert states over the whole run](docs/evidence/error-spike-alert-states.png)

The same run also stopped the app. `AppDown` fired 71 seconds later and cleared 11 seconds after
the app was started again.

**What this shows about speed:** the error alert took 6 minutes to fire. That is the price of
ignoring short bursts: a rate over 5 minutes, then 5 minutes of waiting.

### cAdvisor and Node Exporter mounts and privileges

Neither runs with `privileged`.

| Container | Mount or flag | Why | Risk |
|---|---|---|---|
| Node Exporter | `/proc`, `/sys`, `/` read-only | host CPU, memory and filesystem figures | can read any file on the host |
| Node Exporter | `/proc/1/net` and `--no-collector.netdev.netlink` | host network figures, not the container's | |
| cAdvisor | `/`, `/sys`, `/var/lib/docker`, `/dev/disk` read-only | per-container resource use | can read any file on the host |
| cAdvisor | `docker.sock`, `containerd.sock` | container names; Docker 29 keeps images in containerd | **root-level control of the host** |
| Alloy | `docker.sock` | finds containers and reads their logs | **root-level control of the host** |

Mounting a socket read-only does not limit what can be asked through it. These three images are
pinned, sit on a network with no route outside, and publish no ports.

## Kubernetes rolling update

The Deployment in `k8s/` runs 2 replicas with `maxUnavailable: 0`, so an old pod is removed only
after its replacement is ready. A 5-second `preStop` pause gives the Ingress time to stop sending
to a pod before the app gets SIGTERM.

```sh
kubectl -n pulse-api set image deployment/pulse-api app=pulse-api:<new tag>
kubectl -n pulse-api rollout status deployment/pulse-api
kubectl -n pulse-api rollout undo deployment/pulse-api      # go back
```

Run on minikube on 1 January 2027, updating from version 1.0.0 to 1.0.1 and then undoing it, with
requests going through the Ingress the whole time:
**587 requests, all answered with 200** (362 by 1.0.0, 225 by 1.0.1).
[Full output](docs/evidence/k8s-rolling-update.log). The 1.0.1 image was built only for this test,
with nothing changed but the version number.

<details>
<summary>Output, with the repeated "Waiting" lines and the revision history left out</summary>

```text
== 04:43:10 rolling update to version 1.0.1
$ kubectl -n pulse-api set image deployment/pulse-api app=pulse-api:local-v2
deployment.apps/pulse-api image updated
$ kubectl -n pulse-api rollout status deployment/pulse-api --timeout=120s
deployment "pulse-api" successfully rolled out
$ kubectl -n pulse-api get pods
NAME                         READY   STATUS    RESTARTS   AGE
pulse-api-56b5bf657d-7wk6f   1/1     Running   0          28s
pulse-api-56b5bf657d-wq6t5   1/1     Running   0          21s

== 04:43:38 rollback
$ kubectl -n pulse-api rollout undo deployment/pulse-api
deployment.apps/pulse-api rolled back
$ kubectl -n pulse-api rollout status deployment/pulse-api --timeout=120s
deployment "pulse-api" successfully rolled out
$ kubectl -n pulse-api get pods
NAME                        READY   STATUS    RESTARTS   AGE
pulse-api-f5bfcdd49-5ns7n   1/1     Running   0          21s
pulse-api-f5bfcdd49-mw5zq   1/1     Running   0          27s

== Requests during both rollouts
status 200, version 1.0.0: 362
status 200, version 1.0.1: 225
total 587
```

</details>

The HorizontalPodAutoscaler adds pods (2 to 5) when average CPU passes 70% of the request. Under
load it went from 2 to 4 pods: [output](docs/evidence/k8s-hpa.log).

Each pod runs as a non-root user with a read-only filesystem, no Linux capabilities and no
Kubernetes API token.

## Security considerations

### In place

- No AWS keys in GitHub. The role can be assumed only from `main` or a `v*` tag of this repository.
- The GitHub role can push to one image repository and run commands on the production app server only.
- The app server's role can pull that image, write to its log group and be managed by SSM.
- No port 22. Instance metadata requires a token, and disks and Terraform state are encrypted.
- The container runs as a non-root user, read-only, with no Linux capabilities.
- Actions are pinned to commit SHAs. Trivy blocks CRITICAL findings and also looks for secrets.
- `main` only accepts pull requests whose checks pass.
- No secrets or account IDs are committed. The Grafana password is made on the server.

### Open risks

- The app is plain HTTP, open to the internet on port 8080.
- **`/metrics` is public too**, on the same port. It shows traffic figures and runtime versions.
- Anyone who can merge to `main` can run code on the app server: the deploy sends a shell script
  that runs as root.
- Alloy and cAdvisor hold the Docker socket, which is root-level control of the host.
- Prometheus and Loki have no login, and traffic between the servers is not encrypted.
- Trivy scans the amd64 image only. The arm64 image that production runs is not scanned in CI.

## Required secrets and variables

### Secrets

None is stored in Git.

| Name | Where it lives | Used by | How to set it |
|---|---|---|---|
| `AWS_ROLE_ARN` | GitHub Actions secret | release workflow | `terraform -chdir=infra/bootstrap output -raw github_actions_role_arn` |
| `GRAFANA_ADMIN_USER`, `GRAFANA_ADMIN_PASSWORD` | `.env` on your machine | local monitoring stack | copy `.env.example` to `.env` |
| the same two | `/opt/pulse-api/.env` on the monitoring server | Grafana in production | generated by `deploy-monitoring.sh` on first run |
| `pulse-api-tls` | Kubernetes Secret | Ingress | created by command, see [Kubernetes](#kubernetes-minikube) |

### Settings that are not secret

| Name | Default | Used by |
|---|---|---|
| `PORT` | 8080 | app |
| `LOG_LEVEL` | `info` | app |
| `APP_ENV` | `development`; Compose sets `local` | app, and the `env` label in monitoring |
| `ENABLE_DEBUG_ROUTES` | `false` | app; turns on `/debug/error` |
| `bucket`, `region` in `backend.hcl` | none; copy the `.example` file | Terraform state, both stacks |

The AWS region and image repository name are set in the release workflow. It needs no GitHub
repository variables.

## Design decisions

| Decision | Why | What it costs |
|---|---|---|
| Node.js, Express, `@prometheus-io/client`, pino | small and well known; the metrics library replaces the deprecated `prom-client` | |
| Multi-stage Alpine image, pinned by digest | small, and every build starts from the same bytes | updates must be made by hand |
| npm removed from the final image | the app never runs it, and its bundled packages had vulnerabilities | no npm inside the container |
| Immutable ECR tags, one per commit | a tag always means the same image, so rollback is exact | a re-run must skip the push |
| amd64 and arm64 images | the servers are ARM (cheaper), most laptops and CI runners are not | a slower build |
| GitHub OIDC and SSM, no SSH | no stored AWS keys, no open port 22 | debugging needs AWS access |
| One app server, test on a spare port then switch | cheap and easy to follow | about a second of downtime per deploy |
| Monitoring on its own server | it keeps working when the app server fails, and does not take its memory | a second server to pay for |
| Alloy pushes to the monitoring server | only the monitoring server accepts connections | a silent agent looks like nothing at all, hence the `TelemetryMissing` alert |
| Bootstrap stack separate from servers | destroying the servers keeps the images and the state | two Terraform stacks |
| Prometheus rule files for alerts | versioned and testable in CI | no notifications yet |
| minikube with a locally loaded image | the cluster needs no registry login | not the same bytes as in ECR |

Staging is defined in `staging.tfvars` with its own state key, but has not been applied.

## Monthly AWS cost estimate

On-demand list prices for Sydney, from the AWS Price List API on 1 January 2027, for 730 hours,
in USD and before tax. This is an estimate, not a bill.

| Item | Calculation | Per month |
|---|---|---|
| App server `t4g.micro` | 730 h × 0.0106 | 7.74 |
| Monitoring server `t4g.small` | 730 h × 0.0212 | 15.48 |
| Disks (gp3) | 30 GB × 0.096 | 2.88 |
| Public IPv4 addresses | 2 × 730 h × 0.005 | 7.30 |
| ECR storage | under 1.9 GB × 0.10 | 0.19 |
| CloudWatch logs and S3 state | a few MB at this traffic | under 0.10 |
| **Total** | | **about 33.60** |

Staging, if applied and left running, would add about 12. To save money: stop the servers when
they are not needed (disks are still charged), or remove the monitoring server's public address
by using private endpoints, which cost more than they save at this size.

## Changes for EKS

- **Image:** pull from ECR by commit tag instead of `pulse-api:local`, using the node role.
- **Entry point:** the AWS Load Balancer Controller with an ACM certificate, instead of the minikube
  ingress add-on and a self-signed Secret. The community `ingress-nginx` project is being retired,
  so I would not carry it into a new cluster.
- **Availability:** nodes in at least two zones, topology spread constraints and a PodDisruptionBudget.
- **Scaling:** install metrics-server; add Karpenter or Cluster Autoscaler for nodes.
- **Secrets and permissions:** External Secrets with Secrets Manager, and EKS Pod Identity if a pod
  ever needs AWS access.
- **Delivery:** replace the SSM step with Helm or Argo CD, and drop `replicas` from the Deployment so
  applying it does not undo the autoscaler.
- **Monitoring:** Node Exporter, cAdvisor (built into the kubelet) and Alloy run as DaemonSets, for
  example from the kube-prometheus-stack chart.
- **Cost:** the EKS control plane alone is about USD 73 a month, more than twice this whole setup.

## What I would improve with more time

1. Put the app behind HTTPS with a load balancer, and stop serving `/metrics` to the internet.
2. Send alerts somewhere, with Alertmanager or Grafana contact points.
3. Deploy without the short outage, with a second server or a reverse proxy.
4. Monitor the monitoring server, and back up its data. Today nothing watches it.
5. Deploy monitoring from CI instead of a script on a laptop, and install the health script
   on the servers.
6. Scan the arm64 image and sign images.
7. Apply staging and promote the same image from staging to production.
