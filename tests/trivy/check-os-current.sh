#!/usr/bin/env bash
# Check that the OS layer of a built image is fresh: no package in the image
# may still have a pending upgrade in the distro's security pocket
# (metanorma-docker#297: libssl3t64 CVE-2026-107494 stayed at 3.5.9-1~deb13u1
# although the Dockerfile runs apt-get upgrade).
#
# This catches a cached apt/apk upgrade layer: the Dockerfile step is
# unchanged, so the builder reuses the old layer and the packages lag behind.
# Trivy only fails on its CVE list and does not say the cause is a stale layer.
#
# Usage: check-os-current.sh <image>
# Exit:  0 nothing pending, 1 upgrades pending, 2 usage or Docker problem.
set -euo pipefail

IMAGE="${1:-}"

if [ -z "${IMAGE}" ]; then
  echo "Usage: $0 <image>" >&2
  exit 2
fi

docker info >/dev/null 2>&1 || {
  echo "ERROR: Docker daemon is not running; cannot inspect ${IMAGE}" >&2
  exit 2
}

echo "Checking OS packages are current in image: ${IMAGE}"

# Runs inside the image as root. Prints one pending package per line, and
# nothing when the image is current. Exit 3 means the OS is not supported.
# shellcheck disable=SC2016 # expanded inside the container, not here
inner='
set -eu
. /etc/os-release
case " ${ID:-} ${ID_LIKE:-} " in
  *" alpine "*)
    apk update -q >&2
    sim="$(apk upgrade --simulate --no-cache)"
    printf "%s\n" "${sim}" | grep "Upgrading" || true
    ;;
  *" debian "*)
    apt-get update -qq >&2
    sim="$(apt-get -s upgrade)"
    printf "%s\n" "${sim}" | grep "^Inst " || true
    ;;
  *)
    echo "unsupported OS: ${ID:-unknown}" >&2
    exit 3
    ;;
esac
'

set +e
pending="$(docker run --rm -u 0 --entrypoint sh "${IMAGE}" -c "${inner}")"
status=$?
set -e

if [ "${status}" -ne 0 ]; then
  echo "ERROR: could not check ${IMAGE} (exit ${status})" >&2
  exit 2
fi

if [ -n "${pending}" ]; then
  echo "FAIL: ${IMAGE} has pending OS security upgrades (stale apt/apk layer?):" >&2
  echo "${pending}" >&2
  exit 1
fi

echo "PASS: ${IMAGE} has no pending OS upgrades"
