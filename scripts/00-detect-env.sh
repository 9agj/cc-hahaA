#!/usr/bin/env bash
# =============================================================================
# 文件名 : 00-detect-env.sh
# 作用   : 手机端 Linux 容器环境自检，判定该走 chroot 还是 proot
# 平台   : Android（Termux / root shell / Magisk / KernelSU / APatch）
#          以及普通 Linux（用于本地验证脚本逻辑）
# 用法   : bash 00-detect-env.sh [--out <文件>] [--verbose]
# 说明   : /sdcard 是 fuseblk，无法保留可执行位，所以一律用 `bash 脚本名` 执行，
#          不要依赖 chmod +x，也不要写 ./00-detect-env.sh。
# 输出   : 1) stdout 人类可读报告，最后一行固定 MODE=chroot|proot|none
#          2) KEY='VALUE' 形式写入 $OUT_FILE，供其他脚本 source
# 退出码 : 0=可用  2=参数错  3=不可用(MODE=none)
# =============================================================================
set -Eeuo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)

OUT_FILE="$SCRIPT_DIR/env.detected"
VERBOSE=0
EXT_OVERRIDE=""

# ---------- 通用小工具（每个脚本自带一份，避免依赖外部 lib 文件丢失） ----------
die() { printf '\n✗ %s\n' "$*" >&2; exit "${2:-1}"; }
warn() { printf '! %s\n' "$*" >&2; }
ok() { printf '✓ %s\n' "$*"; }

usage() {
  cat <<'EOF'
用法: bash 00-detect-env.sh [选项]

选项:
  --out <文件>          机器可读结果写到该文件（默认: <脚本目录>/env.detected）
  --ext-storage <路径>  手动指定外置存储根（默认自动探测 /storage/emulated/0）
  --verbose             额外打印完整 df -h 与挂载摘要
  -h, --help            显示本帮助

输出约定:
  stdout 最后一行固定为  MODE=chroot  /  MODE=proot  /  MODE=none
  --out 文件是合法 shell 片段，可直接  source env.detected

退出码:
  0  环境可用（chroot 或 proot 至少一种）
  2  参数错误
  3  环境不可用（MODE=none，需先装 proot 或取得 root）
EOF
}

# 编辑距离：只用于把 --distroo 这类拼写错误猜回 --distro
lev() {
  awk -v a="$1" -v b="$2" 'BEGIN{
    la=length(a); lb=length(b);
    for(i=0;i<=la;i++) d[i,0]=i;
    for(j=0;j<=lb;j++) d[0,j]=j;
    for(i=1;i<=la;i++) for(j=1;j<=lb;j++){
      c=(substr(a,i,1)==substr(b,j,1))?0:1;
      m=d[i-1,j]+1;
      if(d[i,j-1]+1<m) m=d[i,j-1]+1;
      if(d[i-1,j-1]+c<m) m=d[i-1,j-1]+c;
      d[i,j]=m;
    }
    print d[la,lb];
  }'
}

unknown_arg() {
  local bad=$1; shift
  local best="" bestd=99 d c
  for c in "$@"; do
    d=$(lev "$bad" "$c")
    if [ "$d" -lt "$bestd" ]; then bestd=$d; best=$c; fi
  done
  if [ -n "$best" ] && [ "$bestd" -le 3 ]; then
    printf '✗ 未知参数：%s —— 你是不是想写 %s ？\n' "$bad" "$best" >&2
  else
    printf '✗ 未知参数：%s（用 --help 看全部参数）\n' "$bad" >&2
  fi
  exit 2
}

# ---------- 参数 ----------
while [ $# -gt 0 ]; do
  case "$1" in
    --out=*)         OUT_FILE=${1#*=}; shift ;;
    --out)           [ $# -ge 2 ] || die "--out 需要一个文件路径" 2; OUT_FILE=$2; shift 2 ;;
    --ext-storage=*) EXT_OVERRIDE=${1#*=}; shift ;;
    --ext-storage)   [ $# -ge 2 ] || die "--ext-storage 需要一个路径" 2; EXT_OVERRIDE=$2; shift 2 ;;
    --verbose)       VERBOSE=1; shift ;;
    -h|--help)       usage; exit 0 ;;
    --)              shift; break ;;
    -*)              unknown_arg "$1" --out --ext-storage --verbose --help ;;
    *)               die "多余的参数：$1（本脚本不接位置参数）" 2 ;;
  esac
done

# ---------- 基础探测函数 ----------
HAS_GETPROP=0
if command -v getprop >/dev/null 2>&1; then HAS_GETPROP=1;
elif [ -x /system/bin/getprop ]; then HAS_GETPROP=2; fi

gp() { # getprop 包装：不存在时安静返回空串
  local v=""
  case "$HAS_GETPROP" in
    1) v=$(getprop "$1" 2>/dev/null || true) ;;
    2) v=$(/system/bin/getprop "$1" 2>/dev/null || true) ;;
    *) v="" ;;
  esac
  printf '%s' "$v"
}

detect_ext_storage() {
  local d
  if [ -n "$EXT_OVERRIDE" ] && [ -d "$EXT_OVERRIDE" ]; then printf '%s' "$EXT_OVERRIDE"; return 0; fi
  if [ -n "${EXTERNAL_STORAGE:-}" ] && [ -d "${EXTERNAL_STORAGE}" ]; then printf '%s' "$EXTERNAL_STORAGE"; return 0; fi
  for d in /storage/emulated/0 /sdcard /storage/self/primary; do
    if [ -d "$d" ]; then printf '%s' "$d"; return 0; fi
  done
  printf '%s' ""
}

# 真的调用一次 chroot(2)：只要没有 CAP_SYS_CHROOT 就会 EPERM。
# 不能只看 `chroot --help`——二进制存在 ≠ 有权限；proot 里更会骗过 help 检查。
probe_chroot() {
  local bin=$1 t
  [ -n "$bin" ] || { printf '0'; return 0; }
  for t in /system/bin/true /bin/true /usr/bin/true; do
    [ -x "$t" ] || continue
    if "$bin" / "$t" >/dev/null 2>&1; then printf '1'; return 0; fi
  done
  # 没有 true 时用 sh -c 兜底
  if [ -x /bin/sh ] && "$bin" / /bin/sh -c 'exit 0' >/dev/null 2>&1; then printf '1'; return 0; fi
  printf '0'
}

# 真挂一次再卸掉。注意：proot 会伪造 mount 成功，所以本项只能作为
# “chroot 模式”的必要条件之一，最终判定还要叠加 probe_chroot 的结果。
probe_bind() {
  local base src dst rc=0
  base=$(mktemp -d 2>/dev/null) || base=""
  if [ -z "$base" ]; then
    base="${TMPDIR:-/data/local/tmp}/cc-haha-probe.$$"
    mkdir -p "$base" 2>/dev/null || { printf '0'; return 0; }
  fi
  src="$base/src"; dst="$base/dst"
  mkdir -p "$src" "$dst" 2>/dev/null || { rm -rf "$base"; printf '0'; return 0; }
  printf 'probe\n' > "$src/f" 2>/dev/null || { rm -rf "$base"; printf '0'; return 0; }
  if mount --bind "$src" "$dst" 2>/dev/null; then
    if [ "$(cat "$dst/f" 2>/dev/null || true)" = "probe" ]; then rc=1; fi
    umount "$dst" 2>/dev/null || umount -l "$dst" 2>/dev/null || true
  fi
  rm -rf "$base" 2>/dev/null || true
  printf '%s' "$rc"
}

free_mb_of() { # 某路径所在分区剩余 MB；拿不到返回空
  local p=$1
  [ -n "$p" ] || { printf ''; return 0; }
  while [ ! -d "$p" ] && [ "$p" != "/" ]; do p=$(dirname -- "$p"); done
  df -Pm "$p" 2>/dev/null | awk 'NR==2{print $4}' || true
}

# ---------- 探测 ----------
DETECT_TIME=$(date '+%Y-%m-%d %H:%M:%S%z' 2>/dev/null || echo unknown)
DEVICE_MODEL=$(gp ro.product.model)
ANDROID_VERSION=$(gp ro.build.version.release)
ANDROID_SDK=$(gp ro.build.version.sdk)
ABI=$(gp ro.product.cpu.abi)
MANUFACTURER=$(gp ro.product.manufacturer)

if [ -z "$ANDROID_VERSION" ] && [ -f /system/build.prop ]; then
  ANDROID_VERSION=$(sed -n 's/^ro\.build\.version\.release=//p' /system/build.prop 2>/dev/null | head -1 || true)
fi

# ABI -> 通用架构名
case "$ABI" in
  arm64-v8a|arm64|aarch64) ARCH=arm64 ;;
  armeabi-v7a|armv7l|armhf) ARCH=armhf ;;
  x86_64|x86-64) ARCH=amd64 ;;
  x86) ARCH=i386 ;;
  *) ARCH=$(uname -m 2>/dev/null || echo unknown) ;;
esac

SELINUX="unknown"
for ge in getenforce /system/bin/getenforce; do
  if command -v "$ge" >/dev/null 2>&1 || [ -x "$ge" ]; then
    v=$("$ge" 2>/dev/null | head -1 || true)
    if [ -n "$v" ]; then SELINUX=$v; break; fi
  fi
done
if [ "$SELINUX" = "unknown" ] && [ -r /sys/fs/selinux/enforce ]; then
  case "$(cat /sys/fs/selinux/enforce 2>/dev/null)" in
    1) SELINUX=Enforcing ;; 0) SELINUX=Permissive ;;
  esac
fi

IS_ROOT=0; [ "$(id -u)" = "0" ] && IS_ROOT=1

SU_WORKS=0
if [ "$IS_ROOT" = "1" ]; then
  SU_WORKS=1
elif command -v su >/dev/null 2>&1; then
  # 必须带 timeout：某些 su 会在等授权弹窗时永久阻塞
  if su_out=$(timeout 10 su -c id 2>/dev/null); then
    case "$su_out" in uid=0*) SU_WORKS=1 ;; esac
  fi
fi

ROOT_MANAGER=""
[ -d /data/adb/magisk ] && ROOT_MANAGER="${ROOT_MANAGER}magisk,"
[ -d /data/adb/ksu ]    && ROOT_MANAGER="${ROOT_MANAGER}kernelsu,"
[ -d /data/adb/ap ]     && ROOT_MANAGER="${ROOT_MANAGER}apatch,"
if command -v magisk >/dev/null 2>&1; then
  mv=$(magisk -v 2>/dev/null | head -1 || true)
  [ -n "$mv" ] && ROOT_MANAGER="${ROOT_MANAGER}magisk-cli(${mv}),"
fi
if command -v ksud >/dev/null 2>&1; then
  kv=$(ksud -V 2>/dev/null | head -1 || true)
  [ -n "$kv" ] && ROOT_MANAGER="${ROOT_MANAGER}kernelsu-cli(${kv}),"
fi
ROOT_MANAGER=${ROOT_MANAGER%,}
[ -n "$ROOT_MANAGER" ] || ROOT_MANAGER=none

CHROOT_BIN=""
for c in /system/bin/chroot /usr/sbin/chroot /usr/bin/chroot /sbin/chroot; do
  if [ -x "$c" ]; then CHROOT_BIN=$c; break; fi
done
if [ -z "$CHROOT_BIN" ]; then CHROOT_BIN=$(command -v chroot 2>/dev/null || true); fi

CHROOT_WORKS=0; [ "$IS_ROOT" = "1" ] && CHROOT_WORKS=$(probe_chroot "$CHROOT_BIN")

BIND_MOUNT_WORKS=0; [ "$IS_ROOT" = "1" ] && BIND_MOUNT_WORKS=$(probe_bind)

PROOT_BIN=$(command -v proot 2>/dev/null || true)
if [ -z "$PROOT_BIN" ] && [ -x "$HOME/.local/bin/proot" ]; then PROOT_BIN="$HOME/.local/bin/proot"; fi
if [ -z "$PROOT_BIN" ] && [ -x "${PREFIX:-/nonexistent}/bin/proot" ]; then PROOT_BIN="${PREFIX}/bin/proot"; fi
PROOT_VERSION=""
# proot --version 先打 ASCII 横幅，版本号要单独抓，不能取第一行
[ -n "$PROOT_BIN" ] && PROOT_VERSION=$(timeout 5 "$PROOT_BIN" --version 2>/dev/null \
  | grep -oE '[0-9]+\.[0-9]+(\.[0-9]+)?' | head -1 || true)

TERMUX=0
[ -d /data/data/com.termux ] && TERMUX=1
case "${PREFIX:-}" in *com.termux*) TERMUX=1 ;; esac

# 是否已经身在某个容器里（proot/chroot）。在容器里再套一层没有意义。
IN_CONTAINER=0
if [ -n "${PROOT_TMP_DIR:-}" ]; then IN_CONTAINER=1; fi
if [ -z "${CC_HAHA_CONTAINER:-}" ] && grep -q '^TracerPid:[[:space:]]*[1-9]' /proc/self/status 2>/dev/null; then
  IN_CONTAINER=1
fi
[ -n "${CC_HAHA_CONTAINER:-}" ] && IN_CONTAINER=1

EXTERNAL_STORAGE=$(detect_ext_storage)

# 容器根目录必须放在“可执行 + 可 chown”的文件系统上：
#   root    -> /data/local/cc-haha/rootfs/...   （可执行、支持属主）
#   Termux  -> $HOME/cc-haha/rootfs/...
#   其它    -> 外置存储（会丢可执行位，仅作兜底并明确警告）
if [ "$IS_ROOT" = "1" ] && [ -d /data ] && [ -w /data ]; then
  BASE_STATE_DIR=/data/local/cc-haha
elif [ -n "${HOME:-}" ] && [ -w "${HOME}" ] && [ "$HOME" != "/" ]; then
  BASE_STATE_DIR="$HOME/cc-haha"
elif [ -n "$EXTERNAL_STORAGE" ]; then
  BASE_STATE_DIR="$EXTERNAL_STORAGE/cc-haha"
else
  BASE_STATE_DIR="${TMPDIR:-/tmp}/cc-haha"
fi
DEFAULT_ROOTFS="$BASE_STATE_DIR/rootfs/ubuntu-24.04-${ARCH}"

FREE_MB=$(free_mb_of "$BASE_STATE_DIR")
[ -n "$FREE_MB" ] || FREE_MB="unknown"

# ---------- 决策 ----------
MODE=none
MODE_CODE=none
MODE_HUMAN="无可用方案"

if [ "$IS_ROOT" = "1" ]; then
  if [ "$CHROOT_WORKS" = "1" ] && [ "$BIND_MOUNT_WORKS" = "1" ]; then
    MODE=chroot; MODE_CODE="root+chroot+bind"
    MODE_HUMAN="uid=0，chroot(2) 实测可用，bind mount 实测可用 → 走 chroot（性能最好）"
  elif [ "$CHROOT_WORKS" = "1" ] && [ "$BIND_MOUNT_WORKS" = "0" ]; then
    MODE_CODE="no-bind"
    MODE_HUMAN="uid=0 且能 chroot，但 bind mount 失败；容器里没有 /proc 和 /dev 基本没法跑，"
    MODE_HUMAN+="退回 proot（若装了）"
    [ -n "$PROOT_BIN" ] && MODE=proot
  else
    MODE_CODE="chroot-blocked"
    MODE_HUMAN="uid=0 但 chroot(2) 被拒（多半是 SELinux 或缺少 CAP_SYS_CHROOT），退回 proot"
    [ -n "$PROOT_BIN" ] && MODE=proot
  fi
else
  if [ -n "$PROOT_BIN" ]; then
    MODE=proot; MODE_CODE="no-root+proot"
    MODE_HUMAN="非 root，但已有 proot → 走 proot（ptrace 模拟，性能有损失）"
  else
    MODE_CODE="no-root+no-proot"
    MODE_HUMAN="非 root 且找不到 proot；请先 pkg install proot（Termux）"
  fi
fi

# ---------- 人类可读报告 ----------
printf '\n'
printf '═══ cc-haha 手机容器环境自检 ═══\n'
printf '时间        : %s\n' "$DETECT_TIME"
printf '设备        : %s %s\n' "${MANUFACTURER:-unknown}" "${DEVICE_MODEL:-unknown}"
printf 'Android     : %s (SDK %s)\n' "${ANDROID_VERSION:-unknown}" "${ANDROID_SDK:-unknown}"
printf 'ABI / 架构  : %s / %s\n' "${ABI:-unknown}" "$ARCH"
printf 'SELinux     : %s\n' "$SELINUX"
printf 'Termux      : %s\n' "$([ "$TERMUX" = 1 ] && echo 是 || echo 否)"
printf '已在容器内  : %s\n' "$([ "$IN_CONTAINER" = 1 ] && echo 是 || echo 否)"
printf '\n'

printf '── root ──\n'
printf 'uid=0       : %s\n' "$([ "$IS_ROOT" = 1 ] && echo 是 || echo 否)"
printf 'su -c id    : %s\n' "$([ "$SU_WORKS" = 1 ] && echo 可用 || echo 不可用)"
printf 'Root 方案   : %s\n' "$ROOT_MANAGER"
printf '\n'

printf '── chroot ──\n'
printf 'chroot 二进制: %s\n' "${CHROOT_BIN:-未找到}"
printf 'chroot 实测  : %s\n' "$([ "$CHROOT_WORKS" = 1 ] && echo 成功 || echo 失败)"
printf 'bind mount   : %s\n' "$([ "$BIND_MOUNT_WORKS" = 1 ] && echo 成功 || echo 失败)"
printf '\n'

printf '── proot ──\n'
printf 'proot 路径   : %s\n' "${PROOT_BIN:-未找到}"
printf 'proot 版本   : %s\n' "${PROOT_VERSION:-n/a}"
printf '\n'

printf '── 存储 ──\n'
printf '外置存储     : %s\n' "${EXTERNAL_STORAGE:-未找到}"
printf '状态/根目录  : %s\n' "$BASE_STATE_DIR"
printf '默认 rootfs  : %s\n' "$DEFAULT_ROOTFS"
printf '剩余空间     : %s MB\n' "$FREE_MB"
for p in / /data "$EXTERNAL_STORAGE" "$BASE_STATE_DIR"; do
  [ -n "$p" ] && [ -d "$p" ] || continue
  line=$(df -h "$p" 2>/dev/null | awk 'NR==2{printf "总 %s / 可用 %s / 已用 %s", $2, $4, $5}' || true)
  [ -n "$line" ] && printf '  %-28s %s\n' "$p" "$line"
done
if [ "$VERBOSE" = "1" ]; then
  printf '\n── df -h 全量 ──\n'
  df -h 2>/dev/null || true
fi
printf '\n'

printf '── 结论 ──\n'
printf '%s\n' "$MODE_HUMAN"
case "$MODE" in
  chroot) printf '建议：bash 10-bootstrap-rootfs.sh --dest "%s"  然后  bash 20-enter-chroot.sh\n' "$DEFAULT_ROOTFS" ;;
  proot)  printf '建议：bash 10-bootstrap-rootfs.sh --dest "%s"  然后  bash 21-enter-proot.sh\n' "$DEFAULT_ROOTFS" ;;
  none)   printf '建议：Termux 里执行  pkg install proot  ，或给手机 root 后重跑本脚本\n' ;;
esac
printf '\n'

# ---------- 机器可读结果 ----------
put() { # key value —— 值里的单引号做 shell 转义，保证可 source
  local k=$1 v=${2-}
  v=${v//\'/\'\\\'\'}
  printf "%s='%s'\n" "$k" "$v" >> "$OUT_FILE.tmp"
}

mkdir -p "$(dirname -- "$OUT_FILE")" 2>/dev/null || true
: > "$OUT_FILE.tmp"
{
  printf '# 由 00-detect-env.sh 于 %s 生成；可直接 source\n' "$DETECT_TIME"
  printf '# MODE_CODE 是可编程判断的原因码，MODE 是三选一的最终结论\n'
} >> "$OUT_FILE.tmp"

put DETECT_TIME       "$DETECT_TIME"
put DEVICE_MODEL      "$DEVICE_MODEL"
put MANUFACTURER      "$MANUFACTURER"
put ANDROID_VERSION   "$ANDROID_VERSION"
put ANDROID_SDK       "$ANDROID_SDK"
put ABI               "$ABI"
put ARCH              "$ARCH"
put SELINUX           "$SELINUX"
put IS_ROOT           "$IS_ROOT"
put SU_WORKS          "$SU_WORKS"
put ROOT_MANAGER      "$ROOT_MANAGER"
put CHROOT_BIN        "$CHROOT_BIN"
put CHROOT_WORKS      "$CHROOT_WORKS"
put BIND_MOUNT_WORKS  "$BIND_MOUNT_WORKS"
put PROOT_BIN         "$PROOT_BIN"
put PROOT_VERSION     "$PROOT_VERSION"
put TERMUX            "$TERMUX"
put IN_CONTAINER      "$IN_CONTAINER"
put EXTERNAL_STORAGE  "$EXTERNAL_STORAGE"
put BASE_STATE_DIR    "$BASE_STATE_DIR"
put DEFAULT_ROOTFS    "$DEFAULT_ROOTFS"
put FREE_MB           "$FREE_MB"
put MODE              "$MODE"
put MODE_CODE         "$MODE_CODE"

mv -f "$OUT_FILE.tmp" "$OUT_FILE" 2>/dev/null || {
  warn "无法写入 $OUT_FILE（外置存储只读？），结果只在屏幕上了"
  rm -f "$OUT_FILE.tmp" 2>/dev/null || true
}

printf '结果已写入: %s\n' "$OUT_FILE"
printf 'MODE=%s\n' "$MODE"

[ "$MODE" = "none" ] && exit 3
exit 0
