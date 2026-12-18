#!/bin/bash
# EC2 user data for a fresh Debian instance: install the Session Manager
# agent at first boot so the first shell needs no open inbound port. Paste
# into Advanced details → User data at launch. It holds no secrets; run
# bootstrap.sh from a Session Manager shell afterwards.
set -euo pipefail
arch=$(dpkg --print-architecture)
curl -fsSL --proto '=https' -o /tmp/amazon-ssm-agent.deb \
	"https://s3.amazonaws.com/ec2-downloads-windows/SSMAgent/latest/debian_${arch}/amazon-ssm-agent.deb"
dpkg -i /tmp/amazon-ssm-agent.deb
rm -f /tmp/amazon-ssm-agent.deb
systemctl enable --now amazon-ssm-agent
