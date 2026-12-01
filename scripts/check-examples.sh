#!/usr/bin/env bash
# Validate every example and fixture against the JSON Schema.
# Needs: pip install check-jsonschema
set -euo pipefail
cd "$(dirname "$0")/.."

check-jsonschema --schemafile schema/27.json \
  examples/*/lab.yaml \
  Tests/LabCoreTests/Fixtures/valid/*.yaml
echo "all examples valid"
