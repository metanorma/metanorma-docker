#!/bin/sh
#
# docker-entrypoint.sh — the image's ENTRYPOINT (metanorma-docker#291).
#
# Applies the bundle-authority environment (see mn-bundle-authority.sh):
# the image's own bundle stays the only default, MN_BUNDLE_PATH is the
# explicit opt-in for a repository's vendored bundle. The `metanorma`
# launcher shim re-asserts the same authority after this script, so a
# wrapper shell that unsets BUNDLE_GEMFILE/RUBYOPT cannot re-open the
# ambient inference either.
#
# Sourced (not executed) by `docker run image <command>` and by the
# image's CMD alike; the command is then executed unchanged.

. /usr/local/lib/mn-bundle-authority.sh
mn_bundle_authority_env

exec "$@"
