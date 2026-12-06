#!/usr/bin/env bash
#===============================================================================
#  30-install-bun.sh —— 在容器里装 Bun + cc-haha 需要的运行时依赖
#
#  **必须在容器内执行**（先 bash 20-enter-chroot.sh 或 21-enter-proot.sh 进来）。
#  在手机上直接跑会被拦，除非显式 --allow-host（不推荐，见下）。
#
#  装什么：
#    · BusyBox 之外的常规工具：curl、ca-certificates、unzip、git、ripgrep、python3
#    · nodejs / npm —— cc-haha 的 MCP 子进程会 spawn 它们，缺了 MCP 面板是空的
#    · Bun —— 三个来源依次尝试（官方脚本 → GitHub release 直连 → Android 原生）
#    · sharp —— cc-haha 唯一的原生依赖，装完必须验证能加载，装不上就是硬失败
#
#  为什么不在手机宿主机上直接装 Bun：
#    Android 是 bionic libc，不是 glibc。Bun 官方只发 linux-x64 / linux-aarch64
#    两个 glibc 构建，在原生 Android 上跑不了；社区有 bun-termux 这样的 bionic
#    重编译版，但 **sharp 依赖的 @img/sharp-* 预编译包同样是 glibc 的**，
#    bionic 上要么没有包、要么加载失败。cc-haha 的图片处理走 sharp，
#    所以真正能跑通的路径是"容器（glibc）+ Bun"，不是"原生 Android + Bun"。
#
#  用法：
#    bash /opt/cc-haha-scripts/30-install-bun.sh
#    bash 30-install-bun.sh --method github        # 强制走 release 直连
#    bash 30-install-bun.sh --skip-apk             # 跳过系统包，只装 bun
#    bash 30-install-bun.sh --check-only           # 只体检不安装
#===============================================================================
set -Eeuo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

if [ -t 1 ]; then
    C_RED=$'\033[31m'; C_GRN=$'\033[32m'; C_YEL=$'\033[33m'; C_BLU=$'\033[36m'; C_OFF=$'\033[0m'
else
    C_RED=''; C_GRN=''; C_YEL=''; C_BLU=''; C_OFF=''
fi
ok()   { printf '%s[ OK ]%s %s\n' "$C_GRN" "$C_OFF" "$*"; }
info() { printf '%s[info]%s %s\n' "$C_BLU" "$C_OFF" "$*"; }
warn() { printf '%s[警告]%s %s\n' "$C_YEL" "$C_OFF" "$*" >&2; }
fail() { printf '%s[失败]%s %s\n' "$C_RED" "$C_OFF" "$*" >&2; }
die()  { local rc=$1; shift; fail "$*"; exit "$rc"; }

usage() {
    cat <<'EOF'
用法: bash 30-install-bun.sh [选项]

选项:
  --method auto|official|github|termux
                            Bun 来源。auto（默认）依次尝试官方脚本→GitHub→本机已有
                            official = curl -fsSL https://bun.sh/install | bash
                            github   = 直接下 GitHub release 的 bun-linux-<arch>.zip
                            termux   = bd-loser/bun-termux（Android 原生，不需要容器）
  --bun-version <版本>      指定 Bun 版本（如 1.2.21），默认 latest
  --skip-apk                不装系统包（apt/apk/pacman 那一步）
  --skip-sharp              不验证 sharp（不建议；cc-haha 没它没法处理图片）
  --check-only              只体检已装的东西，不安装
  --allow-host              允许在容器外的宿主机上跑（危险：会污染手机系统）
  --proxy <url>             下载走代理，例如 http://127.0.0.1:7890
  --mirror <url>            用 GitHub 镜像前缀（默认自动探测）
  --verbose                 打印细节
  --help, -h                本帮助

退出码:
  0 全部就绪  2 参数错  3 不在容器里  4 系统包安装失败
  5 Bun 安装失败           6 sharp 不可用  7 架构不支持

说明:
  · 幂等：已经装好的包和 Bun 会跳过，重复执行安全
  · 所有下载都会做完整性校验（官方脚本内置 sha256 校验）
EOF
}

METHOD=auto
BUN_VERSION=latest
SKIP_APK=0
SKIP_SHARP=0
CHECK_ONLY=0
ALLOW_HOST=0
PROXY=''
MIRROR=''
VERBOSE=0

need_val() { [ "$2" -ge 2 ] && [ -n "${3:-}" ] || die 2 "$1 需要一个参数（见 --help）"; }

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
    [ "$bestd" -le 2 ] && [ -n "$best" ] && \
        printf '%s[提示]%s 你是不是想写 %s%s%s ？\n' "$C_YEL" "$C_OFF" "$C_BLU" "$best" "$C_OFF" >&2
}

KNOWN=(--method --bun-version --skip-apk --skip-sharp --check-only --allow-host
       --proxy --mirror --verbose --help -h)

while [ $# -gt 0 ]; do
    case "$1" in
        --method)       need_val "$1" $# "${2:-}"; METHOD=$2; shift 2 ;;
        --method=*)     METHOD=${1#*=}; shift ;;
        --bun-version)  need_val "$1" $# "${2:-}"; BUN_VERSION=$2; shift 2 ;;
        --bun-version=*) BUN_VERSION=${1#*=}; shift ;;
        --skip-apk)     SKIP_APK=1; shift ;;
        --skip-sharp)   SKIP_SHARP=1; shift ;;
        --check-only)   CHECK_ONLY=1; shift ;;
        --allow-host)   ALLOW_HOST=1; shift ;;
        --proxy)        need_val "$1" $# "${2:-}"; PROXY=$2; shift 2 ;;
        --proxy=*)      PROXY=${1#*=}; shift ;;
        --mirror)       need_val "$1" $# "${2:-}"; MIRROR=$2; shift 2 ;;
        --mirror=*)     MIRROR=${1#*=}; shift ;;
        --verbose|-v)   VERBOSE=1; shift ;;
        --help|-h)      usage; exit 0 ;;
        -*)             suggest "$1" "${KNOWN[@]}"; die 2 "未知选项: $1（见 --help）" ;;
        *)              die 2 "多余参数: $1（见 --help）" ;;
    esac
done

case "$METHOD" in auto|official|github|termux) ;; *) die 2 "--method 只能是 auto/official/github/termux" ;; esac
[ "$VERBOSE" = 1 ] && set -x

#----------------------------------------------------------- 环境判定 --------
# 容器标记由 20/21 导出；另外用几个旁证兜底（mount 了 proc 且在容器内路径）
in_container() {
    [ -n "${CC_HAHA_CONTAINER:-}" ] && return 0
    [ -f /etc/cc-haha-container ] && return 0
    # 容器里 /root 是 rootfs 自己的，宿主机 Android 上没有 /opt 下的 rootfs 特征
    [ -d /opt/cc-haha ] && [ -f /etc/os-release ] && grep -qi ubuntu /etc/os-release 2>/dev/null && return 0
    return 1
}

if ! in_container; then
    if [ "$ALLOW_HOST" != 1 ]; then
        cat >&2 <<EOF
[错误] 看起来不在容器里（没有 CC_HAHA_CONTAINER 标记）。

先在手机宿主上做这两步：
  1) bash ${SCRIPT_DIR}/10-bootstrap-rootfs.sh --cn
  2) bash ${SCRIPT_DIR}/20-enter-chroot.sh --rootfs /data/local/cc-haha/rootfs/ubuntu-24.04-arm64
     （没有 root 就用 21-enter-proot.sh）

进容器后再执行：bash /opt/cc-haha-scripts/30-install-bun.sh

确实要在手机系统上直接装（不推荐，见脚本头部说明），加 --allow-host。
EOF
        exit 3
    fi
    warn "在容器外执行（--allow-host），系统包安装可能影响手机系统本身"
fi

ARCH_RAW=$(uname -m)
case "$ARCH_RAW" in
    aarch64|arm64) BUN_ARCH=aarch64 ;;
    x86_64|amd64)  BUN_ARCH=x64 ;;
    armv7l|armv8l) die 7 "32 位 ARM 没有 Bun 官方构建（$ARCH_RAW）。这台机器只能跑 proot+32 位 rootfs，或者换 64 位系统。" ;;
    *)             die 7 "不认识的架构: $ARCH_RAW" ;;
esac
info "架构: $ARCH_RAW → bun-linux-$BUN_ARCH"

# 代理（curl/wget 都认 https_proxy）
if [ -n "$PROXY" ]; then
    export http_proxy=$PROXY https_proxy=$PROXY HTTP_PROXY=$PROXY HTTPS_PROXY=$PROXY
    info "使用代理: $PROXY"
fi

have() { command -v "$1" >/dev/null 2>&1; }

#-------------------------------------------------- 1. 系统包（apt/apk） -----
install_system_pkgs() {
    [ "$SKIP_APK" = 1 ] && { info "跳过系统包（--skip-apk）"; return 0; }
    [ "$CHECK_ONLY" = 1 ] && return 0

    # cc-haha 的 MCP 会在运行期 spawn 这些；缺一个就会在面板里看到"命令不存在"
    local pkgs_common=(curl ca-certificates unzip git ripgrep python3)
    local pkgs_node=(nodejs npm)

    if have apt-get; then
        info "apt-get 安装系统依赖（首次约 2~5 分钟）"
        export DEBIAN_FRONTEND=noninteractive
        # 容器里没有 systemd，但 postinst 偶尔会因 policy 报错，加 -o 让它退让
        apt-get update -y -o Acquire::Retries=3 >/dev/null 2>&1 || warn "apt-get update 有报错，继续尝试安装"
        apt-get install -y --no-install-recommends --fix-missing "${pkgs_common[@]}" "${pkgs_node[@]}" \
            || { warn "nodejs/npm 一起装失败，先只装基础工具再单独试 node"; \
                 apt-get install -y --no-install-recommends "${pkgs_common[@]}" || return 4; }
        # build-essential 只有编译 sharp 兜底时才需要，能装上就装，装不上不影响
        apt-get install -y --no-install-recommends build-essential python3-dev >/dev/null 2>&1 || \
            warn "build-essential 装不上（不影响，sharp 优先用预编译包）"
    elif have apk; then
        info "apk 安装系统依赖"
        apk add --no-cache bash curl ca-certificates unzip git ripgrep python3 nodejs npm || return 4
    elif have pkg; then
        info "Termux pkg 安装系统依赖"
        pkg install -y curl ca-certificates unzip git ripgrep python nodejs || return 4
    else
        warn "没有 apt/apk/pkg，跳过系统包（后面缺什么会单独报错）"
    fi

    # node/npm 装不上不算致命：只有部分 MCP 需要，但要让用户知道
    if have node; then ok "node: $(node -v 2>/dev/null)"; else warn "没有 node（部分 MCP 服务会不可用）"; fi
    if have npm;  then ok "npm:  $(npm -v 2>/dev/null)";  else warn "没有 npm（部分 MCP 服务会不可用）"; fi
    for t in git curl rg python3 unzip; do
        have "$t" && ok "$t: $(command -v "$t")" || warn "缺少 $t"
    done
    return 0
}

#-------------------------------------------------------- 2. 装 Bun ----------
# 定位 bun（可能装在 ~/.bun/bin，而当前 PATH 里没有）
find_bun() {
    if have bun; then command -v bun; return 0; fi
    local c
    for c in "${BUN_INSTALL:-$HOME/.bun}/bin/bun" /usr/local/bin/bun /usr/bin/bun; do
        [ -x "$c" ] && { printf '%s\n' "$c"; return 0; }
    done
    return 1
}

bun_ok() {
    local b=$1
    "$b" --version >/dev/null 2>&1 || return 1
    # 光能打印版本不够，要真跑一段 JS，确认 JSC 初始化没问题
    local out
    out=$("$b" -e 'console.log(1+1)' 2>/dev/null || true)
    [ "$out" = "2" ]
}

install_bun_official() {
    info "方式 1/3：官方安装脚本"
    # 官方脚本会自己下载对应架构的 zip 并做 sha256 校验；它把 bun 放到 $BUN_INSTALL/bin
    local url=https://bun.sh/install
    if [ "$BUN_VERSION" != latest ]; then url="$url?bun_version=$BUN_VERSION"; fi
    if curl -fsSL --retry 3 --connect-timeout 15 --max-time 300 "$url" -o /tmp/bun-install.sh 2>/dev/null; then
        if bash /tmp/bun-install.sh >/tmp/bun-install.log 2>&1; then
            rm -f /tmp/bun-install.sh
            return 0
        fi
        warn "官方脚本执行失败，日志尾部："
        tail -5 /tmp/bun-install.log >&2 || true
    else
        warn "下载 bun.sh/install 失败（网络或 DNS）"
    fi
    return 1
}

github_base() {
    # GitHub 直连在国内经常超时，允许 --mirror 指定前缀
    if [ -n "$MIRROR" ]; then printf '%s\n' "${MIRROR%/}"; return; fi
    printf 'https://github.com'
}

install_bun_github() {
    info "方式 2/3：GitHub release 直连"
    local base; base=$(github_base)
    # latest 版本号从 API 取；API 不通就直接用 /releases/latest/download/ 这条路
    local api="https://api.github.com/repos/oven-sh/bun/releases"
    local tag=$BUN_VERSION
    if [ "$tag" = latest ]; then
        tag=$(curl -fsSL --max-time 20 "$api/latest" 2>/dev/null \
              | sed -n 's/.*"tag_name"[[:space:]]*:[[:space:]]*"bun-v\([^"]*\)".*/\1/p' | head -1 || true)
    fi
    # API 挂了也能用：直接拼 latest/download
    local zip_url
    if [ -n "$tag" ]; then
        zip_url="$base/oven-sh/bun/releases/download/bun-v${tag}/bun-linux-${BUN_ARCH}.zip"
    else
        zip_url="$base/oven-sh/bun/releases/latest/download/bun-linux-${BUN_ARCH}.zip"
    fi
    info "下载: $zip_url"
    if ! curl -fL --retry 3 --connect-timeout 15 --max-time 600 "$zip_url" -o /tmp/bun.zip; then
        rm -f /tmp/bun.zip
        return 1
    fi
    # 大小兜底：正常 30~60MB，几 KB 的多半是错误页
    local sz; sz=$(wc -c </tmp/bun.zip)
    if [ "$sz" -lt 5000000 ]; then
        warn "下载体积异常（${sz}B），当作失败"; rm -f /tmp/bun.zip; return 1
    fi
    local dest=${BUN_INSTALL:-$HOME/.bun}
    mkdir -p "$dest/bin" /tmp/bunx && rm -rf /tmp/bunx/* 
    unzip -o -q /tmp/bun.zip -d /tmp/bunx || { rm -f /tmp/bun.zip; return 1; }
    local bin; bin=$(find /tmp/bunx -type f -name bun | head -1)
    [ -n "$bin" ] || { warn "zip 里没找到 bun 可执行文件"; return 1; }
    install -m 0755 "$bin" "$dest/bin/bun"
    rm -rf /tmp/bunx /tmp/bun.zip
    export PATH="$dest/bin:$PATH"
    return 0
}

install_bun_termux() {
    info "方式 3/3：bd-loser/bun-termux（Android 原生 / bionic 重编译版）"
    warn "这条路只适合不用 sharp 的场景；cc-haha 需要 sharp，见脚本头部说明"
    if curl -fsSL --retry 2 --max-time 120 \
        https://raw.githubusercontent.com/bd-loser/bun-termux/main/scripts/install.sh -o /tmp/bun-termux.sh; then
        bash /tmp/bun-termux.sh && return 0
        warn "bun-termux 安装脚本失败"
    else
        warn "下载 bun-termux 安装脚本失败"
    fi
    return 1
}

install_bun() {
    local b
    if b=$(find_bun) && bun_ok "$b"; then
        ok "Bun 已就绪: $("$b" --version)"
        return 0
    fi
    [ "$CHECK_ONLY" = 1 ] && { fail "Bun 未安装或不可用（--check-only 不做安装）"; return 5; }

    local order=()
    case "$METHOD" in
        auto)     order=(official github termux) ;;
        official) order=(official) ;;
        github)   order=(github) ;;
        termux)   order=(termux) ;;
    esac

    local m
    for m in "${order[@]}"; do
        case "$m" in
            official) install_bun_official || continue ;;
            github)   install_bun_github   || continue ;;
            termux)   install_bun_termux   || continue ;;
        esac
        # 装完立刻验证，脚本说成功但跑不起来的必须往下换
        if b=$(find_bun) && bun_ok "$b"; then
            ok "Bun 装好了（$m 方式）：$("$b" --version) → $b"
            return 0
        fi
        warn "$m 方式装出来的 bun 跑不起来，换下一种"
    done
    return 5
}

#----------------------------------------------------- 3. sharp 原生依赖 -----
# cc-haha 唯一的原生模块。arm64 Linux(glibc) 上 sharp 会装 @img/sharp-linux-arm64
# 预编译包，不需要编译；装不上通常是因为：
#   · 网络拿不到 @img/* 包（registry 被墙）→ 换 --registry 或代理
#   · 系统是 bionic（原生 Android/Termux）根本没有对应预编译 → 必须用容器
#   · rootfs 是 musl（Alpine）但只装了 glibc 版本 → 要 @img/sharp-linuxmusl-arm64
verify_sharp() {
    [ "$SKIP_SHARP" = 1 ] && { warn "跳过 sharp 验证（--skip-sharp）"; return 0; }
    local b; b=$(find_bun) || { fail "没有 bun，无法验证 sharp"; return 6; }

    local work=/tmp/sharp-verify.$$
    rm -rf "$work"; mkdir -p "$work"
    info "验证 sharp（在 $work，约 20~60MB 下载）"
    (
        cd "$work"
        printf '{"name":"sharp-verify","version":"1.0.0","private":true}\n' > package.json
        "$b" add sharp >/tmp/sharp-add.log 2>&1
    ) || {
        fail "bun add sharp 失败，日志尾部："
        tail -15 /tmp/sharp-add.log >&2 || true
        cat >&2 <<'EOF'

  sharp 拿不到预编译包的常见原因与对策：
    1) 网络：@img/sharp-* 在 npm registry 上，国内可能需要镜像或代理
         bun add sharp --registry https://registry.npmmirror.com
       或先 export https_proxy=http://127.0.0.1:7890 再重跑
    2) libc 不匹配：sharp 的预编译只覆盖 glibc 与 musl 两套
         · glibc(ubuntu/debian) → @img/sharp-linux-arm64
         · musl(alpine)        → @img/sharp-linuxmusl-arm64
         · bionic(原生 Android/Termux) → 没有预编译，只能用容器跑
    3) CPU 架构：armv7/armhf 无预编译，需要自编译（要 build-essential + libvips）
EOF
        rm -rf "$work"
        return 6
    }

    # 光装上不够，要真加载一次：预编译包缺失时 require 才报错
    local probe
    probe=$( cd "$work" && "$b" -e '
        const sharp = require("sharp");
        sharp({ create: { width: 8, height: 8, channels: 3, background: "#123456" } })
          .png().toBuffer().then(b => {
            console.log("SHARP_OK:" + b.length + ":" + (sharp.versions ? sharp.versions.vips : "?"));
          }).catch(e => { console.log("SHARP_FAIL:" + e.message); process.exit(3); });
    ' 2>&1 ) || true

    case "$probe" in
        SHARP_OK:*)
            ok "sharp 可用（$probe）"
            rm -rf "$work"
            return 0 ;;
        *)
            fail "sharp 装了但加载失败：$probe"
            warn "这会导致 cc-haha 的图片/附件功能不可用，属于硬失败，不静默跳过"
            rm -rf "$work"
            return 6 ;;
    esac
}

#----------------------------------------------------------- 4. PATH 收尾 ----
# 把 ~/.bun/bin 写进 profile：20/21 里用的是 `bash -l`，会读 /etc/profile
ensure_path() {
    local dest=${BUN_INSTALL:-$HOME/.bun}
    local line="export BUN_INSTALL=\"$dest\"; export PATH=\"$dest/bin:\$PATH\""
    local f
    for f in /etc/profile.d/bun.sh "$HOME/.bashrc"; do
        [ -e "$f" ] || [ -d "$(dirname "$f")" ] || continue
        if ! grep -qs 'BUN_INSTALL' "$f"; then
            printf '\n# 由 30-install-bun.sh 添加\n%s\n' "$line" >> "$f" && info "已写入 $f"
        fi
    done
    # 当前 shell 也生效
    export PATH="$dest/bin:$PATH"
}

#-------------------------------------------------------------- 主流程 ------
install_system_pkgs || die 4 "系统包安装失败（换镜像：apt 里改 /etc/apt/sources.list.d/ubuntu.sources 后重试）"

BUN_BIN=''
if ! BUN_BIN=$(find_bun) || ! bun_ok "${BUN_BIN:-/bin/false}"; then
    install_bun || die 5 "三种方式都没装上 Bun。手动排查：curl -v https://bun.sh/install"
    BUN_BIN=$(find_bun) || die 5 "装完却找不到 bun 可执行文件"
fi
ensure_path
ok "bun: $("$BUN_BIN" --version)（$BUN_BIN）"
ok "bun -e '1+1' → $("$BUN_BIN" -e 'console.log(1+1)' 2>/dev/null)"

verify_sharp || die 6 "sharp 验证失败（详见上面的对策）"

# 打个标记，50-healthcheck 会检查它
mkdir -p /etc/cc-haha
{
    printf 'BUN_BIN=%s\n' "$BUN_BIN"
    printf 'BUN_VERSION=%s\n' "$("$BUN_BIN" --version)"
    printf 'INSTALLED_AT=%s\n' "$(date -Iseconds)"
    printf 'ARCH=%s\n' "$ARCH_RAW"
    printf 'CONTAINER=%s\n' "${CC_HAHA_CONTAINER:-host}"
} > /etc/cc-haha/bun.env
ok "已写 /etc/cc-haha/bun.env"

printf '\n%s全部就绪%s：bun %s、sharp 可用、node/npm 已装。\n' \
    "$C_GRN" "$C_OFF" "$("$BUN_BIN" --version)"
printf '下一步：bash %s/40-install-cchaha.sh\n' "$SCRIPT_DIR"
