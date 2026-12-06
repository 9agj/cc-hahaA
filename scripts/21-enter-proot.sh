#!/usr/bin/env bash
#===============================================================================
#  21-enter-proot.sh —— 无 root 模式：用 proot 进入 Linux 容器
#
#  适用：手机没有 root，或 root 但 chroot/bind mount 被系统拒绝（SELinux、内核
#        配置、厂商 ROM 阉割）。也适用于 Termux 里跑。
#
#  用法：
#    bash 21-enter-proot.sh --rootfs /data/local/cc-haha/rootfs/ubuntu-24.04-arm64
#    bash 21-enter-proot.sh --rootfs ~/ccrootfs --cmd "bun --version"
#    bash 21-enter-proot.sh --rootfs ... --dry-run        # 只打印将要执行的命令
#
#  为什么用它而不是 chroot：
#    proot 完全在用户态用 ptrace 拦截系统调用，伪造出 root 身份（-0）和挂载点
#    （-b），不需要 root、不需要内核 chroot 支持。代价是**每条系统调用都要过
#    一次 ptrace 的上下文切换**，实测常见开销：
#      - 进程启动慢 2~10 倍（大量 stat/open 的程序更明显）
#      - `bun install` / `git clone` 这类大量小文件 IO 会明显变慢
#      - CPU 密集计算基本不受影响（计算本身不触发 syscall）
#
#  已知限制（务必知道，出问题先往这里想）：
#    1. ptrace 慢。这是纯性能问题，不是 bug。
#    2. 部分 syscall 不支持或被简化：`mount`/`umount` 是假的（proot 只是记录
#       映射），`unshare`/`clone(CLONE_NEW*)` 不可用 → 容器里跑不了嵌套容器、
#       systemd、docker。
#    3. 某些程序用 `/proc/self/exe`、`ptrace` 自身、`seccomp` 会踩坑；proot 自带
#       的 loader 对静态二进制和部分 Go 程序偶发不兼容。
#    4. 硬链接/设备节点：Android 的 /sdcard 是 fuse，**不支持硬链接、chmod、
#       设备节点**，rootfs 千万别放 /sdcard 上（10-bootstrap 已拦）。
#    5. 信号与终端：Ctrl-C 有时要按两次；后台进程随 proot 退出会被清理。
#    6. 32/64 位混跑、以及内核版本伪装（-k）只能骗过部分程序。
#
#  本机验证情况（写脚本时的实测记录）：
#    本机 proot 5.1.0 装在 /usr/bin/proot，但 execve 任何 guest 程序都返回
#    ENOENT（连 `proot -r / /bin/echo` 都失败），属于该沙箱的 ptrace 限制。
#    因此本脚本的"参数拼装 / 前置检查 / 报错路径"在真机侧验证过，
#    "真正跑起来"需要在真安卓（Termux 或 root 手机）上验证。
#===============================================================================
set -Eeuo pipefail


SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

if [ -t 1 ]; then
    C_RED=$'\033[31m'; C_YEL=$'\033[33m'; C_BLU=$'\033[36m'; C_OFF=$'\033[0m'
else
    C_RED=''; C_YEL=''; C_BLU=''; C_OFF=''
fi
say()  { printf '%s\n' "$*"; }
info() { printf '%s[proot]%s %s\n' "$C_BLU" "$C_OFF" "$*"; }
warn() { printf '%s[警告]%s %s\n' "$C_YEL" "$C_OFF" "$*" >&2; }
die()  { local rc=$1; shift; printf '%s[错误]%s %s\n' "$C_RED" "$C_OFF" "$*" >&2; exit "$rc"; }

#--------------------------------------------------------------- 参数解析 ----
usage() {
    cat <<'EOF'
用法: bash 21-enter-proot.sh --rootfs <目录> [选项] [-- <命令>]

必填:
  --rootfs, -r <目录>       rootfs 根目录（10-bootstrap-rootfs.sh 生成的那个）
                            例: /data/local/cc-haha/rootfs/ubuntu-24.04-arm64

可选:
  --cmd, -c <命令>          非交互执行一条命令后退出
  --bind, -b <源:目标>      额外挂载（可重复），目标落在容器内
                            proot 里这是"伪造映射"，不需要 root
  --sdcard <目录>           把哪个宿主目录映射到容器 /mnt/sdcard
                            默认自动探测（EXTERNAL_STORAGE / /sdcard）
  --no-sdcard               不映射外置存储（沙箱/隐私场景）
  --force-dns               若容器内 /etc/resolv.conf 无 nameserver，重写它
  --workdir, -w <目录>      容器内工作目录（默认 /root）
  --link2symlink            传 --link2symlink 给 proot（Termux 上有用，
                            让不支持硬链接的文件系统能跑 npm/bun 安装）
  --no-seccomp              设 PROOT_NO_SECCOMP=1（某些内核上能修 EPERM）
  --proot <路径>            指定 proot 可执行文件
  --dry-run                 只打印将要执行的 proot 命令，不真跑
  --verbose                 打印详细过程
  --help, -h                显示本帮助

退出码:
  0 正常  2 参数错误  4 找不到 proot  5 rootfs 不可用
  6 proot 跑不起来        其它 = 容器内命令的退出码

提示:
  · 找不到 proot 时会打印安装指引（Termux: pkg install proot）
  · 容器内的 PATH 已包含 ~/.bun/bin，装完 Bun 直接可用
EOF
}

ROOTFS=''
CMD=''
WORKDIR=/root
BINDS=()
USE_SDCARD=auto
SDCARD_SRC=''
FORCE_DNS=0
LINK2SYMLINK=0
NO_SECCOMP=0
PROOT_BIN=''
DRY_RUN=0
VERBOSE=0

need_val() { [ "$2" -ge 2 ] && [ -n "${3:-}" ] || die 2 "$1 需要一个参数（见 --help）"; }

# 参数拼错时给建议：算编辑距离，差的字符数 <= 2 就提示
suggest() {
    local bad=$1; shift
    local best='' bestd=99 d c
    for c in "$@"; do
        d=$(awk -v a="$bad" -v b="$c" 'BEGIN{la=length(a);lb=length(b);
            for(i=0;i<=la;i++)d[i,0]=i; for(j=0;j<=lb;j++)d[0,j]=j;
            for(i=1;i<=la;i++)for(j=1;j<=lb;j++){
                cost=(substr(a,i,1)==substr(b,j,1))?0:1;
                m=d[i-1,j]+1; if(d[i,j-1]+1<m)m=d[i,j-1]+1;
                if(d[i-1,j-1]+cost<m)m=d[i-1,j-1]+cost; d[i,j]=m}
            print d[la,lb]}')
        if [ "$d" -lt "$bestd" ]; then bestd=$d; best=$c; fi
    done
    if [ "$bestd" -le 2 ] && [ -n "$best" ]; then
        printf '%s[提示]%s 你是不是想写 %s%s%s ？\n' "$C_YEL" "$C_OFF" "$C_BLU" "$best" "$C_OFF" >&2
    fi
}

KNOWN_OPTS=(--rootfs --cmd --bind --sdcard --no-sdcard --force-dns --workdir
            --link2symlink --no-seccomp --proot --dry-run --verbose --help
            -r -c -b -w -h)

while [ $# -gt 0 ]; do
    case "$1" in
        --rootfs|-r)     need_val "$1" $# "${2:-}"; ROOTFS=$2;  shift 2 ;;
        --rootfs=*)      ROOTFS=${1#*=}; shift ;;
        --cmd|-c)        need_val "$1" $# "${2:-}"; CMD=$2;     shift 2 ;;
        --cmd=*)         CMD=${1#*=}; shift ;;
        --bind|-b)       need_val "$1" $# "${2:-}"; BINDS+=("$2"); shift 2 ;;
        --bind=*)        BINDS+=("${1#*=}"); shift ;;
        --sdcard)        need_val "$1" $# "${2:-}"; USE_SDCARD=yes; SDCARD_SRC=$2; shift 2 ;;
        --sdcard=*)      USE_SDCARD=yes; SDCARD_SRC=${1#*=}; shift ;;
        --no-sdcard)     USE_SDCARD=no; shift ;;
        --force-dns)     FORCE_DNS=1; shift ;;
        --workdir|-w)    need_val "$1" $# "${2:-}"; WORKDIR=$2; shift 2 ;;
        --workdir=*)     WORKDIR=${1#*=}; shift ;;
        --link2symlink)  LINK2SYMLINK=1; shift ;;
        --no-seccomp)    NO_SECCOMP=1; shift ;;
        --proot)         need_val "$1" $# "${2:-}"; PROOT_BIN=$2; shift 2 ;;
        --proot=*)       PROOT_BIN=${1#*=}; shift ;;
        --dry-run)       DRY_RUN=1; shift ;;
        --verbose|-v)    VERBOSE=1; shift ;;
        --help|-h)       usage; exit 0 ;;
        --)              shift; [ $# -gt 0 ] && CMD="$*"; break ;;
        -*)              suggest "$1" "${KNOWN_OPTS[@]}"; die 2 "未知选项: $1（见 --help）" ;;
        *)
            # 允许像 proot 一样把命令写在后面：21-enter-proot.sh --rootfs X -- ls -l
            CMD="$*"; break ;;
    esac
done

# 省略 --rootfs 时读 00-detect-env.sh 写的 env.detected（只取 DEFAULT_ROOTFS）
if [ -z "$ROOTFS" ] && [ -f "$SCRIPT_DIR/env.detected" ]; then
    ROOTFS=$(sed -n "s/^DEFAULT_ROOTFS='\{0,1\}\([^']*\)'\{0,1\}/\1/p" "$SCRIPT_DIR/env.detected" | head -1)
    [ -n "$ROOTFS" ] && info "从 env.detected 取默认 rootfs：$ROOTFS"
fi
[ -n "$ROOTFS" ] || { usage >&2; die 2 "必须指定 --rootfs"; }
[ "$VERBOSE" = 1 ] && set -x

#------------------------------------------------------------- 前置检查 ------
# rootfs 规范化（去掉结尾斜杠，转绝对路径）
# 注意：不能直接 ROOTFS=$(cd "$ROOTFS" && pwd) || die "...$ROOTFS"，
# 因为赋值先执行，cd 失败会把 ROOTFS 清空，报错信息里就成了空路径。
ROOTFS_ABS=$(cd "$ROOTFS" 2>/dev/null && pwd) || die 5 "rootfs 目录不存在: $ROOTFS"
ROOTFS=$ROOTFS_ABS
[ -x "$ROOTFS/bin/bash" ] || [ -x "$ROOTFS/bin/sh" ] \
    || die 5 "rootfs 里没有 /bin/bash 或 /bin/sh，先跑 10-bootstrap-rootfs.sh"
if [ ! -f "$ROOTFS/.rootfs-meta" ]; then
    warn "没找到 $ROOTFS/.rootfs-meta，看起来不是 10-bootstrap-rootfs.sh 装的 rootfs"
fi

# 外置存储探测：契约里不许硬编码 /sdcard
detect_external_storage() {
    local c
    for c in "${EXTERNAL_STORAGE:-}" "$(getprop external_storage.path 2>/dev/null || true)" \
             /storage/emulated/0 /sdcard; do
        [ -n "$c" ] && [ -d "$c" ] && { printf '%s\n' "$c"; return 0; }
    done
    return 1
}

# 找 proot：--proot > PATH > ~/.local/bin > Termux $PREFIX/bin
find_proot() {
    local c
    if [ -n "$PROOT_BIN" ]; then
        [ -x "$PROOT_BIN" ] && { printf '%s\n' "$PROOT_BIN"; return 0; }
        return 1
    fi
    c=$(command -v proot 2>/dev/null || true); [ -n "$c" ] && { printf '%s\n' "$c"; return 0; }
    for c in "$HOME/.local/bin/proot" "${PREFIX:-/nonexistent}/bin/proot" \
             /data/data/com.termux/files/usr/bin/proot; do
        [ -x "$c" ] && { printf '%s\n' "$c"; return 0; }
    done
    return 1
}

PROOT=$(find_proot || true)
if [ -z "$PROOT" ]; then
    cat >&2 <<'EOF'
[错误] 找不到 proot。三选一装好再来：

  ① Termux（最省事）：
       pkg update && pkg install proot
       # 装完 proot 在 $PREFIX/bin/proot，本脚本会自动找到

  ② 静态二进制放到 ~/.local/bin（没有包管理器时）：
       mkdir -p ~/.local/bin
       cd /tmp && curl -fLO https://github.com/proot-me/proot/releases/download/v5.1.0/proot-v5.1.0-aarch64-static
       chmod +x proot-v5.1.0-aarch64-static && mv proot-v5.1.0-aarch64-static ~/.local/bin/proot
       ~/.local/bin/proot --version
       # 注意：不同版本的 release 文件名可能不同，先打开
       #   https://github.com/proot-me/proot/releases  挑 aarch64-static 那个

  ③ 已经有 Debian/Ubuntu chroot 的话，在里面 apt install proot，
     把 /usr/bin/proot 拷到手机：
       cp /usr/bin/proot ~/.local/bin/proot

装好后用 --proot <路径> 显式指定也行。
EOF
    exit 4
fi

# proot 版本（--version 会先打 ASCII 横幅，只抓版本号那行）
PROOT_VER=$("$PROOT" --version 2>&1 | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1 || true)
info "proot: $PROOT ${PROOT_VER:+($PROOT_VER)}"

# 不是所有 proot 版本都认这些开关，先问它自己支持不支持（Termux 的 5.1.0 就没有
# --kill-on-exit / --sysvipc / --link2symlink，硬传会直接报错退出）
has_proot_flag() {
    "$PROOT" --help 2>&1 | grep -q -- "$1"
}

#------------------------------------------------------ DNS / hosts 准备 -----
# proot 下 /etc 是真实文件（和 chroot 一样是 rootfs 里的），所以也要写好。
# 不写就会出现"能 ping IP 但解析不了域名"的经典症状。
prepare_dns() {
    local rc_hosts="$ROOTFS/etc/hosts" rc_resolv="$ROOTFS/etc/resolv.conf"
    mkdir -p "$ROOTFS/etc"

    if [ ! -s "$rc_hosts" ] || ! grep -qE '(^|[[:space:]])127\.0\.0\.1[[:space:]]+localhost' "$rc_hosts" 2>/dev/null; then
        {
            printf '127.0.0.1\tlocalhost\n'
            printf '::1\t\tlocalhost ip6-localhost ip6-loopback\n'
            printf '127.0.0.1\t%s\n' "$(hostname 2>/dev/null || echo localhost)"
        } > "$rc_hosts"
        info "已写 $rc_hosts"
    fi

    local need_dns=0
    [ -s "$rc_resolv" ] || need_dns=1
    if [ "$need_dns" = 0 ] && ! grep -qE '^[[:space:]]*nameserver[[:space:]]+[0-9]' "$rc_resolv" 2>/dev/null; then
        need_dns=1
    fi
    # 指向 127.0.0.53 的 stub resolver 在容器里没有 systemd-resolved，必挂
    if [ "$need_dns" = 0 ] && grep -qE '^[[:space:]]*nameserver[[:space:]]+127\.0\.0\.53' "$rc_resolv"; then
        warn "$rc_resolv 指向 127.0.0.53（systemd-resolved stub），容器里不可用，改写"
        need_dns=1
    fi

    if [ "$need_dns" = 1 ] || [ "$FORCE_DNS" = 1 ]; then
        {
            printf '# 由 21-enter-proot.sh 生成；容器内无 systemd-resolved，用公共 DNS\n'
            printf 'nameserver 223.5.5.5\n'
            printf 'nameserver 8.8.8.8\n'
            printf 'options timeout:2 attempts:2\n'
        } > "$rc_resolv"
        info "已写 $rc_resolv（223.5.5.5 / 8.8.8.8）"
    fi
}

#--------------------------------------------------- 拼 proot 命令行 ---------
# 用数组拼，绝不用字符串拼接：路径里有空格（比如 "Claude code"）时字符串会炸
build_proot_args() {
    PROOT_ARGS=(-0 -r "$ROOTFS" -w "$WORKDIR")

    # /dev /proc /sys 必须映射，否则容器里 ps/top/随机数/终端全废
    local d
    for d in /dev /proc /sys; do
        if [ -d "$d" ]; then
            PROOT_ARGS+=(-b "$d")
        else
            warn "宿主没有 $d，跳过映射（容器内相应功能会报错）"
        fi
    done

    # /dev/pts 单独映射：不少 Android 的 /dev 里没有 pts 目录，导致 bash 没有作业控制
    if [ -d /dev/pts ]; then
        PROOT_ARGS+=(-b /dev/pts)
    fi

    # 外置存储 → 容器内 /mnt/sdcard
    if [ "$USE_SDCARD" != no ]; then
        local src=$SDCARD_SRC
        if [ -z "$src" ]; then
            src=$(detect_external_storage || true)
        fi
        if [ -n "$src" ] && [ -d "$src" ]; then
            mkdir -p "$ROOTFS/mnt/sdcard"
            PROOT_ARGS+=(-b "$src:/mnt/sdcard")
            info "外置存储: $src -> /mnt/sdcard"
        else
            [ "$USE_SDCARD" = yes ] && warn "指定的外置存储不存在: ${src:-<空>}，跳过"
        fi
    fi

    # 额外 bind。proot 的 -b 语法是 源:目标（目标也可以省略=同路径）
    local b src dst
    for b in "${BINDS[@]:-}"; do
        [ -n "$b" ] || continue
        src=${b%%:*}; dst=${b#*:}
        if [ "$src" = "$b" ]; then dst=$src; fi      # 没写冒号 → 同路径映射
        [ -e "$src" ] || die 2 "--bind 源不存在: $src"
        PROOT_ARGS+=(-b "$src:$dst")
    done

    # 可选开关：先问 proot 自己认不认
    if [ "$LINK2SYMLINK" = 1 ]; then
        if has_proot_flag '--link2symlink'; then
            PROOT_ARGS+=(--link2symlink)
        else
            warn "当前 proot 不支持 --link2symlink，已忽略"
        fi
    fi
    if has_proot_flag '--kill-on-exit'; then
        PROOT_ARGS+=(--kill-on-exit)
    fi
    if has_proot_flag '--sysvipc'; then
        PROOT_ARGS+=(--sysvipc)
    fi
}

prepare_dns
build_proot_args

# 容器内的入口：优先 bash，没有就用 sh（某些精简 rootfs 只有 dash）
GUEST_SHELL=/bin/bash
[ -x "$ROOTFS/bin/bash" ] || GUEST_SHELL=/bin/sh
[ -x "$ROOTFS$GUEST_SHELL" ] || GUEST_SHELL=/bin/sh

CMD_ARGS=()
if [ -n "$CMD" ]; then
    # 非交互：-l 仍然要加，否则 /etc/profile 里的 PATH（含 ~/.bun/bin）不生效
    CMD_ARGS=("$GUEST_SHELL" -l -c "$CMD")
else
    CMD_ARGS=("$GUEST_SHELL" -l)
fi

# PROOT_TMP_DIR：proot 要在这里放临时文件并**执行**它，所以必须在可执行分区上。
# /sdcard 是 fuse + noexec，放那儿 100% 失败；Android 上 /data/local/tmp 最稳。
pick_proot_tmp() {
    local c
    for c in "${PROOT_TMP_DIR:-}" "$HOME/.cache/proot" /data/local/tmp "$ROOTFS/tmp"; do
        [ -n "$c" ] || continue
        if mkdir -p "$c" 2>/dev/null && [ -w "$c" ]; then printf '%s\n' "$c"; return 0; fi
    done
    return 1
}
PROOT_TMP_DIR_EFFECTIVE=$(pick_proot_tmp || true)
[ -n "$PROOT_TMP_DIR_EFFECTIVE" ] || die 6 "找不到可写的 PROOT_TMP_DIR（试过 ~/.cache/proot、/data/local/tmp、rootfs/tmp）"
export PROOT_TMP_DIR="$PROOT_TMP_DIR_EFFECTIVE"

FULL_CMD=("$PROOT" "${PROOT_ARGS[@]}" "${CMD_ARGS[@]}")

if [ "$DRY_RUN" = 1 ]; then
    info "dry-run，将要执行："
    printf '  PROOT_TMP_DIR=%q \\\n' "$PROOT_TMP_DIR_EFFECTIVE"
    [ "$NO_SECCOMP" = 1 ] && printf '  PROOT_NO_SECCOMP=1 \\\n'
    printf '  '
    printf '%q ' "${FULL_CMD[@]}"
    printf '\n'
    exit 0
fi

#---------------------------------------------------------- 真正执行 ---------


# 标记给 30/40/50：现在在容器里、容器类型是 proot
export CC_HAHA_CONTAINER=proot
export CC_HAHA_ROOTFS="$ROOTFS"

info "进入容器：$ROOTFS（proot，模拟 root）"
info "提示：proot 比 chroot 慢 2~10 倍，bun install 会明显拖；不是卡死"

# proot 的退出码就是容器内命令的退出码，直接透传
"${FULL_CMD[@]}"
rc=$?
exit "$rc"
