#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT_DIR="$ROOT/store/ipas"
mkdir -p "$OUT_DIR"

for dir in "$ROOT"/ipa_ports/*/; do
  name="$(basename "$dir")"
  echo "=== Building native iOS 10.0+ IPA: $name ==="
  (
    cd "$dir"
    make clean stage FINALPACKAGE=1
    STAGE="/tmp/ipa_stage_$name"
    rm -rf "$STAGE"
    mkdir -p "$STAGE/Payload"
    cp -a ".theos/_/Applications/$name.app" "$STAGE/Payload/"
    chmod 755 "$STAGE/Payload/$name.app/$name"
    rm -f "$OUT_DIR/$name.ipa"
    (cd "$STAGE" && zip -qry "$OUT_DIR/$name.ipa" Payload)
    rm -rf "$STAGE"
    ls -lh "$OUT_DIR/$name.ipa"
  )
done
echo "=== Built all native iOS 10.0+ IPAs ==="
ls -la "$OUT_DIR"
