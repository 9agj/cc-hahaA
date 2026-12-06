#!/usr/bin/env bash
# =============================================================================
# 文件名 : 10-bootstrap-rootfs.sh
# 作用   : 下载并展开 Linux rootfs（chroot / proot 两种模式共用同一个 rootfs）
# 平台   : Android 上的 root shell 或 Termux；也可在普通 Linux 上跑（用于验证）
# 用法   : bash 10-bootstrap-rootfs.sh [--distro ubuntu|debian] [--arch arm64]
#                                     [--dest 目录] [--mirror URL] [--local 包]
# 依赖   : curl 或 wget、tar（gzip / xz）
# 说明   : 支持离线包（--local），支持断点续传，支持镜像回退，幂等可重跑。
# 退出码 : 0=成功/已存在  1=失败  2=参数错
# =============================================================================
set -Eeuo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)

DISTRO=ubuntu
RELEASE=""
ARCH=""
DEST=""
MIRROR=""
LOCAL_TAR=""
FORCE=0
ALLOW_SDCARD=0
KEEP_TAR=0
APT_MIRROR=auto
CN_MODE=0
MIN_FREE_MB=0

die() { printf '\n✗ %s\n' "$*" >&2; exit "${2:-1}"; }
warn() { printf '! %s\n' "$*" >&2; }
info() { printf '· %s\n' "$*"; }

usage() {
  cat <<'EOF'
用法: bash 10-bootstrap-rootfs.sh [选项]

必选（至少给一个来源，或让脚本联网自动挑）:
  --distro <ubuntu|debian>  发行版，默认 ubuntu
  --release <版本>          ubuntu 默认 24.04；debian 默认 bookworm
  --arch <arm64|armhf|amd64> 默认自动探测手机 ABI
  --dest <目录>             rootfs 落地目录（默认读 env.detected 的 DEFAULT_ROOTFS）
  --mirror <URL>            镜像目录（脚本会抓索引挑最新包）或直接给 .tar.gz/.tar.xz
  --local <tar 包路径>      离线安装：直接用本地包，完全不联网

可选项:
  --apt-mirror <auto|official|tuna|ustc|nju|none>
                            容器内 apt 源，默认 auto（沿用下载镜像的判断）
  --cn                      等价于 --apt-mirror tuna，并优先用国内镜像下载
  --force                   目标目录已存在也强制重装（先删后建）
  --allow-sdcard            允许把 rootfs 放在 /sdcard（会丢权限位，不推荐）
  --keep-tar                保留下载的 tar 包（默认装完删除）
  --min-free-mb <N>         覆盖展开前的最低剩余空间检查
  -h, --help                显示本帮助

例子:
  bash 10-bootstrap-rootfs.sh --distro ubuntu --dest /data/local/cc-haha/rootfs/u24
  bash 10-bootstrap-rootfs.sh --local /sdcard/Download/ubuntu-base-24.04-arm64.tar.gz
  bash 10-bootstrap-rootfs.sh --cn --dest ~/cc-haha/rootfs/u24

退出码: 0=成功或已存在  1=失败  2=参数错误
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
    --distro=*)      DISTRO=${1#*=}; shift ;;
    --distro)        [ $# -ge 2 ] || die "--distro 需要值" 2; DISTRO=$2; shift 2 ;;
    --release=*)     RELEASE=${1#*=}; shift ;;
    --release)       [ $# -ge 2 ] || die "--release 需要值" 2; RELEASE=$2; shift 2 ;;
    --arch=*)        ARCH=${1#*=}; shift ;;
    --arch)          [ $# -ge 2 ] || die "--arch 需要值" 2; ARCH=$2; shift 2 ;;
    --dest=*)        DEST=${1#*=}; shift ;;
    --dest)          [ $# -ge 2 ] || die "--dest 需要值" 2; DEST=$2; shift 2 ;;
    --mirror=*)      MIRROR=${1#*=}; shift ;;
    --mirror)        [ $# -ge 2 ] || die "--mirror 需要值" 2; MIRROR=$2; shift 2 ;;
    --local=*)       LOCAL_TAR=${1#*=}; shift ;;
    --local)         [ $# -ge 2 ] || die "--local 需要包路径" 2; LOCAL_TAR=$2; shift 2 ;;
    --apt-mirror=*)  APT_MIRROR=${1#*=}; shift ;;
    --apt-mirror)    [ $# -ge 2 ] || die "--apt-mirror 需要值" 2; APT_MIRROR=$2; shift 2 ;;
    --min-free-mb=*) MIN_FREE_MB=${1#*=}; shift ;;
    --min-free-mb)   [ $# -ge 2 ] || die "--min-free-mb 需要值" 2; MIN_FREE_MB=$2; shift 2 ;;
    --cn)            CN_MODE=1; APT_MIRROR=tuna; shift ;;
    --force)         FORCE=1; shift ;;
    --allow-sdcard)  ALLOW_SDCARD=1; shift ;;
    --keep-tar)      KEEP_TAR=1; shift ;;
    -h|--help)       usage; exit 0 ;;
    --)              shift; break ;;
    -*)              unknown_arg "$1" --distro --release --arch --dest --mirror --local \
                       --apt-mirror --min-free-mb --cn --force --allow-sdcard --keep-tar --help ;;
    *)               die "多余的参数：$1（本脚本不接位置参数）" 2 ;;
  esac
done

case "$DISTRO" in ubuntu|debian) ;; *) die "--distro 只支持 ubuntu 或 debian" 2 ;; esac
[ -n "$RELEASE" ] || { [ "$DISTRO" = ubuntu ] && RELEASE=24.04 || RELEASE=bookworm; }
[ -n "$ARCH" ] || ARCH=$(uname -m 2>/dev/null || echo arm64)
case "$ARCH" in
  aarch64|arm64-v8a|arm64) ARCH=arm64 ;;
  armv7l|armeabi-v7a|armhf) ARCH=armhf ;;
  x86_64|amd64) ARCH=amd64 ;;
  i386|i686|x86) ARCH=i386 ;;
  *) die "不认识的架构：$ARCH" 2 ;;
esac

# ---------- 读 00 脚本的探测结果（如果有） ----------
DETECTED_FILE="$SCRIPT_DIR/env.detected"
EXT_STORAGE=""
DEFAULT_ROOTFS=""
if [ -f "$DETECTED_FILE" ]; then
  # shellcheck disable=SC1090
  . "$DETECTED_FILE"
  EXT_STORAGE="${EXTERNAL_STORAGE:-}"
  DEFAULT_ROOTFS="${DEFAULT_ROOTFS:-}"
fi
[ -n "$EXT_STORAGE" ] || EXT_STORAGE="${EXTERNAL_STORAGE:-/storage/emulated/0}"

if [ -z "$DEST" ]; then
  if [ -n "$DEFAULT_ROOTFS" ]; then
    # 默认目录名里的版本号按本次请求替换，避免 --release 变了还写老目录
    parent=${DEFAULT_ROOTFS%/*}
    DEST="$parent/${DISTRO}-${RELEASE}-${ARCH}"
  else
    DEST="${HOME:-/tmp}/cc-haha/rootfs/${DISTRO}-${RELEASE}-${ARCH}"
  fi
fi

# ---------- 拒绝把 rootfs 放在外置存储 ----------
# /sdcard 是 sdcardfs/fuseblk：chmod/chown 全部失效、可执行位不生效，
# 展开出来的是“看起来对、跑不起来”的 rootfs，后面 chroot 会直接 exec 失败。
case "$DEST" in
  /sdcard/*|/storage/emulated/*|/mnt/media_rw/*|/storage/self/*)
    if [ "$ALLOW_SDCARD" != "1" ]; then
      cat >&2 <<EOF
✗ 目标目录在共享存储上：$DEST

  共享存储（FAT/sdcardfs/fuseblk）不保留 Unix 权限位、不支持 chown/mknod，
  展开后 rootfs 里的 /bin/bash 会没有可执行位，chroot 一定失败。

  请换到可执行的文件系统，例如：
    root 用户 : /data/local/cc-haha/rootfs/${DISTRO}-${RELEASE}-${ARCH}
    Termux    : \$HOME/cc-haha/rootfs/${DISTRO}-${RELEASE}-${ARCH}

  确实只是想解压看看内容（不打算运行），可加 --allow-sdcard 跳过本检查。
EOF
      exit 1
    fi
    warn "目标在共享存储上且已给 --allow-sdcard：权限位会丢失，chroot 大概率跑不起来"
    ;;
esac

# ---------- 压缩包探测 ----------
# 不靠扩展名猜：离线包经常被重命名。用文件头魔数判断最稳。
sniff_comp() {
  local f=$1 magic
  magic=$(od -An -tx1 -N6 "$f" 2>/dev/null | tr -d ' \n' || true)
  case "$magic" in
    1f8b*)                printf 'gzip' ;;
    fd377a585a00*)        printf 'xz' ;;
    28b52ffd*)            printf 'zstd' ;;
    425a68*)              printf 'bzip2' ;;
    *)                    printf 'none' ;;
  esac
}

# tar 参数按压缩格式选；Android 的 toybox tar 不认 --numeric-owner 时再降级重试
TAR_EXTRA=()
tar_extract() { # $1=包 $2=目标目录
  local tarfile=$1 target=$2 comp rc=0
  comp=$(sniff_comp "$tarfile")
  case "$comp" in
    gzip)  TAR_EXTRA=(-xzf) ;;
    xz)    TAR_EXTRA=(-xJf) ;;
    zstd)  TAR_EXTRA=(-xf --zstd) ;;
    bzip2) TAR_EXTRA=(-xjf) ;;
    *)     TAR_EXTRA=(-xf) ;;
  esac

  # --numeric-owner: 保留数字属主（手机上用户名可能不存在）
  # -p             : 保留权限位，rootfs 的 setuid 位（如 su）依赖它
  if tar "${TAR_EXTRA[@]}" "$tarfile" -C "$target" --numeric-owner -p 2>"$target/.tar.err"; then
    return 0
  fi
  rc=$?
  # toybox tar / busybox tar 不认 GNU 长参数：降级重来一次
  if grep -qiE 'unrecognized|invalid option|unknown option|not supported' "$target/.tar.err" 2>/dev/null; then
    warn "当前 tar 不认 --numeric-owner/-p，降级为普通解包（属主与特殊权限位可能丢失）"
    rm -rf "${target:?}/"*
    if tar "${TAR_EXTRA[@]}" "$tarfile" -C "$target"; then return 0; fi
    rc=$?
  fi

  # mknod 失败在 proot/受限 SELinux 下非常常见，不能因此判定整体失败：
  # 只要 /bin/sh 在，rootfs 就是可用的——/dev 由 20/21 脚本从 host bind 进去。
  if [ -e "$target/bin/sh" ] || [ -e "$target/usr/bin/env" ]; then
    warn "解包有非致命错误（多半是 mknod/chown 被拒），已忽略："
    sed -n '1,8p' "$target/.tar.err" >&2 || true
    return 0
  fi
  err "解包失败（rc=$rc），且 rootfs 关键文件缺失"
}

err() { printf '✗ %s\n' "$*" >&2; }

# ---------- 镜像候选 ----------
UBUNTU_INDEXES=(
  "https://cdimage.ubuntu.com/ubuntu-base/releases/${RELEASE}/release/"
  "https://mirrors.tuna.tsinghua.edu.cn/ubuntu-cdimage/ubuntu-base/releases/${RELEASE}/release/"
  "https://mirrors.ustc.edu.cn/ubuntu-cdimage/ubuntu-base/releases/${RELEASE}/release/"
  "https://mirror.nju.edu.cn/ubuntu-cdimage/ubuntu-base/releases/${RELEASE}/release/"
)
if [ "$CN_MODE" = "1" ]; then
  UBUNTU_INDEXES=(
    "https://mirrors.tuna.tsinghua.edu.cn/ubuntu-cdimage/ubuntu-base/releases/${RELEASE}/release/"
    "https://mirrors.ustc.edu.cn/ubuntu-cdimage/ubuntu-base/releases/${RELEASE}/release/"
    "https://mirror.nju.edu.cn/ubuntu-cdimage/ubuntu-base/releases/${RELEASE}/release/"
    "https://cdimage.ubuntu.com/ubuntu-base/releases/${RELEASE}/release/"
  )
fi

LXC_BASES=(
  "https://images.linuxcontainers.org/images"
  "https://mirrors.tuna.tsinghua.edu.cn/lxc-images/images"
)

http_get() { # $1=url，stdout 输出内容；失败返回非 0
  if command -v curl >/dev/null 2>&1; then
    curl -fsSL --connect-timeout 15 --max-time 40 "$1"
  elif command -v wget >/dev/null 2>&1; then
    wget -q -O - --timeout=40 "$1"
  else
    return 127
  fi
}

# 从目录索引里挑版本号最大的那个 arm64 包
pick_ubuntu_pkg() { # $1=索引目录
  local base=$1 html
  html=$(http_get "$base" 2>/dev/null) || return 1
  printf '%s' "$html" \
    | grep -oE "ubuntu-base-[0-9]+(\\.[0-9]+)+-base-${ARCH}\\.tar\\.gz" \
    | sort -u \
    | sed -E 's/^ubuntu-base-([0-9.]+)-base-.*/\1 &/' \
    | awk '{n=split($1,a,"."); v=0; for(i=1;i<=n;i++) v=v*1000+a[i];
            if(v>mx){mx=v; best=$2}} END{if(best!="") print best}'
}

# Debian 走 LXC 官方镜像：目录是 <codename>/<arch>/default/<日期>/rootfs.tar.xz
pick_debian_pkg() { # $1=lxc base
  local base=$1 html day
  html=$(http_get "${base}/debian/${RELEASE}/${ARCH}/default/" 2>/dev/null) || return 1
  day=$(printf '%s' "$html" | grep -oE '[0-9]{8}_[0-9]{2}:[0-9]{2}' | sort -u | tail -1)
  [ -n "$day" ] || return 1
  printf '%s/debian/%s/%s/default/%s/rootfs.tar.xz' "$base" "$RELEASE" "$ARCH" "$day"
}

# ---------- 下载 ----------
CACHE_DIR="${DEST%/*}/.cache"
mkdir -p "$CACHE_DIR" 2>/dev/null || CACHE_DIR="${TMPDIR:-/tmp}"
TARBALL=""
SRC_DESC=""

download() { # $1=url $2=输出文件
  local url=$1 out=$2 part="${2}.part"
  if command -v curl >/dev/null 2>&1; then
    if [ -s "$part" ]; then
      # 断点续传：只有本地已有半截文件时才用 -C -
      curl -fL --retry 3 --retry-delay 2 --connect-timeout 20 -C - -o "$part" "$url"
    else
      curl -fL --retry 3 --retry-delay 2 --connect-timeout 20 --progress-bar -o "$part" "$url"
    fi
  elif command -v wget >/dev/null 2>&1; then
    wget -c -O "$part" "$url"
  else
    die "既没有 curl 也没有 wget，无法下载。请用 --local 指定离线包"
  fi
  mv -f "$part" "$out"
}

free_mb_of() {
  local p=$1 out=""
  while [ ! -d "$p" ] && [ "$p" != "/" ]; do p=$(dirname -- "$p"); done
  out=$(df -Pm "$p" 2>/dev/null | awk 'NR==2{print $4}' || true)
  case "$out" in ''|*[!0-9]*) out="" ;; esac
  if [ -z "$out" ]; then
    out=$(df -m "$p" 2>/dev/null | awk 'NR==2{print $4}' || true)
    case "$out" in ''|*[!0-9]*) out="" ;; esac
  fi
  printf '%s' "$out"
}

human_mb() { awk -v b="$1" 'BEGIN{printf "%.0f MB", b/1048576}'; }

# ---------- 幂等判断 ----------
meta_get() { # $1=rootfs 目录 $2=key
  local f="$1/.rootfs-meta"
  [ -f "$f" ] || return 1
  sed -n "s/^$2=//p" "$f" | head -1
}

rootfs_ready() { # 目标目录看起来是个能用的 rootfs
  local d=$1
  [ -f "$d/.rootfs-meta" ] || return 1
  [ -e "$d/bin/sh" ] || [ -e "$d/usr/bin/env" ] || return 1
  return 0
}

if [ "$FORCE" != "1" ] && rootfs_ready "$DEST"; then
  m_distro=$(meta_get "$DEST" DISTRO || true)
  m_release=$(meta_get "$DEST" RELEASE || true)
  m_arch=$(meta_get "$DEST" ARCH || true)
  if [ "$m_distro" = "$DISTRO" ] && [ "$m_release" = "$RELEASE" ] && [ "$m_arch" = "$ARCH" ]; then
    printf '\n✓ 已存在且元数据匹配，跳过下载/展开：%s\n' "$DEST"
    printf '  发行版=%s 版本=%s 架构=%s 来源=%s\n' "$m_distro" "$m_release" "$m_arch" "$(meta_get "$DEST" SOURCE || echo '?')"
    printf '  （要重装请加 --force）\n'
    exit 0
  fi
  warn "目录已存在但元数据不匹配（现:%s/%s/%s 需:%s/%s/%s），将重装" \
    "$m_distro" "$m_release" "$m_arch" "$DISTRO" "$RELEASE" "$ARCH"
  FORCE=1
fi

printf '\n═══ 准备 rootfs ═══\n'
printf '发行版 : %s %s\n' "$DISTRO" "$RELEASE"
printf '架构   : %s\n' "$ARCH"
printf '目标   : %s\n' "$DEST"

# ---------- 取包 ----------
if [ -n "$LOCAL_TAR" ]; then
  [ -f "$LOCAL_TAR" ] || die "离线包不存在：$LOCAL_TAR"
  TARBALL=$LOCAL_TAR
  SRC_DESC="local:$LOCAL_TAR"
  printf '来源   : 本地离线包 %s\n' "$LOCAL_TAR"
else
  printf '来源   : 联网下载（自动挑镜像）\n'
  URL=""
  if [ -n "$MIRROR" ]; then
    case "$MIRROR" in
      *.tar.gz|*.tar.xz|*.tgz|*.tar.zst) URL=$MIRROR ;;
      *)
        info "从指定镜像索引里挑包：$MIRROR"
        pkg=$(pick_ubuntu_pkg "$MIRROR" 2>/dev/null || true)
        [ -n "$pkg" ] && URL="${MIRROR%/}/$pkg"
        ;;
    esac
    [ -n "$URL" ] || die "在 --mirror 给出的位置找不到 ${ARCH} 的包：$MIRROR"
  elif [ "$DISTRO" = "ubuntu" ]; then
    for idx in "${UBUNTU_INDEXES[@]}"; do
      info "查询索引：$idx"
      pkg=$(pick_ubuntu_pkg "$idx" 2>/dev/null || true)
      if [ -n "$pkg" ]; then URL="${idx}${pkg}"; break; fi
    done
    [ -n "$URL" ] || die "所有镜像都没找到 ubuntu-base ${RELEASE} ${ARCH} 的包"
  else
    for base in "${LXC_BASES[@]}"; do
      info "查询索引：$base/debian/${RELEASE}/${ARCH}/default/"
      pkg=$(pick_debian_pkg "$base" 2>/dev/null || true)
      if [ -n "$pkg" ]; then URL=$pkg; break; fi
    done
    [ -n "$URL" ] || die "所有镜像都没找到 debian ${RELEASE} ${ARCH} 的包"
  fi

  printf 'URL    : %s\n' "$URL"
  name=${URL##*/}
  TARBALL="$CACHE_DIR/$name"
  SRC_DESC="$URL"

  if [ -f "$TARBALL" ] && [ -s "$TARBALL" ]; then
    ok_msg="已有缓存包，跳过下载：$TARBALL"
    printf '· %s\n' "$ok_msg"
  else
    info "开始下载 …"
    download "$URL" "$TARBALL"
  fi
fi

[ -f "$TARBALL" ] || die "包文件不存在：$TARBALL"
TAR_BYTES=$(wc -c < "$TARBALL" | tr -d ' ')
# 1MB 下限只对"下载来的包"有意义（防 404 错误页）。本地离线包可能是裁剪过的
# mini rootfs（几百 KB 很正常），拿同一个阈值会误杀 —— 这个坑真踩过。
if [ -z "${LOCAL_TAR:-}" ]; then
  [ "$TAR_BYTES" -gt 1048576 ] || die "包只有 ${TAR_BYTES} 字节，明显不对（下载失败/拿到的是错误页）"
else
  [ "$TAR_BYTES" -gt 1024 ] || die "本地包只有 ${TAR_BYTES} 字节，不像是有效的压缩包"
fi
printf '包大小 : %s\n' "$(human_mb "$TAR_BYTES")"

# ---------- 校验和（尽力而为） ----------
verify_sum() {
  local tarball=$1 url=$2 base name want got
  name=${url##*/}
  command -v sha256sum >/dev/null 2>&1 || { warn "没有 sha256sum，跳过校验"; return 0; }
  base=${url%/*}
  sums=$(http_get "$base/SHA256SUMS" 2>/dev/null || true)
  if [ -z "$sums" ]; then warn "该镜像没提供 SHA256SUMS，跳过校验"; return 0; fi
  want=$(printf '%s\n' "$sums" | awk -v n="$name" '$0 ~ n {print $1; exit}')
  if [ -z "$want" ]; then warn "SHA256SUMS 里没有 $name，跳过校验"; return 0; fi
  got=$(sha256sum "$tarball" | awk '{print $1}')
  if [ "$got" = "$want" ]; then
    printf '校验   : sha256 ✓\n'
  else
    die "sha256 不匹配！期望 $want 实际 $got（包损坏或被篡改，删掉 $tarball 后重试）"
  fi
}

if [ -z "$LOCAL_TAR" ]; then
  verify_sum "$TARBALL" "$SRC_DESC" || warn "校验步骤异常，继续"
else
  sha=$(sha256sum "$TARBALL" 2>/dev/null | awk '{print $1}' || true)
  printf '校验   : 本地包 sha256=%s（未与上游比对）\n' "${sha:-n/a}"
fi

# ---------- 空间检查 ----------
parent=$(dirname -- "$DEST")
mkdir -p "$parent" 2>/dev/null || die "无法创建父目录：$parent"
free=$(free_mb_of "$parent")
if [ -z "$free" ]; then
  warn "读不到剩余空间，跳过检查"
else
  if [ "$MIN_FREE_MB" -gt 0 ]; then need=$MIN_FREE_MB
  else need=$(( TAR_BYTES / 1048576 * 4 + 256 )); fi
  printf '空间   : 可用 %s MB，预计需要 %s MB\n' "$free" "$need"
  [ "$free" -ge "$need" ] || die "剩余空间不足（可用 ${free}MB < 需要 ${need}MB）"
fi

# ---------- 展开 ----------
STAGE="${DEST}.partial.$$"
cleanup_stage() { [ -n "${STAGE:-}" ] && rm -rf "$STAGE" 2>/dev/null || true; }
# 注意：INT/TERM 的 handler 里要显式 exit，否则 bash 处理完 trap 会继续往下跑，
# 可能把半截目录当成完整 rootfs；真正的清理交给 EXIT trap。
trap cleanup_stage EXIT
trap 'exit 130' INT TERM

[ "$FORCE" = "1" ] && { info "删除旧目录：$DEST"; rm -rf "$DEST"; }
mkdir -p "$STAGE"

info "展开中（保留权限位与数字属主）…"
tar_extract "$TARBALL" "$STAGE"

if ! { [ -e "$STAGE/bin/sh" ] || [ -e "$STAGE/usr/bin/env" ]; }; then
  err "展开后找不到 /bin/sh，包结构不对"
  ls -la "$STAGE" | head -20 >&2 || true
  exit 1
fi
rm -f "$STAGE/.tar.err" 2>/dev/null || true

# ---------- 展开后修补 ----------
info "修补基础文件（/dev 节点、DNS、hosts、apt 源）…"

# 1) 关键目录
for d in proc sys dev dev/pts dev/shm tmp run mnt mnt/sdcard root etc/apt/sources.list.d; do
  mkdir -p "$STAGE/$d" 2>/dev/null || true
done
chmod 1777 "$STAGE/tmp" 2>/dev/null || true
chmod 755 "$STAGE/dev" "$STAGE/dev/pts" "$STAGE/dev/shm" 2>/dev/null || true

# 2) /dev 设备节点
#    为什么单独补：Ubuntu base 包里 dev 是空目录，而 mknod 在受限 SELinux 或
#    proot 下会 EPERM。能建就建，建不了也不致命——20/21 脚本会把 host 的
#    /dev 整个 bind 进来，/dev/null 这类节点最终一定有。
DEV_OK=1
for spec in "null:1:3" "zero:1:5" "full:1:7" "random:1:8" "urandom:1:9" "tty:5:0"; do
  name=${spec%%:*}; rest=${spec#*:}; maj=${rest%%:*}; min=${rest##*:}
  if [ ! -e "$STAGE/dev/$name" ]; then
    mknod "$STAGE/dev/$name" c "$maj" "$min" 2>/dev/null || true
    chmod 666 "$STAGE/dev/$name" 2>/dev/null || true
    # 关键：某些 Android SELinux/沙箱下 mknod 会“返回 0 但什么都没建”，
    # 所以必须回读确认，不能只看退出码。
    [ -e "$STAGE/dev/$name" ] || DEV_OK=0
  fi
done
# /dev/fd、/dev/stdin 是符号链接，很多程序依赖
[ -e "$STAGE/dev/fd" ]   || ln -sf /proc/self/fd "$STAGE/dev/fd" 2>/dev/null || true
[ -e "$STAGE/dev/stdin" ]|| ln -sf /proc/self/fd/0 "$STAGE/dev/stdin" 2>/dev/null || true
[ -e "$STAGE/dev/stdout" ]|| ln -sf /proc/self/fd/1 "$STAGE/dev/stdout" 2>/dev/null || true
[ -e "$STAGE/dev/stderr" ]|| ln -sf /proc/self/fd/2 "$STAGE/dev/stderr" 2>/dev/null || true
[ "$DEV_OK" = "0" ] && warn "mknod 被拒，/dev 节点没建全（进容器时会从 host bind 进来，不影响使用）"

# 3) DNS
#    容器里没有 systemd-resolved，/etc/resolv.conf 若是悬空符号链接就完全没 DNS。
#    先删链接再写实体文件。
if [ -L "$STAGE/etc/resolv.conf" ] && [ ! -e "$STAGE/etc/resolv.conf" ]; then
  rm -f "$STAGE/etc/resolv.conf"
fi
if [ ! -s "$STAGE/etc/resolv.conf" ]; then
  cat > "$STAGE/etc/resolv.conf" <<'EOF'
# 由 10-bootstrap-rootfs.sh 写入；容器内没有 systemd-resolved
nameserver 223.5.5.5
nameserver 8.8.8.8
options timeout:2 attempts:2
EOF
fi

# 4) hosts
if [ ! -f "$STAGE/etc/hosts" ]; then
  cat > "$STAGE/etc/hosts" <<'EOF'
127.0.0.1   localhost
127.0.1.1   cc-haha
::1         localhost ip6-localhost ip6-loopback
EOF
fi

# 5) apt 源
#    Ubuntu 24.04 用 deb822 的 /etc/apt/sources.list.d/ubuntu.sources；
#    arm64/armhf 走 ports.ubuntu.com，amd64/i386 走 archive.ubuntu.com。
apt_rewrite() {
  local host=$1 file
  case "$DISTRO" in
    ubuntu)
      case "$ARCH" in arm64|armhf) suite=ubuntu-ports ;; *) suite=ubuntu ;; esac
      for file in "$STAGE/etc/apt/sources.list" "$STAGE/etc/apt/sources.list.d/ubuntu.sources"; do
        [ -f "$file" ] || continue
        sed -i \
          -e "s#http://ports.ubuntu.com/ubuntu-ports#${host}/${suite}#g" \
          -e "s#http://archive.ubuntu.com/ubuntu#${host}/${suite}#g" \
          -e "s#https://ports.ubuntu.com/ubuntu-ports#${host}/${suite}#g" \
          -e "s#https://archive.ubuntu.com/ubuntu#${host}/${suite}#g" \
          -e "s#http://security.ubuntu.com/ubuntu#${host}/${suite}#g" \
          "$file" 2>/dev/null || true
      done
      # 24.04 的 base 包 sources.list 是空的，只有 .sources；若两者都没命中就补一份
      if ! grep -qE '^URIs:|^deb ' "$STAGE/etc/apt/sources.list.d/ubuntu.sources" "$STAGE/etc/apt/sources.list" 2>/dev/null; then
        cat > "$STAGE/etc/apt/sources.list" <<EOF
deb ${host}/${suite} noble main restricted universe multiverse
deb ${host}/${suite} noble-updates main restricted universe multiverse
deb ${host}/${suite} noble-backports main restricted universe multiverse
deb ${host}/${suite} noble-security main restricted universe multiverse
EOF
      fi
      ;;
    debian)
      for file in "$STAGE/etc/apt/sources.list" "$STAGE/etc/apt/sources.list.d/debian.sources"; do
        [ -f "$file" ] || continue
        sed -i -e "s#http://deb.debian.org/debian#${host}/debian#g" \
               -e "s#http://security.debian.org/debian-security#${host}/debian-security#g" \
               -e "s#https://deb.debian.org/debian#${host}/debian#g" "$file" 2>/dev/null || true
      done
      ;;
  esac
}

APT_HOST=""
case "$APT_MIRROR" in
  official|none) APT_HOST="" ;;
  tuna) APT_HOST="https://mirrors.tuna.tsinghua.edu.cn" ;;
  ustc) APT_HOST="https://mirrors.ustc.edu.cn" ;;
  nju)  APT_HOST="https://mirror.nju.edu.cn" ;;
  auto)
    case "$SRC_DESC" in
      *tuna*)            APT_HOST="https://mirrors.tuna.tsinghua.edu.cn" ;;
      *ustc*)            APT_HOST="https://mirrors.ustc.edu.cn" ;;
      *nju*)             APT_HOST="https://mirror.nju.edu.cn" ;;
      *)                 APT_HOST="" ;;
    esac
    ;;
  *) die "--apt-mirror 只支持 auto|official|tuna|ustc|nju|none" 2 ;;
esac
if [ -n "$APT_HOST" ]; then
  apt_rewrite "$APT_HOST"
  printf 'apt 源 : %s\n' "$APT_HOST"
else
  printf 'apt 源 : 官方（国内建议加 --apt-mirror tuna）\n'
fi

# 6) 一个明显的标记，避免以后有人把半成品当成品
printf 'cc-haha rootfs\n' > "$STAGE/.cc-haha-rootfs"

# ---------- 写 meta 并原子落位 ----------
SIZE_BYTES=$(du -sb "$STAGE" 2>/dev/null | awk '{print $1}' || true)
[ -n "$SIZE_BYTES" ] || SIZE_BYTES=$(du -sk "$STAGE" 2>/dev/null | awk '{print $1*1024}' || echo 0)
CREATED_AT=$(date '+%Y-%m-%dT%H:%M:%S%z' 2>/dev/null || echo unknown)
TAR_SHA=$(sha256sum "$TARBALL" 2>/dev/null | awk '{print $1}' || echo unknown)

cat > "$STAGE/.rootfs-meta" <<EOF
# 由 10-bootstrap-rootfs.sh 生成；删除本文件等于宣告 rootfs 无效
DISTRO=$DISTRO
RELEASE=$RELEASE
ARCH=$ARCH
SOURCE=$SRC_DESC
TARBALL=$TARBALL
TARBALL_SHA256=$TAR_SHA
TARBALL_BYTES=$TAR_BYTES
CREATED_AT=$CREATED_AT
SIZE_BYTES=$SIZE_BYTES
DEV_NODES=$([ "$DEV_OK" = "1" ] && echo ok || echo partial)
APT_MIRROR=${APT_HOST:-official}
EOF

if [ -e "$DEST" ]; then
  # 走到这里说明元数据不匹配或 --force，旧目录已在上面删过；再兜底一次
  rm -rf "$DEST"
fi
mv "$STAGE" "$DEST"
STAGE=""
trap - EXIT INT TERM

# ---------- 收尾 ----------
if [ "$KEEP_TAR" != "1" ] && [ -z "$LOCAL_TAR" ]; then
  case "$TARBALL" in
    "$CACHE_DIR"/*) rm -f "$TARBALL" 2>/dev/null || true ;;
  esac
fi

printf '\n✓ rootfs 就绪：%s\n' "$DEST"
printf '  发行版 %s %s / %s，占用 %s\n' "$DISTRO" "$RELEASE" "$ARCH" "$(human_mb "$SIZE_BYTES")"
printf '  元数据 %s/.rootfs-meta\n' "$DEST"
printf '\n下一步：\n'
if [ -f "$DETECTED_FILE" ]; then
  mode=$(sed -n "s/^MODE=//p" "$DETECTED_FILE" | head -1 | tr -d "'")
else
  mode=""
fi
case "$mode" in
  chroot) printf '  bash 20-enter-chroot.sh --rootfs "%s"\n' "$DEST" ;;
  proot)  printf '  bash 21-enter-proot.sh  --rootfs "%s"\n' "$DEST" ;;
  *)      printf '  bash 20-enter-chroot.sh --rootfs "%s"   # 有 root\n' "$DEST"
          printf '  bash 21-enter-proot.sh  --rootfs "%s"   # 无 root\n' "$DEST" ;;
esac
exit 0
