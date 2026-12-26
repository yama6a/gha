#!/usr/bin/env bash
# Fails when a job that may run on a self-hosted runner could emulate another CPU architecture.
# Such a job must not use docker/setup-qemu-action. Its docker/setup-buildx-action must use the
# docker driver, because the default docker-container driver runs a BuildKit image that ships
# QEMU. A job may run on a self-hosted runner when one of its runs-on labels is not a GitHub-hosted
# ubuntu-*, macos-* or windows-* label, or when runs-on is an expression other than a matrix value
# that the workflow lists. Arguments are the workflow files to check. Without any, it checks the
# workflows under .github/workflows.
set -euo pipefail

files=("$@")
if [ "${#files[@]}" -eq 0 ]; then
  shopt -s nullglob
  files=(.github/workflows/*.yml .github/workflows/*.yaml)
fi

# One line per setup-qemu-action or setup-buildx-action step: the job, the step's line, the action,
# the labels runs-on may take, and the step's driver input. "?" is a label that only the run decides.
# The driver comes last because read merges empty tab-separated fields.
# shellcheck disable=SC2016  # the yq program is not shell
query='
(.jobs // {}) | to_entries | .[] | .key as $job | .value as $j |
($j."runs-on") as $ro |
(
  if ($ro | tag) == "!!seq" then $ro
  elif ($ro | tag) != "!!str" then ["?"]
  elif ($ro | test("\$\{\{") | not) then [$ro]
  elif ($ro | test("^\$\{\{\s*matrix\.[A-Za-z0-9_-]+\s*\}\}$")) then
    ($ro | capture("matrix\.(?P<k>[A-Za-z0-9_-]+)") | .k) as $k |
    ($j.strategy.matrix // {}) as $m |
    if ($m | tag) != "!!map" then ["?"]
    else
      (($m[$k] // []) as $v | if ($v | tag) == "!!seq" then $v else ["?"] end) +
      (($m.include // []) as $inc | if ($inc | tag) == "!!seq" then [$inc[] | select(has($k)) | .[$k]] else ["?"] end)
    end
  else ["?"] end
) as $labels |
(if ($labels | length) == 0 then "?" else $labels | join(" ") end) as $labels |
($j.steps // [])[] | select((.uses // "") | test("^docker/setup-(qemu|buildx)-action@")) |
[$job, line, (.uses | sub("@.*"; "")), $labels, (.with.driver // "")] | @tsv
'
driver_expression="runner\.environment *== *'self-hosted' *&& *'docker' *\|\|"

# hosted succeeds when every label in $1 is a GitHub-hosted one.
hosted() {
  local label list
  read -ra list <<< "$1"
  for label in "${list[@]}"; do
    [[ $label =~ ^(ubuntu|macos|windows)- ]] || return 1
  done
}

count=0
fail() {
  echo "::error file=$1,line=$2,title=no emulation::$3"
  count=$((count + 1))
}

for f in "${files[@]}"; do
  rows=$(yq -o=tsv "$query" "$f")
  while IFS=$'\t' read -r job line action labels driver; do
    [ -n "$job" ] || continue
    if hosted "$labels"; then continue; fi
    if [ "$action" = docker/setup-qemu-action ]; then
      fail "$f" "$line" "Job $job may run on a self-hosted runner, so it must not set up QEMU. Build each platform on a runner of that architecture."
    elif [ "$driver" != docker ] && ! [[ $driver =~ $driver_expression ]]; then
      fail "$f" "$line" "Job $job may run on a self-hosted runner, so its setup-buildx-action needs driver: \${{ runner.environment == 'self-hosted' && 'docker' || 'docker-container' }}."
    fi
  done <<< "$rows"
done

echo "no emulation: $count finding(s) in ${#files[@]} file(s)"
[ "$count" -eq 0 ]
