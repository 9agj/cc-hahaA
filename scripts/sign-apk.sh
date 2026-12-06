#!/usr/bin/env bash
# sign-apk.sh —— 在构建机上给 release 包签名，产出 cc-hahaA.apk
set -Eeuo pipefail

BT=/root/android-sdk/build-tools/35.0.0
KS=/root/claude-code-build/keystore/claude-code.jks
ALIAS=claudecode
STOREPASS=claudecode2026
KEYPASS=claudecode2026

IN="${1:-/root/claude-code-build/mobile/android/app/build/outputs/apk/release/app-release-unsigned.apk}"
OUT="${2:-/root/claude-code-build/out/cc-hahaA.apk}"

[ -f "$IN" ] || { echo "✗ 找不到输入 APK: $IN" >&2; exit 2; }
mkdir -p "$(dirname "$OUT")"

echo "① 对齐"
"$BT/zipalign" -f -p 4 "$IN" "${OUT%.apk}-aligned.apk"

echo "② 签名"
"$BT/apksigner" sign \
  --ks "$KS" --ks-key-alias "$ALIAS" \
  --ks-pass "pass:$STOREPASS" --key-pass "pass:$KEYPASS" \
  --out "$OUT" "${OUT%.apk}-aligned.apk"

echo "③ 校验"
"$BT/apksigner" verify --print-certs "$OUT" | head -6

rm -f "${OUT%.apk}-aligned.apk"
echo "✅ 产出: $OUT ($(du -h "$OUT" | cut -f1))"
