#!/usr/bin/env bash
# Prints a JSON array with one entry per (go version, stack) that is missing from manifest.yml.
# Set FORCE=true to list every tracked version regardless of the manifest.
set -euo pipefail

ROOTDIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cfg="${ROOTDIR}/dependency/config.yml"
manifest="${ROOTDIR}/manifest.yml"

releases="$(curl -fsSL "https://go.dev/dl/?mode=json&include=all")"
stacks="$(yq -o=json -I=0 '.stacks' "${cfg}")"
out='[]'

while read -r entry; do
  line="$(jq -r .line <<<"${entry}")"
  prefix="go${line%.[Xx]}."

  latest="$(jq -c --arg p "${prefix}" '
    [.[] | select(.stable and (.version | startswith($p)))]
    | sort_by(.version | ltrimstr("go") | split(".") | map(tonumber))
    | last // empty
    | {version: (.version | ltrimstr("go")), source_sha256: (.files[] | select(.kind == "source") | .sha256)}
  ' <<<"${releases}")"
  if [[ -z "${latest}" ]]; then
    echo "no stable release found for ${line}" >&2
    continue
  fi
  version="$(jq -r .version <<<"${latest}")"

  for stack in $(jq -r '.[]' <<<"${stacks}"); do
    known="$(V="${version}" S="${stack}" yq \
      '[.dependencies[] | select(.name == "go" and .version == strenv(V) and (.cf_stacks | contains([strenv(S)])))] | length' \
      "${manifest}")"
    if [[ "${known}" != "0" && "${FORCE:-false}" != "true" ]]; then
      echo "go ${version} for ${stack} already in manifest.yml" >&2
      continue
    fi
    out="$(jq -c --argjson e "${entry}" --argjson l "${latest}" --arg s "${stack}" '. + [{
      line: $e.line,
      version: $l.version,
      stack: $s,
      source_url: ("https://dl.google.com/go/go" + $l.version + ".src.tar.gz"),
      source_sha256: $l.source_sha256,
      deprecation_date: ($e.deprecation_date // "" | tostring),
      link: ($e.link // "")
    }]' <<<"${out}")"
  done
done < <(yq -o=json -I=0 '.lines[]' "${cfg}")

echo "${out}"
