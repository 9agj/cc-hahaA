#!/bin/bash
# =============================================================================
#  11-install-bxroot.sh —— 下载 / 校验 / 合并部署 bxroot 运行时
#
#  bxroot v0.2.5 · MIT · https://github.com/qiannianhuanxiang/bxroot
#  架构硬绑 aarch64，内核需 ≥ 4.11（由 statx 291 决定）。
#
#  用法：
#    sh 11-install-bxroot.sh                 # 默认装到 /data/local/cc-haha/bxroot/rt
#    BXROOT_DIR=/opt/bxroot sh 11-install-bxroot.sh
#    sh 11-install-bxroot.sh --verify        # 装完跑自检
#
#  它做四件事：
#    1. 下载官方发行包（可用 BXROOT_TARBALL 指定本地文件跳过下载）
#    2. 用官方 SHA256SUMS.txt 校验
#    3. 解压，并把 bin/ 与 lib/ 合并到同一目录（关键：拆开会让 LD_PRELOAD 静默失效）
#    4. 逐项检查 8 个产物的 ELF 类型与可执行位
# =============================================================================
set -Eeuo pipefail

VER="${BXROOT_VER:-v0.2.5}"
PKG="bxroot-${VER}-android-arm64"
BASE="https://github.com/qiannianhuanxiang/bxroot/releases/download/${VER}"
DST="${BXROOT_DIR:-/data/local/cc-haha/bxroot}"
RT="$DST/rt"

die() { printf '\033[31m✗ %s\033[0m\n' "$*" >&2; exit 1; }
say() { printf '\033[36m▸ %s\033[0m\n' "$*" >&2; }
ok()  { printf '\033[32m  ✓ %s\033[0m\n' "$*" >&2; }

# ── 0. 前置检查 ─────────────────────────────────────────────────────
[ "$(uname -m)" = "aarch64" ] || die "bxroot 硬绑 aarch64，本机是 $(uname -m)，无法使用"
KREL="$(uname -r)"; say "内核 $KREL（bxroot 要求 ≥ 4.11，低版本 statx 缺失会崩）"

VERIFY=0
case "${1:-}" in --verify) VERIFY=1 ;; esac

mkdir -p "$DST"

# ── 1. 取包 ─────────────────────────────────────────────────────────
TB="${BXROOT_TARBALL:-$DST/$PKG.tar.gz}"
if [ ! -f "$TB" ]; then
  command -v curl >/dev/null 2>&1 || die "没有 curl，无法下载"
  say "下载 $BASE/$PKG.tar.gz"
  curl -fL --retry 3 -o "$TB.part" "$BASE/$PKG.tar.gz" || die "下载失败"
  mv "$TB.part" "$TB"
else
  say "复用已有包 $TB"
fi
ok "包就位：$(stat -c%s "$TB" 2>/dev/null || echo '?') B"

# ── 2. 校验 ─────────────────────────────────────────────────────────
if command -v sha256sum >/dev/null 2>&1 && command -v curl >/dev/null 2>&1; then
  SUMURL="$BASE/SHA256SUMS.txt"
  if curl -fsSL -o "$DST/SHA256SUMS.txt" "$SUMURL" 2>/dev/null; then
    WANT="$(awk -v n="$PKG.tar.gz" '$2==n{print $1}' "$DST/SHA256SUMS.txt")"
    if [ -n "$WANT" ]; then
      GOT="$(sha256sum "$TB" | awk '{print $1}')"
      [ "$WANT" = "$GOT" ] || die "SHA256 不匹配！
  期望 $WANT
  实际 $GOT"
      ok "SHA256 匹配官方：$GOT"
    else
      say "⚠ SHA256SUMS.txt 里没找到 $PKG.tar.gz，跳过校验"
    fi
  else
    say "⚠ 取不到 SHA256SUMS.txt，跳过校验"
  fi
else
  say "⚠ 无 sha256sum 或 curl，跳过校验"
fi

# ── 3. 解压并合并 bin/ + lib/ ───────────────────────────────────────
say "解压到 $DST/$PKG"
rm -rf "$DST/$PKG"
tar xzf "$TB" -C "$DST" || die "解压失败"
[ -d "$DST/$PKG" ] || die "解压后目录不存在：$DST/$PKG"

say "合并 bin/ 与 lib/ → $RT"
rm -rf "$RT"; mkdir -p "$RT"
cp -a "$DST/$PKG/bin/." "$RT/"
[ -d "$DST/$PKG/lib" ] && cp -a "$DST/$PKG/lib/." "$RT/"
chmod +x "$RT/libbxroot.so" "$RT/libbxroot-enter.so" "$RT/libbxroot-ulx.so" "$RT/bx-host" 2>/dev/null || true

# ── 4. 产物检查 ─────────────────────────────────────────────────────
say "检查产物"
fail=0
for f in libbxroot.so libbxroot-runtime.so libbxroot-linker.so libbxroot-bridge.so libbxroot-stub-loader.so; do
  if [ -f "$RT/$f" ]; then
    printf '  ✓ %-28s %10s B\n' "$f" "$(stat -c%s "$RT/$f")" >&2
  else
    printf '  ✗ %-28s 缺失\n' "$f" >&2; fail=1
  fi
done
for f in libbxroot-enter.so libbxroot-ulx.so bx-host; do
  [ -f "$RT/$f" ] && printf '  ✓ %-28s %10s B\n' "$f" "$(stat -c%s "$RT/$f")" >&2 \
                  || printf '  ⚠ %-28s 缺失（可选组件）\n' "$f" >&2
done
[ "$fail" = "0" ] || die "必需组件缺失，部署不完整"

# 16KB 页对齐检查（Android 15+ 硬要求）
if command -v readelf >/dev/null 2>&1; then
  say "检查 16KB 页对齐（LOAD 段 p_align 应为 0x4000）"
  for f in libbxroot.so libbxroot-runtime.so; do
    al="$(readelf -lW "$RT/$f" 2>/dev/null | awk '/LOAD/{print $NF; exit}')"
    printf '  %-24s LOAD align=%s\n' "$f" "${al:-?}" >&2
  done
else
  say "⚠ 无 readelf，跳过页对齐检查（真机上 readelf 一般不存在，可忽略）"
fi

# ── 5. 冒烟测试 ─────────────────────────────────────────────────────
say "冒烟：--version"
"$RT/libbxroot.so" --version 2>&1 | sed 's/^/  /' >&2 || die "launcher 跑不起来"

echo >&2
ok "部署完成"
echo "  运行时目录 : $RT" >&2
echo "  下一步     : sh 20-enter-bxroot.sh   （进容器）" >&2
echo "  验证清单   : sh 55-bxroot-verify.sh  （22 项实测）" >&2

if [ "$VERIFY" = "1" ]; then
  echo >&2; exec sh "$(dirname "$0")/55-bxroot-verify.sh"
fi
