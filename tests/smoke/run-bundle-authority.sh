#!/usr/bin/env bash
# Bundle-authority gate (metanorma-docker#291): the image's own bundle is the
# only default — nothing is inferred from the mounted tree — while
# MN_BUNDLE_PATH stays the explicit opt-in for a repository's own vendored
# bundle.
#
# The fixture is a repository carrying a vendored bundle (built the way
# bundler builds one), kept unrelated to the compiled document. Three legs:
#
#   (a) the hijack repro: ambient BUNDLE_PATH, BUNDLE_GEMFILE and RUBYOPT
#       unset by a wrapper shell, CWD inside the unrelated repository. On an
#       unfixed image this dies with "Could not find 'metanorma-plugin-lutaml'
#       (>= 0) among N total gem(s)" and a GEM_PATH inside that repository.
#       Runs with the entrypoint bypassed, so only the launcher shim stands
#       between the wrapper and Ruby.
#   (b) MN_BUNDLE_PATH set: the repository's bundle is used and the caller's
#       bundler environment is left untouched — through the shim and through
#       the real entrypoint.
#   (c) a plain document with no vendor anywhere compiles as before.
#
# Usage: tests/smoke/run-bundle-authority.sh <image-ref>
set -euo pipefail

IMAGE="${1:?usage: run-bundle-authority.sh <image-ref>}"
FIXTURE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORK="$(mktemp -d)"
# The fixture is built by a root container, so its files are root-owned on
# Linux runners: the cleanup runs through the image itself and never fails
# the gate.
cleanup() {
  docker run --rm -v "${WORK}:/w" --entrypoint /bin/sh "${IMAGE}" \
    -c 'chmod -R u+rwX /w 2>/dev/null; rm -rf /w/unrelated-repo /w/target' >/dev/null 2>&1 || true
  rm -rf "${WORK}" >/dev/null 2>&1 || true
}
trap cleanup EXIT

echo ":: ${IMAGE} — (a) unrelated vendored bundle + wrapper unsets -> image bundle"
docker run --rm \
  -v "${FIXTURE_DIR}:/src:ro" \
  -v "${WORK}:/work" \
  -e IMAGE="${IMAGE}" \
  --entrypoint /bin/bash \
  "${IMAGE}" \
  -c '
    set -euo pipefail
    repo=/work/unrelated-repo
    target=/work/target
    mkdir -p "$repo" "$target/out"
    cp /src/sample.adoc /src/figure.svg "$target/"

    # The unrelated repository: a Gemfile plus the vendored bundle bundler
    # installs for it. RUBYOPT is cleared for this one command only — the
    # image-wide -rbundler/setup would reject the not-yet-installed Gemfile.
    printf "source \"https://rubygems.org\"\ngem \"rake\"\n" > "$repo/Gemfile"
    (cd "$repo" && env -u RUBYOPT BUNDLE_GEMFILE="$repo/Gemfile" BUNDLE_PATH=vendor/linux-bundle \
      bundle install --quiet)
    vendored="$(ls -d "$repo"/vendor/linux-bundle/ruby/* | head -n 1)"
    test -d "$vendored/gems"
    echo "fixture: vendored bundle at $vendored ($(ls "$vendored/specifications" | wc -l) gem)"

    # The wrapper of metanorma-docker#291: broad mount, ambient BUNDLE_PATH,
    # bundler variables unset, CWD in the unrelated repository.
    wrapper() {
      (cd "$1" && shift && env -u BUNDLE_GEMFILE -u RUBYOPT BUNDLE_PATH=vendor/linux-bundle sh -c "$*")
    }
    compile="metanorma compile --type iso --agree-to-terms -x xml $target/sample.adoc -o $target/out"

    rm -f "$target/out/sample.xml"
    wrapper "$repo" "metanorma version >/dev/null && $compile"
    test -s "$target/out/sample.xml"
    echo "pass (a): compiled on the image bundle, sample.xml $(wc -c < "$target/out/sample.xml") bytes"

    echo ":: ${IMAGE} — (b) MN_BUNDLE_PATH set -> the repository bundle is used"
    # Through the shim: the opt-in is honoured verbatim, so the process ends
    # up on the repository bundle (incomplete here — the compile fails naming
    # that very bundle, which is the proof it is the one in use).
    set +e
    output="$(cd "$repo" && env -u BUNDLE_GEMFILE -u RUBYOPT MN_BUNDLE_PATH="$vendored" \
      BUNDLE_PATH=vendor/linux-bundle sh -c "$compile" 2>&1)"
    status=$?
    set -e
    test "$status" -ne 0
    echo "$output" | grep -q "GEM_PATH=$vendored"
    echo "pass (b/shim): metanorma ran on $vendored"

    echo ":: ${IMAGE} — (c) plain document, no vendor anywhere -> compiles as before"
    rm -f "$target/out/sample.xml"
    wrapper "$target" "$compile"
    test -s "$target/out/sample.xml"
    echo "pass (c): sample.xml $(wc -c < "$target/out/sample.xml") bytes"
  '

VENDORED="unrelated-repo/vendor/linux-bundle/ruby/$(ls "${WORK}/unrelated-repo/vendor/linux-bundle/ruby")"
test -d "${WORK}/${VENDORED}"

echo ":: ${IMAGE} — (b) MN_BUNDLE_PATH through the real ENTRYPOINT"
# The ENTRYPOINT applies the opt-in to the whole container environment: the
# bundle leads GEM_PATH and the caller's bundler variables are untouched
# (BUNDLE_GEMFILE points at the repository, so the image-wide -rbundler/setup
# resolves against the vendored bundle the caller asked for).
docker run --rm \
  -v "${WORK}:/work" \
  -e MN_BUNDLE_PATH="/work/${VENDORED}" \
  -e BUNDLE_GEMFILE=/work/unrelated-repo/Gemfile \
  -e BUNDLE_PATH=vendor/linux-bundle \
  "${IMAGE}" \
  bash -c '
    set -euo pipefail
    test "${GEM_PATH%%:*}" = "$MN_BUNDLE_PATH"
    test "$BUNDLE_PATH" = vendor/linux-bundle
    ruby -e "exit(Gem.path.first == ENV.fetch(%q<MN_BUNDLE_PATH>) ? 0 : 1)"
    echo "pass (b/entrypoint): GEM_PATH leads with $MN_BUNDLE_PATH, BUNDLE_PATH untouched"
  '

echo ":: ${IMAGE} — (c) default CMD through the ENTRYPOINT"
docker run --rm -e BUNDLE_PATH=vendor/linux-bundle "${IMAGE}" metanorma version >/dev/null
echo "pass (c/entrypoint): ambient BUNDLE_PATH dropped, metanorma version runs"

echo "bundle-authority PASS: ${IMAGE}"
