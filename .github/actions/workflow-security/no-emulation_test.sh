#!/usr/bin/env bash
# Tests for no-emulation.sh against the fixtures in .github/testdata/no-emulation. Run from the repo root.
set -euo pipefail

script=.github/actions/workflow-security/no-emulation.sh
fixtures=.github/testdata/no-emulation
failures=0

fail() {
  echo "FAIL: $*"
  failures=$((failures + 1))
}

# Each row is a fixture, then the line and the kind of the one error it must print, or "-" for none.
while read -r fixture line kind; do
  file="$fixtures/$fixture"
  want=""
  code=0
  if [ "$line" != - ]; then
    want="::error file=$file,line=$line,title=no emulation::Job build may run on a self-hosted runner, "
    case "$kind" in
      qemu) want+="so it must not set up QEMU. Build each platform on a runner of that architecture." ;;
      buildx) want+="so its setup-buildx-action needs driver: \${{ runner.environment == 'self-hosted' && 'docker' || 'docker-container' }}." ;;
    esac
    code=1
  fi
  got_code=0
  got=$("$script" "$file") || got_code=$?
  got=$(grep '^::error' <<< "$got" || true)
  if [ "$got" != "$want" ]; then fail "$fixture: want '$want', got '$got'"; fi
  if [ "$got_code" != "$code" ]; then fail "$fixture: want exit code $code, got $got_code"; fi
done << 'TABLE'
qemu-expression.yaml 6 qemu
buildx-expression.yaml 6 buildx
buildx-self-hosted.yaml 6 buildx
buildx-group.yaml 7 buildx
matrix-self-hosted.yaml 11 buildx
matrix-from-json.yaml 9 buildx
clean.yaml - -
TABLE

broken=$(mktemp)
trap 'rm -f "$broken"' EXIT
printf 'jobs: [\n' > "$broken"
if "$script" "$broken" > /dev/null 2>&1; then fail "a file yq cannot parse: want a non-zero exit"; fi

if [ "$failures" -gt 0 ]; then
  echo "$failures failure(s)"
  exit 1
fi
echo "all no-emulation tests passed"
