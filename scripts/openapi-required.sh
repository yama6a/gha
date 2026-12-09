#!/usr/bin/env bash
# Fails when a response schema of an OpenAPI spec has a property outside its `required` list.
# A response sends every key, with null for a missing value, so an optional response property
# is a spec bug: oapi-codegen makes it a pointer with omitempty and the key goes missing.
#
# A response schema is any schema reachable from an operation's response or a webhook's request
# body, through $ref, allOf, oneOf, anyOf, items and additionalProperties. A schema that only
# request bodies use is not checked, because a request may leave keys out.
#
# Usage: openapi-required.sh [spec ...]. Without arguments it checks every tracked openapi.yaml.
set -euo pipefail

# gokit's httpserver.Problem drops empty detail, instance and code through omitempty. Delete
# Problem from this list once gokit sends those keys as null.
skip='["Problem"]'

if [ "$#" -eq 0 ]; then
  mapfile -t specs < <(git ls-files '*openapi.yaml' '*openapi.yml')
  set -- "${specs[@]}"
fi
if [ "$#" -eq 0 ]; then
  echo "::error::no openapi.yaml found"
  exit 1
fi

# shellcheck disable=SC2016  # the jq program is not shell
program='
def ops: ["get", "put", "post", "delete", "options", "head", "patch", "trace"];

def pointer: map(tostring | gsub("~"; "~0") | gsub("/"; "~1")) | "#/" + join("/");

# A $ref segment is a string. Inside an array, getpath needs the number.
def refpath($doc):
  if startswith("#/") then . else error("only local $ref is supported: \(.)") end
  | reduce (.[2:] | split("/")[] | gsub("~1"; "/") | gsub("~0"; "~")) as $seg ([];
      . as $at | $at + [if ($doc | getpath($at) | type) == "array" then ($seg | tonumber) else $seg end]);

def roots:
  [ (.paths // {} | to_entries[] | .key as $p | .value | to_entries[]
      | select(.key as $op | ops | index($op)) | .key as $op
      | .value.responses // {} | keys[]
      | {kind: "body", path: ["paths", $p, $op, "responses", .]}),
    (.webhooks // {} | to_entries[] | .key as $w | .value | to_entries[]
      | select(.key as $op | ops | index($op)) | .key as $op
      | select(.value.requestBody)
      | {kind: "body", path: ["webhooks", $w, $op, "requestBody"]}) ];

# A body is a response or a request body. Its schemas sit under content.
def children($doc; $item; $node):
  if $node["$ref"] then {kind: $item.kind, path: ($node["$ref"] | refpath($doc))} else empty end,
  if $item.kind == "body" then
    ($node.content // {} | keys[] | {kind: "schema", path: ($item.path + ["content", ., "schema"])})
  else
    ($node.properties // {} | keys[] | {kind: "schema", path: ($item.path + ["properties", .])}),
    (if ($node.items | type) == "object" then {kind: "schema", path: ($item.path + ["items"])} else empty end),
    (if ($node.additionalProperties | type) == "object"
      then {kind: "schema", path: ($item.path + ["additionalProperties"])} else empty end),
    (("allOf", "oneOf", "anyOf") as $k
      | ($node[$k] // []) | keys[] | {kind: "schema", path: ($item.path + [$k, .])})
  end;

. as $doc
| {todo: roots, seen: {}, bad: []}
| until(.todo == [];
    .todo[0] as $item
    | .todo |= .[1:]
    | ($item | tojson) as $key
    | if .seen[$key] then . else
        .seen[$key] = true
        | ($doc | getpath($item.path)) as $node
        | if ($node | type) != "object" then . else
            .todo += [children($doc; $item; $node)]
            | if $item.kind == "schema" and ($node.properties | type) == "object"
                and (($item.path[0:2] == ["components", "schemas"] and ($item.path | length) == 3
                  and ($skip | index($item.path[2]))) | not)
              then
                (($node.properties | keys) - ($node.required // [])) as $missing
                | if $missing == [] then . else .bad += [{at: ($item.path | pointer), missing: $missing}] end
              else . end
          end
      end)
| .bad | unique_by(.at)[] | "\(.at): \(.missing | join(", "))"
'

status=0
for spec in "$@"; do
  if ! out="$(yq -o=json '.' "$spec" | jq -r --argjson skip "$skip" "$program")"; then
    echo "::error file=$spec::cannot read $spec"
    status=1
    continue
  fi
  if [ -n "$out" ]; then
    echo "::error file=$spec::response properties missing from required in $spec. A response sends every key, with null for a missing value:"
    echo "$out"
    status=1
  else
    echo "$spec: every response property is required"
  fi
done
exit "$status"
