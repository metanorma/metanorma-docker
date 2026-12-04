# The single source of truth for every image variant.
#
# The variants differ only in their base OS (debian glibc / alpine musl /
# windows), so their Gemfile CONTENT is this one file: each variant resolves
# its own dependency tree inside its own build, where the native gems
# resolve differently per platform. No lockfile is committed — the tree is
# resolved at build time around the one pinned gem below. `make gemfiles`
# copies this file into metanorma-{debian,alpine,windows}/Gemfile and `make
# gemfiles-check` fails when a copy drifts, so the variants cannot diverge
# again.
#
# Only metanorma-cli is declared. It is the image's versioned entry point
# and its gemspec is the sole authority for the rest of the tree: isodoc,
# html2doc, metanorma-plugin-lutaml, faraday-retry and the Ruby default
# gems are all reachable through it, so a second declaration here would be
# a competing authority for a dependency a gemspec already owns — and an
# exact cap here can contradict a cli release and strand the versioned
# images (metanorma-docker#282).
source "https://rubygems.org"

gem "metanorma-cli", "= 1.19.0.pre.20261204"
