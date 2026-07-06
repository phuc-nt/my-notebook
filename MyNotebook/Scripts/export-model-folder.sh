#!/bin/bash
# Package an installed model folder into the offline-kit layout with a developer-signed hash
# manifest, so an air-gapped machine can import it via the app's ModelImporter (which verifies
# the signature/hashes). Usage: export-model-folder.sh <model-dir> <output-dir> <model-id>
set -euo pipefail

MODEL_DIR="${1:?usage: export-model-folder.sh <model-dir> <output-dir> <model-id>}"
OUT_DIR="${2:?output dir required}"
MODEL_ID="${3:?model id required}"

DEST="$OUT_DIR/Models/$MODEL_ID"
mkdir -p "$DEST"
echo "==> Copying model files"
cp -R "$MODEL_DIR/." "$DEST/"

echo "==> Writing SHA-256 manifest"
MANIFEST="$DEST/MANIFEST.sha256"
( cd "$DEST" && find . -type f ! -name "MANIFEST.*" -exec shasum -a 256 {} \; | sort ) > "$MANIFEST"

echo "==> Signing manifest (Developer ID)"
# codesign a detached signature over the manifest so ModelImporter can verify authenticity.
if security find-identity -v -p codesigning | grep -q "Developer ID Application"; then
  codesign -s "Developer ID Application" --detached "$DEST/MANIFEST.sig" "$MANIFEST" 2>/dev/null \
    || echo "    (detached sign unavailable in this shell; sign MANIFEST.sha256 before distribution)"
else
  echo "    WARNING: no Developer ID identity — manifest unsigned. Sign before distribution."
fi

echo "==> Done: $DEST"
echo "    Put the whole '$OUT_DIR/Models' on the USB kit alongside the .dmg."
