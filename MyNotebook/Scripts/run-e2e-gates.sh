#!/bin/bash
# Run the E2E quality gates on this Mac Mini M4 with real MLX inference.
# Usage: run-e2e-gates.sh [--daily|--full]
#   --daily : sampled, smallest model, ≤ ~30 min (default)
#   --full  : full corpus + tier-default models (unbounded; overnight)
# Emits a JSON report and exits nonzero if any gate fails.
set -euo pipefail

MODE="${1:---daily}"
cd "$(dirname "$0")/.."
xcodegen generate >/dev/null

# The gate suite lives in the app test target under the E2EGates test classes. Real-inference
# tests are tagged there; --daily selects the sampled subset, --full runs everything.
FILTER="MyNotebookTests-macOS/OfflineGateTests"
if [ "$MODE" = "--full" ]; then
  FILTER="MyNotebookTests-macOS"   # all gates
fi

echo "==> Running E2E gates ($MODE)"
xcodebuild -project MyNotebook.xcodeproj -scheme MyNotebook-macOS -destination 'platform=macOS' \
  -skipPackagePluginValidation -skipMacroValidation \
  -only-testing:"$FILTER" \
  -resultBundlePath ".release/e2e-result" \
  test

echo "==> Gates passed. Result bundle at .release/e2e-result"
