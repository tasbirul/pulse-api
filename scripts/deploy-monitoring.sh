#!/bin/bash
# Start or update monitoring on the two production servers, through SSM.
# Each server downloads this repository from GitHub at one exact commit.
#
# Usage: scripts/deploy-monitoring.sh [COMMIT]    (default: the current commit)
# The commit must already be pushed. Needs the AWS CLI and jq.
set -euo pipefail

export AWS_REGION=${AWS_REGION:-ap-southeast-2}
REPO=${REPO:-tasbirul/pulse-api}
COMMIT=$(git rev-parse --verify "${1:-HEAD}^{commit}")

# server ROLE FIELD: one field of the running production server with that role.
server() {
    aws ec2 describe-instances \
        --filters Name=tag:Project,Values=pulse-api Name=tag:Environment,Values=production \
        "Name=tag:Role,Values=$1" Name=instance-state-name,Values=running \
        --query "Reservations[0].Instances[0].$2" --output text
}

# run_on INSTANCE_ID SCRIPT: run a bash script on the server and show its output.
run_on() {
    local id status=Pending encoded
    encoded=$(printf '%s' "$2" | base64 | tr -d '\n')
    id=$(aws ssm send-command --instance-ids "$1" --document-name AWS-RunShellScript \
        --parameters "$(jq -nc --arg c "echo $encoded | base64 -d | bash" '{commands: [$c]}')" \
        --query Command.CommandId --output text)

    for _ in $(seq 120); do
        sleep 5
        status=$(aws ssm get-command-invocation --command-id "$id" --instance-id "$1" \
            --query Status --output text 2>/dev/null || echo Pending)
        case "$status" in Success | Failed | Cancelled | TimedOut) break ;; esac
    done

    # Account IDs are masked, so the output is safe to save.
    aws ssm get-command-invocation --command-id "$id" --instance-id "$1" \
        --query '[StandardOutputContent, StandardErrorContent]' --output text |
        sed -E 's/[0-9]{12}/<account>/g'
    [ "$status" = Success ] || {
        echo "FAILED on the server: $status" >&2
        return 1
    }
}

# The first part of both remote scripts: fetch the code.
fetch="set -euo pipefail
mkdir -p /opt/pulse-api && cd /opt/pulse-api
rm -rf src && mkdir src
curl -fsSL https://github.com/$REPO/archive/$COMMIT.tar.gz | tar -xz -C src --strip-components=1"

monitoring_id=$(server monitoring InstanceId)
monitoring_ip=$(server monitoring PrivateIpAddress)
app_id=$(server app InstanceId)

# Single quotes on purpose: these lines are expanded on the server, not here.
# shellcheck disable=SC2016
{
echo "=== monitoring server: Prometheus, Loki, Grafana (commit ${COMMIT:0:7})"
run_on "$monitoring_id" "$fetch"'
# The Grafana password is made here, once, and never leaves this server.
if [ ! -f .env ]; then
    (umask 077 && printf "GRAFANA_ADMIN_USER=admin\nGRAFANA_ADMIN_PASSWORD=%s\n" "$(openssl rand -hex 16)" >.env)
fi
compose() { docker compose --env-file .env -f src/monitoring/compose.server.yml "$@"; }
# Recreate, because the config files are new even when the Compose file is not.
compose up -d --force-recreate --quiet-pull --wait --wait-timeout 300 2>&1
compose ps --format "table {{.Service}}\t{{.Status}}"
free -m'
}

# Single quotes on purpose: these lines are expanded on the server, not here.
# shellcheck disable=SC2016
{
echo "=== app server: Alloy, Node Exporter, cAdvisor"
run_on "$app_id" "$fetch
export MONITORING_IP=$monitoring_ip"'
# The agents read the Compose file of all six services, which wants these set.
export GRAFANA_ADMIN_USER=unused GRAFANA_ADMIN_PASSWORD=unused
compose() { docker compose -f src/monitoring/compose.agents.yml "$@"; }
available() { awk "/MemAvailable/ {print int(\$2 / 1024)}" /proc/meminfo; }
echo "memory available before: $(available) MB"
compose up -d --force-recreate --quiet-pull --wait --wait-timeout 300 2>&1
sleep 60
compose ps --format "table {{.Service}}\t{{.Status}}"
after=$(available)
echo "memory available after: $after MB"
# This server runs the live app, so give the memory back rather than risk it.
if [ "$after" -lt 100 ]; then
    compose down 2>&1
    echo "Under 100 MB was left, so the agents were stopped."
    exit 1
fi'
}
