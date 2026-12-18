#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT_DIR="$ROOT/store/ipas"
mkdir -p "$OUT_DIR"

LDID_BIN="$(command -v ldid || true)"
if [ -z "$LDID_BIN" ] && [ -x "${THEOS:-/opt/theos}/toolchain/linux/iphone/bin/ldid" ]; then
  LDID_BIN="${THEOS:-/opt/theos}/toolchain/linux/iphone/bin/ldid"
fi
echo "Using ldid: ${LDID_BIN:-none}"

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
    APP_BIN="$STAGE/Payload/$name.app/$name"
    chmod 755 "$APP_BIN"

    # Parse CFBundleIdentifier from Info.plist and embed clean ad-hoc entitlements + identifier
    BUNDLE_ID="$(python3 -c "import plistlib; print(plistlib.load(open('$STAGE/Payload/$name.app/Info.plist','rb')).get('CFBundleIdentifier','com.cocxace.$name'))" 2>/dev/null || echo "com.cocxace.$name")"
    if [ -n "$LDID_BIN" ]; then
      ENT_FILE="/tmp/ent_${name}.plist"
      cat > "$ENT_FILE" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>application-identifier</key>
	<string>${BUNDLE_ID}</string>
	<key>get-task-allow</key>
	<true/>
</dict>
</plist>
EOF
      "$LDID_BIN" -S"$ENT_FILE" -I"$BUNDLE_ID" "$APP_BIN" 2>/dev/null || "$LDID_BIN" -S"$ENT_FILE" "$APP_BIN"
      rm -f "$ENT_FILE"
      chmod 755 "$APP_BIN"
    fi

    rm -f "$OUT_DIR/$name.ipa"
    (cd "$STAGE" && zip -qry "$OUT_DIR/$name.ipa" Payload)
    rm -rf "$STAGE"
    ls -lh "$OUT_DIR/$name.ipa"
  )
done
echo "=== Built all native iOS 10.0+ IPAs ==="
ls -la "$OUT_DIR"
