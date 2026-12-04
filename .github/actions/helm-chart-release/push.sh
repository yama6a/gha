#!/usr/bin/env bash
# helm package at the release version, then helm push to ghcr.io/OWNER/charts. The push gets up to
# three tries on a registry error, 10 s and 20 s apart. Any other error fails at once.
set -euo pipefail

# shellcheck source=scripts/retry.sh
source "$(dirname "${BASH_SOURCE[0]}")/../../../scripts/retry.sh"

: "${CHART:?}" "${VERSION:?}" "${OWNER:?}" "${ACTOR:?}" "${GH_TOKEN:?}"

dest=$(mktemp -d)
trap 'rm -rf "$dest"' EXIT

helm registry login ghcr.io -u "$ACTOR" --password-stdin <<< "$GH_TOKEN"
helm package "$CHART" --version "${VERSION#v}" --app-version "$VERSION" --destination "$dest"
retry_run "$RETRY_HELM_PUSH" "10 20" helm push "$dest"/*.tgz "oci://ghcr.io/${OWNER}/charts"
