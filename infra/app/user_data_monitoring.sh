#!/bin/bash
# First boot of the monitoring server. The log is in /var/log/cloud-init-output.log.
set -euo pipefail

export DEBIAN_FRONTEND=noninteractive

apt-get -o DPkg::Lock::Timeout=300 update
apt-get -o DPkg::Lock::Timeout=300 install -y docker.io docker-compose-v2

systemctl enable --now docker
