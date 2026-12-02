# shellcheck shell=sh
#
# mn-bundle-authority.sh — the single source of truth for which Ruby gem
# bundle a process in the Metanorma image uses (metanorma-docker#291).
#
# The image's own bundle — /usr/local/bundle, driven by /setup/Gemfile — is
# authoritative. Nothing is ever inferred from a mounted tree. Two ambient
# variables would otherwise let Bundler and RubyGems resolve a bundle from
# the environment instead:
#
#   BUNDLE_PATH        Bundler re-roots GEM_HOME to this path and empties
#                      GEM_PATH, dropping the image's bundle from the gem
#                      search path. A relative value is resolved against
#                      Bundler's root, which is wherever the Gemfile was
#                      found — i.e. some mounted repository.
#   RUBYGEMS_GEMDEPS   RubyGems walks the working directory's parent chain
#                      for a Gemfile and runs Bundler.setup on it.
#
# On top of those, an EMPTY BUNDLE_GEMFILE makes Bundler search the working
# directory's parent chain for a Gemfile itself, so the `metanorma` launcher
# pins it to the image's Gemfile whenever the caller left it empty.
#
# MN_BUNDLE_PATH is the explicit opt-in for a repository that carries its
# own vendored bundle: set it to the bundle's gem directory (for example
# /work/my-repo/vendor/linux-bundle/ruby/4.0.0) and that path, and only
# it, is prepended to GEM_PATH while the caller's bundler environment is
# left untouched. Unset, the image never looks at the mount for bundles.

MN_IMAGE_GEMFILE="${MN_IMAGE_GEMFILE:-/setup/Gemfile}"
MN_IMAGE_RUBYOPT="${MN_IMAGE_RUBYOPT:--rbundler/setup}"

# Environment hygiene, shared by the entrypoint and the launcher.
mn_bundle_authority_env() {
    if [ -n "${MN_BUNDLE_PATH:-}" ]; then
        case ":${GEM_PATH:-}:" in
            *":${MN_BUNDLE_PATH}:"*) ;;
            *)
                # Prepend verbatim, on top of the paths RubyGems would use
                # anyway: an explicit GEM_PATH replaces RubyGems' default
                # list, which would drop Ruby's default-gem directory
                # (bundler needs it for stdlib gems such as base64).
                if [ -z "${GEM_PATH:-}" ]; then
                    GEM_PATH="$(env -u RUBYOPT ruby -e 'puts Gem.path.join(":")' 2>/dev/null || true)"
                fi
                GEM_PATH="${MN_BUNDLE_PATH}${GEM_PATH:+:${GEM_PATH}}"
                export GEM_PATH
                ;;
        esac
        return 0
    fi

    if [ -n "${BUNDLE_PATH:-}" ]; then
        echo "metanorma: ignoring BUNDLE_PATH=${BUNDLE_PATH}; the image's own bundle is" \
             "authoritative. Set MN_BUNDLE_PATH=<repo>/vendor/<bundle>/ruby/<ruby-version>" \
             "to use a repository's vendored bundle (metanorma-docker#291)." >&2
    fi
    unset BUNDLE_PATH RUBYGEMS_GEMDEPS
}

# The `metanorma` launcher: additionally pins the bundle to the image's own
# Gemfile when the caller left BUNDLE_GEMFILE empty, and restores the
# image's RUBYOPT default. Wrapper shells that unset these on their way to
# `metanorma` land on the launcher, so the authority holds right up to the
# moment Ruby starts.
mn_bundle_authority_cli() {
    mn_bundle_authority_env
    [ -n "${MN_BUNDLE_PATH:-}" ] && return 0

    BUNDLE_GEMFILE="${BUNDLE_GEMFILE:-${MN_IMAGE_GEMFILE}}"
    RUBYOPT="${RUBYOPT:-${MN_IMAGE_RUBYOPT}}"
    export BUNDLE_GEMFILE RUBYOPT
}
