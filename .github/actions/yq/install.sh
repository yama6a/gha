#!/usr/bin/env bash
# Installs the pinned mikefarah yq into /usr/local/bin, unless the yq on PATH already is that
# version. Ubuntu's yq package is a different tool with other flags. Needs GH_TOKEN.
set -euo pipefail

# renovate: datasource=github-releases depName=mikefarah/yq
YQ_VERSION=v4.55.1

if command -v yq > /dev/null && [ "$(yq --version 2> /dev/null | awk '{print $NF}')" = "$YQ_VERSION" ]; then
  echo "yq $YQ_VERSION is on PATH"
  exit 0
fi

# shellcheck source=scripts/retry.sh
source "$(dirname "${BASH_SOURCE[0]}")/../../../scripts/retry.sh"
asset="yq_linux_$(dpkg --print-architecture)"
dir="$(mktemp -d)"
retry_release_download mikefarah/yq "$YQ_VERSION" "$dir" "$asset"
chmod +x "$dir/$asset"
sudo mv "$dir/$asset" /usr/local/bin/yq
yq --version
