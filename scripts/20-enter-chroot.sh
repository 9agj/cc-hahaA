#!/usr/bin/env bash
# =============================================================================
# 文件名 : 20-enter-chroot.sh
# 作用   : root 模式进入 Linux 容器（真 chroot，性能最好）
# 平台   : 已 root 的 Android（Magisk / KernelSU / APatch）+ 本脚本的 rootfs
# 用法   : bash 20-enter-chroot.sh --rootfs <目录> [--cmd "命令"]
# 前置   : uid=0；chroot(2) 可用；能 mount --bind
# 说明   : 进入前会挂 /proc /sys /dev /dev/pts /dev/shm 和外置存储，
#          退出（含 Ctrl-C、报错、kill）时一定会卸载，见 cleanup()。
# 退出码 : 透传容器内命令的退出码；参数错=2；前置不满足=4
# =============================================================================
set -Eeuo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
PROG=$(basename -- "${BASH_SOURCE[0]}")

# 重进命名空间时要原样把参数带过去，所以先留一份
ORIG_ARGS=("$@")

ROOTFS=""
CMD=""
WANT_SDCARD=1
SDCARD_SRC=""
FORCE_DNS=0
NO_UNSHARE=0
EXTRA_BINDS=()

# 用法：die "消息" [退出码]  —— 之前用 "$*" 会把退出码也打进消息里，已修
die() { local msg=$1 rc=${2:-1}; printf '\n✗ %s\n' "$msg" >&2; exit "$rc"; }
warn() { printf '! %s\n' "$*" >&2; }
info() { printf '· %s\n' "$*"; }

usage() {
  cat <<'EOF'
用法: bash 20-enter-chroot.sh --rootfs <目录> [选项]

必选:
  --rootfs <目录>       10-bootstrap-rootfs.sh 展开出来的 rootfs

可选项:
  --cmd "命令"          非交互执行一条命令后退出（退出码透传）
  --no-sdcard           不把外置存储挂到容器内 /mnt/sdcard
  --sdcard <路径>       指定外置存储源（默认自动探测 /storage/emulated/0）
  -b, --bind <源:目标>  额外 bind 一块目录，可重复，例如 -b /data/x:/opt/x
  --force-dns           强制重写容器内 /etc/resolv.conf
  --no-unshare          不创建私有 mount namespace（默认会尽量创建）
  -h, --help            显示本帮助

说明:
  默认先用 `unshare -m` 把挂载关进私有命名空间：这样即使进程被 kill -9，
  挂载点也会随命名空间消失，不会把手机的挂载表搞脏。
  如果内核/容器不支持 unshare，则退回“本命名空间挂载 + trap 清理”。

例子:
  bash 20-enter-chroot.sh --rootfs /data/local/cc-haha/rootfs/u24
  bash 20-enter-chroot.sh --rootfs /data/local/cc-haha/rootfs/u24 --cmd "uname -a"

退出码: 透传容器内命令；2=参数错；4=前置条件不满足
EOF
}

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

while [ $# -gt 0 ]; do
  case "$1" in
    --rootfs=*)   ROOTFS=${1#*=}; shift ;;
    --rootfs)     [ $# -ge 2 ] || die "--rootfs 需要目录" 2; ROOTFS=$2; shift 2 ;;
    --cmd=*)      CMD=${1#*=}; shift ;;
    --cmd)        [ $# -ge 2 ] || die "--cmd 需要命令字符串" 2; CMD=$2; shift 2 ;;
    --dry-run)    DRY_RUN=1; shift ;;
    --sdcard=*)   SDCARD_SRC=${1#*=}; shift ;;
    --sdcard)     [ $# -ge 2 ] || die "--sdcard 需要路径" 2; SDCARD_SRC=$2; shift 2 ;;
    --bind=*)     EXTRA_BINDS+=("${1#*=}"); shift ;;
    -b|--bind)    [ $# -ge 2 ] || die "--bind 需要 源:目标" 2; EXTRA_BINDS+=("$2"); shift 2 ;;
    --no-sdcard)  WANT_SDCARD=0; shift ;;
    --force-dns)  FORCE_DNS=1; shift ;;
    --no-unshare) NO_UNSHARE=1; shift ;;
    -h|--help)    usage; exit 0 ;;
    --)           shift; break ;;
    -*)           unknown_arg "$1" --rootfs --cmd --sdcard --bind --no-sdcard \
                    --force-dns --no-unshare --help ;;
    *)            die "多余的参数：$1（本脚本不接位置参数）" 2 ;;
  esac
done

# 省略 --rootfs 时，读 00-detect-env.sh 留下的 env.detected 里的默认值。
# 这就是 00 那份"既能看又能被 source"的约定落地的地方。
if [ -z "$ROOTFS" ] && [ -f "$SCRIPT_DIR/env.detected" ]; then
  # 只取需要的两个键，不用 source：避免被意外变量污染
  ROOTFS=$(sed -n "s/^DEFAULT_ROOTFS='\{0,1\}\([^']*\)'\{0,1\}/\1/p" "$SCRIPT_DIR/env.detected" | head -1)
  [ -n "$ROOTFS" ] && info "从 env.detected 取默认 rootfs：$ROOTFS"
fi
[ -n "$ROOTFS" ] || die "必须给 --rootfs（可先跑 00-detect-env.sh 看默认值）" 2
ROOTFS=${ROOTFS%/}

# ---------- 前置换算 ----------
# 不要在非 root 下跑：chroot(2) 需要 CAP_SYS_CHROOT，失败信息很难懂，
# 不如在这里直接说清楚该用 21-enter-proot.sh。
[ "$(id -u)" = "0" ] || die "需要 root（uid=0）。无 root 请用: bash 21-enter-proot.sh --rootfs \"$ROOTFS\"" 4

[ -d "$ROOTFS" ] || die "rootfs 目录不存在：$ROOTFS" 4
[ -x "$ROOTFS/bin/bash" ] || [ -x "$ROOTFS/bin/sh" ] || \
  die "rootfs 里没有 /bin/bash 或 /bin/sh，可能没展开成功：$ROOTFS" 4

CHROOT_BIN=$(command -v chroot 2>/dev/null || true)
[ -n "$CHROOT_BIN" ] || { [ -x /system/bin/chroot ] && CHROOT_BIN=/system/bin/chroot; }
[ -n "$CHROOT_BIN" ] || die "找不到 chroot 命令（Android 上应在 /system/bin/chroot）" 4

# 真跑一次 chroot，确认不是“二进制在但权限没有”
if ! "$CHROOT_BIN" "$ROOTFS" /bin/true >/dev/null 2>&1; then
  if ! "$CHROOT_BIN" "$ROOTFS" /bin/sh -c 'exit 0' >/dev/null 2>&1; then
    die "chroot(2) 实测失败（SELinux 拦截或缺少 CAP_SYS_CHROOT）。请改用: bash 21-enter-proot.sh --rootfs \"$ROOTFS\"" 4
  fi
fi

# ---------- 私有 mount namespace ----------
# 为什么：Android 的挂载是全局可见的。如果脚本被 kill -9，trap 不会执行，
# 残留的 /proc、/dev bind 会一直挂在 rootfs 里，下次进入可能诡异失败。
# 用 unshare -m 后，命名空间销毁时挂载自动消失。
if [ "${CC_HAHA_MNTNS:-0}" != "1" ] && [ "$NO_UNSHARE" != "1" ]; then
  if command -v unshare >/dev/null 2>&1 && unshare -m true >/dev/null 2>&1; then
    export CC_HAHA_MNTNS=1
    # 注意：此时 $@ 已经被参数解析消耗光了，必须用 ORIG_ARGS
    if unshare -m --propagation private true >/dev/null 2>&1; then
      exec unshare -m --propagation private "$BASH" "$SCRIPT_DIR/$PROG" "${ORIG_ARGS[@]}"
    else
      exec unshare -m "$BASH" "$SCRIPT_DIR/$PROG" "${ORIG_ARGS[@]}"
    fi
  else
    warn "unshare -m 不可用，退回本命名空间挂载（异常退出可能残留挂载点）"
  fi
fi

# ---------- 外置存储 ----------
if [ -z "$SDCARD_SRC" ]; then
  for d in "${EXTERNAL_STORAGE:-}" /storage/emulated/0 /sdcard /storage/self/primary; do
    if [ -n "$d" ] && [ -d "$d" ]; then SDCARD_SRC=$d; break; fi
  done
fi

# ---------- 容器内基础设施 ----------
# /proc 没挂时 ps/top/free 全部报错；/dev 没挂时连 /dev/null 都没有，
# 任何重定向都会失败。这两件事必须在 chroot 之前做好。
for d in proc sys dev dev/pts dev/shm tmp run root mnt mnt/sdcard; do
  mkdir -p "$ROOTFS/$d" 2>/dev/null || true
done
chmod 1777 "$ROOTFS/tmp" 2>/dev/null || true
chmod 755 "$ROOTFS/dev" "$ROOTFS/dev/pts" "$ROOTFS/dev/shm" 2>/dev/null || true

# DNS：容器里没有 systemd-resolved，resolv.conf 为空就等于没网。
RESOLV="$ROOTFS/etc/resolv.conf"
if [ "$FORCE_DNS" = "1" ] || [ ! -s "$RESOLV" ]; then
  [ -L "$RESOLV" ] && rm -f "$RESOLV" 2>/dev/null || true
  cat > "$RESOLV" <<'EOF'
# 由 20-enter-chroot.sh 维护
nameserver 223.5.5.5
nameserver 8.8.8.8
options timeout:2 attempts:2
EOF
fi

# hosts：缺 127.0.0.1 localhost 时，很多程序解析 localhost 会卡住或失败
if [ ! -f "$ROOTFS/etc/hosts" ] || ! grep -q '127\.0\.0\.1' "$ROOTFS/etc/hosts" 2>/dev/null; then
  cat > "$ROOTFS/etc/hosts" <<'EOF'
127.0.0.1   localhost
127.0.1.1   cc-haha
::1         localhost ip6-localhost ip6-loopback
EOF
fi

# ---------- 挂载与清理 ----------
MOUNTS=()
DRY_RUN=${DRY_RUN:-0}

# 卸载必须“永不让脚本提前退出”：cleanup 里全程 set +e，逐个 -l 兜底。
# 这里不能用 ${MOUNTS[@]} 直接遍历（空数组 + set -u 在老 bash 会炸）。
cleanup() {
  local rc=$?
  set +e
  trap - EXIT INT TERM HUP
  local i m
  for (( i=${#MOUNTS[@]}-1; i>=0; i-- )); do
    m=${MOUNTS[i]}
    [ -n "$m" ] || continue
    umount "$m" 2>/dev/null || umount -l "$m" 2>/dev/null || true
  done
  MOUNTS=()
  exit "$rc"
}
trap cleanup EXIT INT TERM HUP

add_mount() { # $1=挂载点；挂载失败只告警，不中断（尽量把容器跑起来）
  MOUNTS+=("$1")
}

mount_one() { # $1=类型(proc|bind|devpts|tmpfs) $2=源 $3=目标 $4..=额外参数
  local kind=$1 src=$2 dst=$3; shift 3
  if [ "$DRY_RUN" = 1 ]; then
    printf '  [dry-run] %-7s %-24s -> %s\n' "$kind" "${src:-<none>}" "$dst"
    return 0
  fi
  case "$kind" in
    proc)   mount -t proc proc "$dst" "$@" 2>/dev/null && return 0 ;;
    sysfs)  mount -t sysfs sysfs "$dst" "$@" 2>/dev/null && return 0 ;;
    bind)   mount --bind "$src" "$dst" "$@" 2>/dev/null && return 0 ;;
    devpts) mount -t devpts -o newinstance,gid=5,mode=620 devpts "$dst" 2>/dev/null && return 0 ;;
    tmpfs)  mount -t tmpfs -o size=64m,mode=1777 tmpfs "$dst" 2>/dev/null && return 0 ;;
  esac
  warn "挂载失败：$kind $src -> $dst"
  return 1
}

# /proc：ps/top 依赖；bun 也会读 /proc/self/*
if mount_one proc proc "$ROOTFS/proc"; then add_mount "$ROOTFS/proc"; else
  # 少数 SELinux 策略下 proc 挂不上，但 bind host 的 /proc 可以
  if mount_one bind /proc "$ROOTFS/proc"; then add_mount "$ROOTFS/proc"; fi
fi

# /sys：网卡、温度、部分传感器信息；bind 比 sysfs 更宽容
if mount_one sysfs sysfs "$ROOTFS/sys"; then add_mount "$ROOTFS/sys"; else
  if mount_one bind /sys "$ROOTFS/sys"; then add_mount "$ROOTFS/sys"; fi
fi

# /dev：直接把 Android 的 /dev 搬进去，/dev/null、/dev/urandom、binder 都有了
if mount_one bind /dev "$ROOTFS/dev"; then
  add_mount "$ROOTFS/dev"
  # devpts 单独挂：/dev 的 bind 不含子挂载，容器里没有 pts 就没法开新终端
  if mount_one devpts "" "$ROOTFS/dev/pts"; then
    add_mount "$ROOTFS/dev/pts"
  elif mount_one bind /dev/pts "$ROOTFS/dev/pts"; then
    add_mount "$ROOTFS/dev/pts"
  fi
  # /dev/shm：Chromium/Node 的共享内存，缺了会退化甚至崩
  if mount_one tmpfs "" "$ROOTFS/dev/shm"; then
    add_mount "$ROOTFS/dev/shm"
  elif [ -d /dev/shm ] && mount_one bind /dev/shm "$ROOTFS/dev/shm"; then
    add_mount "$ROOTFS/dev/shm"
  fi
else
  # 兜底：自己造设备节点（mknod 可能静默失败，必须回读确认）
  warn "无法 bind /dev，尝试在 rootfs 内创建设备节点"
  for spec in "null:1:3" "zero:1:5" "random:1:8" "urandom:1:9" "tty:5:0"; do
    name=${spec%%:*}; rest=${spec#*:}; maj=${rest%%:*}; min=${rest##*:}
    [ -e "$ROOTFS/dev/$name" ] && continue
    mknod "$ROOTFS/dev/$name" c "$maj" "$min" 2>/dev/null || true
    chmod 666 "$ROOTFS/dev/$name" 2>/dev/null || true
  done
fi

# dry-run 时什么都还没挂，这个检查会误报，跳过
if [ "$DRY_RUN" != 1 ] && [ ! -e "$ROOTFS/dev/null" ]; then
  warn "容器内 /dev/null 仍不存在——程序重定向会报错，请检查 SELinux 是否拦截了 bind mount"
fi

# 外置存储
if [ "$WANT_SDCARD" = "1" ] && [ -n "$SDCARD_SRC" ] && [ -d "$SDCARD_SRC" ]; then
  if mount_one bind "$SDCARD_SRC" "$ROOTFS/mnt/sdcard"; then
    add_mount "$ROOTFS/mnt/sdcard"
  fi
fi

# 额外 bind
if [ "${#EXTRA_BINDS[@]}" -gt 0 ]; then
for spec in "${EXTRA_BINDS[@]}"; do
  src=${spec%%:*}; dst=${spec#*:}
  if [ -z "$src" ] || [ -z "$dst" ] || [ "$src" = "$dst" ]; then
    warn "忽略非法 --bind：$spec（格式 源:目标）"
    continue
  fi
  mkdir -p "$ROOTFS$dst" 2>/dev/null || true
  if mount_one bind "$src" "$ROOTFS$dst"; then add_mount "$ROOTFS$dst"; fi
done
fi

# ---------- 进入 ----------
TERM_VAL=${TERM:-xterm-256color}
BASE_PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

run_in_container() {
  if [ -x "$ROOTFS/usr/bin/env" ]; then
    # env -i：清掉 Android 的 ANDROID_*、LD_* 等变量，避免污染容器
    "$CHROOT_BIN" "$ROOTFS" /usr/bin/env -i \
      HOME=/root TERM="$TERM_VAL" PATH="$BASE_PATH" LANG=C.UTF-8 LC_ALL=C.UTF-8 \
      CC_HAHA_CONTAINER=chroot CC_HAHA_ROOTFS=/ \
      /bin/bash "$@"
  else
    "$CHROOT_BIN" "$ROOTFS" /bin/bash "$@"
  fi
}

if [ "$DRY_RUN" = 1 ]; then
  printf '  [dry-run] %s %s /bin/bash %s\n' "$CHROOT_BIN" "$ROOTFS" \
    "$([ -n "$CMD" ] && echo "-lc \"$CMD\"" || echo "-l")"
  printf '\n[dry-run] 以上是完整计划，未做任何挂载。去掉 --dry-run 即真正执行。\n'
  exit 0
fi

rc=0
if [ -n "$CMD" ]; then
  info "在容器内执行：$CMD"
  set +e
  run_in_container -lc "$CMD"
  rc=$?
  set -e
else
  if [ ! -t 0 ]; then
    warn "stdin 不是终端，交互式 bash 可能没有提示符；要跑命令请用 --cmd"
  fi
  info "进入容器（exit 或 Ctrl-D 退出）"
  set +e
  run_in_container -l
  rc=$?
  set -e
fi

# chroot 失败时别只丢一行 errno 给用户，把三种常见死法直接说出来
if [ "$rc" -ne 0 ]; then
  printf '\n[诊断] chroot 以 rc=%s 退出，按报错文本对号入座：\n' "$rc" >&2
  cat >&2 <<'DIAG'
  · "Function not implemented" (ENOSYS)
      目标目录里已经有挂载点，而当前内核/沙箱拒绝在带子挂载的目录上 chroot。
      实测：本机（Android 16 内核 + 受限沙箱）就是这样，真机多数不会。
      对策：改用 bash 21-enter-proot.sh（不需要 root，功能等价，只是慢）。

  · "Operation not permitted" (EPERM)
      没有 CAP_SYS_CHROOT。su 没给全权，或 SELinux 拦了。
      对策：用 `su -c 'id'` 确认能拿到 uid=0；Magisk 里给终端应用授权；
            临时排查可 `setenforce 0`（会降低整机安全性，排完记得 setenforce 1）。

  · "No such file or directory"
      rootfs 不完整（没有 /bin/bash）或路径写错了。
      对策：bash 10-bootstrap-rootfs.sh --force 重装；确认 --rootfs 指向目录本身。

  · 容器内命令自己的非 0 退出码
      如果上面没有 chroot 的报错字样，那 rc 就是容器内命令的退出码，属正常。
DIAG
fi

exit "$rc"
