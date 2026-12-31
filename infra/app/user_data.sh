#!/bin/bash
# First boot of the app server. The log is in /var/log/cloud-init-output.log.
set -euo pipefail

export DEBIAN_FRONTEND=noninteractive

# Ubuntu runs its own updates at boot, so wait for the package lock.
apt-get -o DPkg::Lock::Timeout=300 update
apt-get -o DPkg::Lock::Timeout=300 install -y docker.io amazon-ecr-credential-helper

# Let Docker sign in to ECR with the instance role. No password is stored.
install -d -m 700 /root/.docker
echo '{"credsStore":"ecr-login"}' > /root/.docker/config.json

systemctl enable --now docker
