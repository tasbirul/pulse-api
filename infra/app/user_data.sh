#!/bin/bash
# First boot of the app server. The log is in /var/log/cloud-init-output.log.
set -euo pipefail

export DEBIAN_FRONTEND=noninteractive

# Ubuntu runs its own updates at boot, so wait for the package lock.
apt-get -o DPkg::Lock::Timeout=300 update
apt-get -o DPkg::Lock::Timeout=300 install -y docker.io docker-compose-v2 amazon-ecr-credential-helper

# Ask the instance metadata service which account and region this is, so that
# the ECR registry address is not written in the code.
token=$(curl -fsS -X PUT http://169.254.169.254/latest/api/token \
    -H 'X-aws-ec2-metadata-token-ttl-seconds: 60')
identity=$(curl -fsS http://169.254.169.254/latest/dynamic/instance-identity/document \
    -H "X-aws-ec2-metadata-token: $token")
registry=$(python3 -c 'import json,sys; d=json.load(sys.stdin); print(d["accountId"] + ".dkr.ecr." + d["region"] + ".amazonaws.com")' <<<"$identity")

# Let Docker sign in to this one registry with the instance role. Public images
# are still pulled normally. No password is stored.
install -d -m 700 /root/.docker
printf '{"credHelpers":{"%s":"ecr-login"}}\n' "$registry" >/root/.docker/config.json

systemctl enable --now docker
