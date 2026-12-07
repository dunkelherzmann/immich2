#!/usr/bin/env bash
# Removes upstream's parts that Immich² doesn't use (its server, web app, docs site, CI and tooling), keeping the
# Android app (mobile/) and what its build, codegen and tests read: native/, open-api/, i18n/. Run it after merging a
# newer Immich release (CLAUDE.md, "Taking a newer Immich release"), when the merge brings these back.
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"   # the checkout it is run in
git rm -r -q --ignore-unmatch -- server web e2e machine-learning packages docker deployment fastlane misc readme_i18n \
  .github .devcontainer .vscode .mise CODEOWNERS CONTRIBUTING.md install.sh renovate.json package.json pnpm-lock.yaml \
  pnpm-workspace.yaml .pnpmfile.cjs .nvmrc .prettierrc .dockerignore .gitmodules mise.toml mise.lock
# Upstream's docs site; docs/design and docs/study are Immich²'s.
git ls-files -z docs | { grep -zv -e '^docs/design/' -e '^docs/study/' || true; } | xargs -0 -r git rm -q --
echo "trim: done ($(git diff --cached --name-only | wc -l | tr -d ' ') files staged for removal)"
