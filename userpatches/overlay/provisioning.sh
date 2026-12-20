#!/usr/bin/env bash
#
# SDK provisioning: code-server, its extensions and the build host deps.
# armbian-sdk-provision.service runs it as root at boot until it succeeds
# (/provisioned). Not in the live session of the ISO: Docker cannot run on
# its overlay root. Install to disk first.
#
# customize-image.sh has already cloned the repos into code-server's
# workspace at /armbian/code-server/config/workspace/.
#
set -euo pipefail

# The first login creates the user: wait for it to finish.
while [[ -f /root/.not_logged_in_yet ]] || ! USER_NAME=$(id -nu 1000 2> /dev/null); do
    sleep 10
done
USER_HOME=$(getent passwd "${USER_NAME}" | cut -d: -f6)
echo "provisioning for ${USER_NAME}"

# A retry after a failure: the container can exist already.
armbian-config --api module_code-server status ||
    armbian-config --api module_code-server install
# status also counts a stopped container.
[[ "$(docker inspect -f '{{.State.Running}}' code-server 2> /dev/null)" == true ]] ||
    docker start code-server

# Add the Python and Claude Code extensions. The container has no npm:
# the Claude Code extension brings its own CLI. code-server is not on the
# PATH of docker exec.
code_server=/app/code-server/bin/code-server
for _ in $(seq 150); do
    docker exec code-server test -x "${code_server}" && break
    sleep 2
done
for ext in ms-python.python anthropic.claude-code; do
    docker exec -u abc code-server "${code_server}" --install-extension "${ext}"
done

# Root runs the checkout only while root owns it: before the handover
# below. A retry after the handover skips it, it ran already.
workspace=/armbian/code-server/config/workspace
if [[ "$(stat -c %u "${workspace}/build")" == 0 ]]; then
    ( cd "${workspace}/build" && ./compile.sh requirements )
fi

chown -R "${USER_NAME}:" /armbian/code-server/config

# Keep an entry of the user at ~/workspace.
link="${USER_HOME}/workspace"
if [[ -L "${link}" && "$(readlink "${link}")" == "${workspace}" ]]; then
    :
elif [[ -e "${link}" || -L "${link}" ]]; then
    echo "provisioning: ${link} exists, not replaced. The workspace is ${workspace}." >&2
else
    ln -s "${workspace}" "${link}"
    chown -h "${USER_NAME}:" "${link}"
fi

date -u -Iseconds > /provisioned
echo "provisioning done"
