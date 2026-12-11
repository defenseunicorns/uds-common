#!/usr/bin/env bash
# Copyright 2026 Defense Unicorns
# SPDX-License-Identifier: AGPL-3.0-or-later OR LicenseRef-Defense-Unicorns-Commercial

set -euo pipefail

repo=$(cd "$(dirname "$0")/.." && pwd)
workflow="$repo/.github/workflows/callable-scan.yaml"
test_dir=$(mktemp -d)
trap 'rm -rf "$test_dir"' EXIT

export RUNNER_TEMP="$test_dir"
export GITHUB_OUTPUT="$test_dir/output"
export GITHUB_ENV="$test_dir/env"
export ZARF_YAML_PATH="$repo/tests/fixtures/zarf-scan/zarf.yaml"
export PACKAGE_PATH
PACKAGE_PATH=$(dirname "$ZARF_YAML_PATH")
export COMPOSE_BRIDGE_VERSION=unused

uds zarf tools yq -r '.jobs.scan-and-compare.steps[] | select(.id == "package-definition") | .run' "$workflow" > "$test_dir/resolve.sh"
bash -eo pipefail "$test_dir/resolve.sh"
grep -qx 'api-version=zarf.dev/v1beta1' "$GITHUB_OUTPUT"
export PACKAGE_DEFINITION
PACKAGE_DEFINITION=$(sed -n 's/^path=//p' "$GITHUB_OUTPUT")

scan_step='.jobs.scan-and-compare.steps[] | select(.name == "Scan built Zarf packages")'
export ZARF_SCAN_IMAGE
ZARF_SCAN_IMAGE=$(uds zarf tools yq -r "$scan_step | .env.ZARF_SCAN_IMAGE" "$workflow")
uds zarf tools yq -r "$scan_step | .run" "$workflow" > "$test_dir/scan.sh"
bash -eo pipefail "$test_dir/scan.sh"
report_dir=$(sed -n 's/^ZARF_SCAN_REPORT_DIR=//p' "$GITHUB_ENV")

if ! grep -Eq 'Projected Debian status\.d records .*records[=: ]+[1-9][0-9]*' "$report_dir/default/scan.log"; then
  echo "OpenSCAP did not project the distroless Debian package inventory." >&2
  exit 1
fi

reports=("$report_dir"/default/oscap_*.xml)
if [[ ${#reports[@]} -ne 1 || ! -s ${reports[0]} ]]; then
  echo "Expected one nonempty OpenSCAP XCCDF report for the distroless image." >&2
  exit 1
fi

if [[ -n ${ZARF_SCAN_FIXTURE_REPORT_DIR:-} ]]; then
  mkdir -p "$ZARF_SCAN_FIXTURE_REPORT_DIR"
  cp "$report_dir/default/scan.log" "${reports[0]}" "$ZARF_SCAN_FIXTURE_REPORT_DIR/"
fi

echo "Verified the distroless Debian package inventory and OpenSCAP report."
