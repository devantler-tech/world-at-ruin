#!/usr/bin/env bash
# Fetch the SchemaStore schema selected for .jscpd.json before v8r runs.
set -euo pipefail

revision=95037be608780b33666d788760dc1219955c6f40
sha256=57a29676d1a84d660803b8e5b6cdcee02400169c66d7589df4965dda83edc1f4
output=megalinter-reports/jscpd-schema.json
mkdir -p "$(dirname "$output")"
download="$(mktemp "$output.XXXXXXXX")"
trap 'rm -f -- "$download"' EXIT

for source in \
  "https://raw.githubusercontent.com/SchemaStore/schemastore/${revision}/src/schemas/json/jscpd.json" \
  "https://www.schemastore.org/jscpd.json"; do
  if curl --disable --proto '=https' --proto-redir '=https' --fail --silent --show-error \
    --location --connect-timeout 5 --max-time 10 --retry 2 --retry-delay 1 \
    --retry-all-errors --retry-max-time 30 --output "$download" "$source" &&
    digest="$(sha256sum "$download")" && [ "${digest%% *}" = "$sha256" ]; then
    mv -- "$download" "$output"
    exit 0
  fi
done

printf 'Could not retrieve the pinned JSCPD configuration schema.\n' >&2
exit 1
