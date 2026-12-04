#!/usr/bin/env bash
# Spec for check-os-current.sh. Runs it against a fake `docker` (no daemon
# needed) whose "container" executes the inner script locally with stubbed
# apt-get/apk and a fake /etc/os-release.
# Usage: bash tests/trivy/check-os-current-spec.sh
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT="${HERE}/check-os-current.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT
mkdir "${WORK}/bin"

cat >"${WORK}/bin/docker" <<'EOF'
#!/bin/bash
case "$1" in
  info) exit 0 ;;
  run)
    inner="${!#}"
    inner="${inner//\/etc\/os-release/${FAKE_OS_RELEASE}}"
    exec sh -c "${inner}"
    ;;
esac
EOF

cat >"${WORK}/bin/apt-get" <<'EOF'
#!/bin/sh
case "$1" in
  update) exit "${FAKE_UPDATE_RC:-0}" ;;
  -s) printf '%s\n' "${FAKE_SIM:-}"; exit "${FAKE_SIM_RC:-0}" ;;
esac
EOF

cat >"${WORK}/bin/apk" <<'EOF'
#!/bin/sh
case "$1" in
  update) exit "${FAKE_UPDATE_RC:-0}" ;;
  upgrade) printf '%s\n' "${FAKE_SIM:-}"; exit "${FAKE_SIM_RC:-0}" ;;
esac
EOF
chmod +x "${WORK}/bin/docker" "${WORK}/bin/apt-get" "${WORK}/bin/apk"

failures=0

# expect <name> <expected exit> <expected output substring or ""> -- env...
expect() {
  local name="$1" want="$2" needle="$3" out status
  shift 3
  out="$(env PATH="${WORK}/bin:${PATH}" FAKE_OS_RELEASE="${WORK}/os-release" "$@" \
    bash "${SCRIPT}" fake:image 2>&1)"
  status=$?
  if [ "${status}" -ne "${want}" ] || { [ -n "${needle}" ] && [[ "${out}" != *"${needle}"* ]]; }; then
    echo "FAIL: ${name} (exit ${status}, wanted ${want}, needle '${needle}')"
    echo "${out}" | sed 's/^/    /'
    failures=$((failures + 1))
  else
    echo "PASS: ${name}"
  fi
}

INST='Inst libssl3t64 [3.5.9-1~deb13u1] (3.5.10-1~deb13u1 Debian-Security:13/stable-security [amd64])'
UPG='(1/1) Upgrading libssl3 (3.3.0-r0 -> 3.3.1-r0)'

if [ -x "${SCRIPT}" ]; then
  echo "PASS: check-os-current.sh is executable"
else
  echo "FAIL: check-os-current.sh is not executable (chmod +x)"
  failures=$((failures + 1))
fi

echo 'ID=debian' >"${WORK}/os-release"
expect "debian: pending Inst line fails and lists package" 1 "libssl3t64" FAKE_SIM="${INST}"
expect "debian: nothing pending passes" 0 "PASS" FAKE_SIM="Reading package lists..."
expect "debian: apt-get update failure is an error, not PASS" 2 "could not check" \
  FAKE_UPDATE_RC=100 FAKE_SIM=""
expect "debian: apt-get -s upgrade failure is an error, not PASS" 2 "could not check" \
  FAKE_SIM_RC=100 FAKE_SIM=""

echo 'ID=alpine' >"${WORK}/os-release"
expect "alpine: pending upgrade fails and lists package" 1 "libssl3" FAKE_SIM="${UPG}"
expect "alpine: nothing pending passes" 0 "PASS" FAKE_SIM="OK: 10 MiB in 20 packages"
expect "alpine: apk update failure is an error, not PASS" 2 "could not check" \
  FAKE_UPDATE_RC=1 FAKE_SIM=""
expect "alpine: apk upgrade failure is an error, not PASS" 2 "could not check" \
  FAKE_SIM_RC=1 FAKE_SIM=""

echo 'ID=fedora' >"${WORK}/os-release"
expect "unsupported OS is an error" 2 "could not check" FAKE_SIM=""

[ "${failures}" -eq 0 ]
