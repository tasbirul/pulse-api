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

### App with Docker Compose

```sh
docker compose up --build -d        # the app on http://localhost:8080
```

### App with monitoring

```sh
cp .env.example .env                # then set your own Grafana password
docker compose -f docker-compose.yml -f docker-compose.monitoring.yml up --build -d
```

Grafana is on http://localhost:3000. Prometheus, Loki, Alloy, Node Exporter and cAdvisor
publish no ports. Prometheus and Loki keep 7 days of data.

Run steps for Kubernetes and the health script are not done yet.

## Architecture

Not done yet.

## Design decisions

Not done yet.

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

## Security considerations

Not done yet.

## Required secrets and variables

| Name | Type | Used by | Value |
|---|---|---|---|
| `AWS_ROLE_ARN` | GitHub Actions secret | release workflow | `terraform -chdir=infra/bootstrap output -raw github_actions_role_arn` |

The region and repository name are not secret and are set in the workflow.

## Monitoring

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

### Error-spike walkthrough

Not done yet.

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

Not done yet.

## Changes for EKS

Not done yet.

## Monthly AWS cost estimate

Not done yet.

## What I would improve with more time

Not done yet.

## Use of AI

Not done yet.
