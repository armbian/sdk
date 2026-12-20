#!/usr/bin/env bash
#
# Armbian build hook — runs inside the rootfs chroot at image build time,
# after packages are installed and before the image is packaged.
# Use this file to pre-install packages, drop configs into place, stage
# first-boot services, etc.
#
# `userpatches/overlay/` is bind-mounted read-only at `/tmp/overlay/`
# inside the chroot.
#
set -euo pipefail

apt-get update
apt-get install -y --no-install-recommends git tig nodejs npm
# Provisioning runs as a service on the installed system, not at the first
# login: the live ISO session cannot run Docker. Not /root/provisioning.sh:
# armbian-firstlogin would run it in the live session.
install -m 0755 /tmp/overlay/provisioning.sh /usr/local/sbin/armbian-sdk-provision
install -m 0644 /tmp/overlay/armbian-sdk-provision.service /etc/systemd/system/
systemctl enable armbian-sdk-provision.service

# Pre-install the Claude Code CLI host-side so `claude` is on the
# user's PATH from a plain SSH session too. (armbian-sdk-provision
# also installs it inside the code-server container so it shows up in
# the IDE's integrated terminal — that's a separate npm install.)
npm install -g @anthropic-ai/claude-code

# Clone a small set of armbian-org repos directly into code-server's
# workspace so they appear at /config/workspace/<repo> in the IDE.
# Shallow clones keep the image small: run `git fetch --unshallow` for
# the full history. The heavier repos (firmware, armbian.github.io,
# sdk, docker-armbian-build) are left for the user to clone on demand
# to keep the image under GitHub's 2 GiB per-asset release cap.
# code-server itself is installed at first boot (armbian-sdk-provision) since
# the Docker daemon does not run inside the build chroot.
REPOS=(
    build
)
WORKSPACE=/armbian/code-server/config/workspace
mkdir -p "$WORKSPACE"
for repo in "${REPOS[@]}"; do
    git clone --depth 1 "https://github.com/armbian/${repo}.git" "${WORKSPACE}/${repo}"
done

# Build host deps install at first boot (armbian-sdk-provision), not here:
# they make the image too large, and the qemu packages break the
# framework's qemu cleanup on emulated builds.
apt-get clean
