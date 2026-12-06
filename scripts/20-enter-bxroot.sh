#!/bin/bash
# =============================================================================
#  20-enter-bxroot.sh —— 进入 bxroot 容器（替代 20-enter-chroot.sh / 21-enter-proot.sh）
#
#  bxroot v0.2.5 · MIT · https://github.com/qiannianhuanxiang/bxroot
#  LD_PRELOAD 用户态路径翻译：不需要 root / chroot / mount / ptrace。
#
#  用法：
#    sh 20-enter-bxroot.sh                       # 进交互 shell
#    sh 20-enter-bxroot.sh /bin/bash -lc 'id'    # 跑单条命令
#    sh 20-enter-bxroot.sh --extra-bind /sdcard:/mnt/sdcard /bin/sh
#
#  环境变量：
#    BXROOT_RT     运行时目录（默认 /data/local/cc-haha/bxroot/rt）
#    BXROOT_ROOTFS rootfs（默认 /data/local/cc-haha/rootfs/u24-test）
#    BXROOT_WORKDIR guest 工作目录（默认 /root）
#    BXROOT_EXTRA_BINDS 额外 bind，空格分隔的 host:guest[:ro] 列表
# =============================================================================
set -Eeuo pipefail

RT="${BXROOT_RT:-/data/local/cc-haha/bxroot/rt}"
ROOTFS="${BXROOT_ROOTFS:-/data/local/cc-haha/rootfs/u24-test}"
WORKDIR="${BXROOT_WORKDIR:-/root}"
LAUNCHER="$RT/libbxroot.so"

die() { printf '\033[31m✗ %s\033[0m\n' "$*" >&2; exit 1; }
say() { printf '\033[36m▸ %s\033[0m\n' "$*" >&2; }

# ── 1. 运行时完整性自检 ──────────────────────────────────────────────
[ -x "$LAUNCHER" ] || die "launcher 不存在或不可执行: $LAUNCHER
  修复：sh 11-install-bxroot.sh   或者手动解压发行包后把 bin/ 与 lib/ 合并"

# 关键：bin/ 与 lib/ 必须合并到同一目录，否则 launcher 找不到兄弟库，
# LD_PRELOAD 会静默失败（命令照样跑，但路径翻译不生效 —— 最阴的坑）。
missing=""
for f in libbxroot-runtime.so libbxroot-linker.so libbxroot-bridge.so libbxroot-stub-loader.so; do
  [ -f "$RT/$f" ] || missing="$missing $f"
done
[ -z "$missing" ] || die "运行时目录缺组件:$missing
  bxroot 发行包把 bin/ 与 lib/ 分开装，必须合并。见 docs/00-总交接文档.md 第 7.5 节"

[ -d "$ROOTFS" ] || die "rootfs 不存在: $ROOTFS（先跑 10-bootstrap-rootfs.sh）"
[ -x "$ROOTFS/bin/sh" ] || die "rootfs 里没有 /bin/sh，可能没解压完整: $ROOTFS"

# ── 2. 参数解析 ─────────────────────────────────────────────────────
EXTRA_BINDS="${BXROOT_EXTRA_BINDS:-}"
while [ $# -gt 0 ]; do
  case "$1" in
    --extra-bind) [ $# -ge 2 ] || die "--extra-bind 需要参数"; EXTRA_BINDS="$EXTRA_BINDS $2"; shift 2 ;;
    --rootfs)     [ $# -ge 2 ] || die "--rootfs 需要参数";     ROOTFS="$2";  shift 2 ;;
    --workdir)    [ $# -ge 2 ] || die "--workdir 需要参数";    WORKDIR="$2"; shift 2 ;;
    --dry-run)    DRY=1; shift ;;
    -h|--help)    sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    --)           shift; break ;;
    *)            break ;;
  esac
done
DRY="${DRY:-0}"

# ── 3. 组装参数 ─────────────────────────────────────────────────────
# 先存用户参数 —— 下面的 set -- 会覆盖位置参数，不存就丢（这是个真踩过的 bug）
USER_ARGS=("$@")
#  -0  fakeroot（guest 看到 uid=0）
#  -l  link2symlink（Android 应用目录被 SELinux 禁 link(2)，强烈建议常开）
#  --kill-on-exit  退出时清掉容器内残留进程（launcher 作 subreaper）
set -- -r "$ROOTFS" -0 -l --kill-on-exit -w "$WORKDIR" \
       -b /dev:/dev -b /proc:/proc -b /sys:/sys

# 额外 bind（注意：-w 指向 bind 目标时会 chdir 失败，见第 7.5 节坑 1）
for b in $EXTRA_BINDS; do
  set -- "$@" -b "$b"
done

# 宿主上若有 /sdcard 且需要共享文件，显式打开（默认不 bind，安全性考虑）
if [ "${BXROOT_BIND_SDCARD:-0}" = "1" ]; then
  set -- "$@" -b /sdcard:/mnt/sdcard
fi

if [ ${#USER_ARGS[@]} -eq 0 ]; then
  set -- "$@" /bin/bash -l
else
  set -- "$@" "${USER_ARGS[@]}"
fi

# ── 4. 执行 ─────────────────────────────────────────────────────────
# 必须清掉宿主 CA 变量，否则容器内 curl/apt 报：
#   curl: (77) error setting certificate file: /usr/local/share/dsha/ca-certificates.crt
if [ "$DRY" = "1" ]; then
  say "DRY-RUN，将执行："
  printf '  env -u CURL_CA_BUNDLE ... %s' "$LAUNCHER"
  for a in "$@"; do printf ' %s' "$a"; done
  printf '\n' 
  exit 0
fi

say "rootfs=$ROOTFS  workdir=$WORKDIR  runtime=$RT"
exec env -u CURL_CA_BUNDLE -u SSL_CERT_FILE -u REQUESTS_CA_BUNDLE -u NODE_EXTRA_CA_CERTS \
  "$LAUNCHER" "$@"
