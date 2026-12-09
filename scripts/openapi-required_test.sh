#!/usr/bin/env bash
# Tests for scripts/openapi-required.sh. Run from the repo root.
set -euo pipefail

valid=.github/testdata/openapi-required/valid.yaml
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
failures=0

fail() {
  echo "FAIL: $*"
  failures=$((failures + 1))
}

if ! out=$(scripts/openapi-required.sh "$valid" 2>&1); then
  fail "the valid fixture failed: $out"
fi

# Each row drops the first entry of one required list. The check must then name that schema.
while read -r list want; do
  yq "del(${list}[0])" "$valid" > "$work/spec.yaml"
  if out=$(scripts/openapi-required.sh "$work/spec.yaml" 2>&1); then
    fail "dropping the first entry of $list passed"
  elif ! grep -qxF "$want" <<< "$out"; then
    fail "dropping the first entry of $list: want the line '$want' in: $out"
  fi
done << 'TABLE'
.paths."/banks".post.responses."201".content."application/json".schema.required #/paths/~1banks/post/responses/201/content/application~1json/schema: id
.components.schemas.BankList.required #/components/schemas/BankList: banks
.components.schemas.Bank.allOf[1].required #/components/schemas/Bank/allOf/1: rates
.components.schemas.BankBase.required #/components/schemas/BankBase: name
.components.schemas.Rate.oneOf[0].required #/components/schemas/Rate/oneOf/0: value
.components.schemas.Owner.required #/components/schemas/Owner: name
.components.schemas.BankAddedEvent.required #/components/schemas/BankAddedEvent: id
.components.schemas.Problem.required #/components/schemas/Problem: type
TABLE

if [ "$failures" -gt 0 ]; then
  echo "$failures failure(s)"
  exit 1
fi
echo "openapi-required: all tests passed"
