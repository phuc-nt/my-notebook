#!/bin/bash
# Overnight real-model quality gates (Track A p5). Runs ModelQualityGateTests once per catalog
# model with GATE_MODEL set, over the FROZEN VN corpus. Per-model result files make it resumable:
# a model with an existing result file is skipped, so a crash mid-run re-runs only the current
# model. caffeinate keeps the Mac awake. Run at night — the 4B model needs ~all 16GB and must not
# overlap dev/dogfood.
#
# Usage: run-overnight-gates.sh [model-id ...]   (default: the real catalog tier models)
set -uo pipefail
cd "$(dirname "$0")/.."

MODELS=("$@")
if [ ${#MODELS[@]} -eq 0 ]; then
  MODELS=(qwen3-1.7b-4bit gemma4-e2b-4bit qwen3-4b-4bit)
fi

OUT=".release/overnight-gates"
mkdir -p "$OUT"
xcodegen generate >/dev/null

echo "==> Overnight gates: ${MODELS[*]}"
for M in "${MODELS[@]}"; do
  RESULT="$OUT/$M.log"
  if [ -f "$RESULT" ] && grep -q "SUMMARY $M" "$RESULT"; then
    echo "==> SKIP $M (result exists)"
    continue
  fi
  echo "==> GATE $M ($(date '+%H:%M'))"
  # caffeinate -i: don't idle-sleep while the gate runs. Dedicated derivedDataPath so a
  # concurrent build (e.g. an iOS device build) can't lock our build.db — the gate must never
  # fail on "database is locked".
  GATE_MODEL="$M" caffeinate -i xcodebuild \
    -project MyNotebook.xcodeproj -scheme MyNotebook-macOS -destination 'platform=macOS' \
    -derivedDataPath ".release/gate-dd" \
    -skipPackagePluginValidation -skipMacroValidation \
    -only-testing:MyNotebookTests-macOS/ModelQualityGateTests test 2>&1 | tee "$RESULT" >/dev/null || true
  echo "==> done $M ($(date '+%H:%M'))"
done

echo "==> All gates attempted. Summaries:"
grep -h "SUMMARY" "$OUT"/*.log 2>/dev/null || echo "(no summaries — check logs in $OUT)"
