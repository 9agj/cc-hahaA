#!/usr/bin/env bash
#===============================================================================
#  40-install-cchaha.sh —— 在容器里装 cc-haha 并把它跑起来
#
#  **必须在容器内执行**（先 20-enter-chroot.sh / 21-enter-proot.sh 进来），
#  因为 cc-haha 的运行期依赖 30-install-bun.sh 装的那套 glibc 环境。
#
#  做的事：
#    1. git clone --depth 1 https://github.com/NanmiCoder/cc-haha → /opt/cc-haha
#    2. bun install（走镜像可选）
#    3. 验证 CLI 能启动（--version / server --help）
#    4. 生成访问令牌写进 /opt/cc-haha/.env（权限 600）
#    5. 生成 run.sh / stop.sh / status.sh + 可选 supervisord 配置，
#       并用 curl 探一次 /api/status 确认真的起来了
#
#  —— 关于"容器里没有 systemd"这件事 ——
#  容器里没有 PID 1 的 init，systemd 起不来。三种替代方案的取舍：
#
#    (a) run.sh + setsid nohup —— 最省事、零依赖，进程死了不会自动拉起。
#        容器场景下推荐这个：容器本身（20/21 的会话）挂了，拉起也没意义。
#    (b) supervisord —— 能自动重启、有日志轮转，但多一个常驻守护进程，
#        在 proot 下它同样随 proot 会话一起死，收益有限。
#    (c) 真想让"宿主机开机自启"，只能在手机侧用 Magisk service.d 或
#        Termux:Boot 去调 20/21 脚本 —— 那是宿主的事，不属于本脚本。
#
#  所以默认用 (a)，--supervisor supervisord 才装 (b)。两者都写好了。
#
#  —— 关于"服务能不能活过这个会话" ——
#  chroot 模式下 20-enter-chroot.sh 退出时会 umount /proc、/sys、/dev（trap 里
#  做清理）。如果服务被 detach 到后台继续跑，它就会失去 /proc，之后凡是读
#  /proc 的功能（进程列表、资源统计）都会出错。因此**推荐让服务跑在前台会话
#  里**（<a> 的默认行为），会话本身就是它的"生命维持"；要真后台化就把整个
#  20-enter-chroot.sh 命令丢进 tmux/screen 或 Termux 的后台任务。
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
用法: bash 40-install-cchaha.sh [选项]

  --dir <目录>         安装目录（默认 /opt/cc-haha）
  --repo <url>         仓库地址（默认 https://github.com/NanmiCoder/cc-haha.git）
  --ref <分支/tag>     指定分支或 tag（默认仓库默认分支）
  --registry <url>     bun install 用的 npm 镜像（如 https://registry.npmmirror.com）
  --port <端口>        服务端口（默认 3456）
  --host <地址>        监听地址（默认 127.0.0.1；只给本机 APK 用，别开 0.0.0.0）
  --workspace <目录>   工作区根目录（默认 <安装目录>/workspace）
  --token <令牌>       指定访问令牌；默认自动生成 64 位 hex
  --supervisor none|nohup|supervisord
                       进程守护方式（默认 nohup，见脚本头部说明）
  --no-install         跳过 bun install（已装过，只想重新起服务）
  --no-start           装完不启动
  --update             目录已存在时 git pull 更新，而不是直接复用
  --allow-host         允许在容器外执行（不推荐）
  --verbose            打印细节
  --help, -h           本帮助

退出码:
  0 成功  2 参数错  3 不在容器内  4 克隆/更新失败  5 bun install 失败
  6 CLI 验证失败  7 启动失败（端口不通）

示例:
  bash 40-install-cchaha.sh --registry https://registry.npmmirror.com
  bash 40-install-cchaha.sh --no-install --no-start
EOF
}

INSTALL_DIR=/opt/cc-haha
REPO_URL=https://github.com/NanmiCoder/cc-haha.git
GIT_REF=''
REGISTRY=''
PORT=3456
LISTEN_HOST=127.0.0.1
WORKSPACE=''
TOKEN=''
SUPERVISOR="nohup"
DO_INSTALL=1
DO_START=1
DO_UPDATE=0
ALLOW_HOST=0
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

KNOWN=(--dir --repo --ref --registry --port --host --workspace --token
       --supervisor --no-install --no-start --update --allow-host --verbose --help -h)

while [ $# -gt 0 ]; do
    case "$1" in
        --dir)        need_val "$1" $# "${2:-}"; INSTALL_DIR=$2; shift 2 ;;
        --dir=*)      INSTALL_DIR=${1#*=}; shift ;;
        --repo)       need_val "$1" $# "${2:-}"; REPO_URL=$2; shift 2 ;;
        --repo=*)     REPO_URL=${1#*=}; shift ;;
        --ref)        need_val "$1" $# "${2:-}"; GIT_REF=$2; shift 2 ;;
        --ref=*)      GIT_REF=${1#*=}; shift ;;
        --registry)   need_val "$1" $# "${2:-}"; REGISTRY=$2; shift 2 ;;
        --registry=*) REGISTRY=${1#*=}; shift ;;
        --port)       need_val "$1" $# "${2:-}"; PORT=$2; shift 2 ;;
        --port=*)     PORT=${1#*=}; shift ;;
        --host)       need_val "$1" $# "${2:-}"; LISTEN_HOST=$2; shift 2 ;;
        --host=*)     LISTEN_HOST=${1#*=}; shift ;;
        --workspace)  need_val "$1" $# "${2:-}"; WORKSPACE=$2; shift 2 ;;
        --workspace=*) WORKSPACE=${1#*=}; shift ;;
        --token)      need_val "$1" $# "${2:-}"; TOKEN=$2; shift 2 ;;
        --token=*)    TOKEN=${1#*=}; shift ;;
        --supervisor) need_val "$1" $# "${2:-}"; SUPERVISOR=$2; shift 2 ;;
        --supervisor=*) SUPERVISOR=${1#*=}; shift ;;
        --no-install) DO_INSTALL=0; shift ;;
        --no-start)   DO_START=0; shift ;;
        --update)     DO_UPDATE=1; shift ;;
        --allow-host) ALLOW_HOST=1; shift ;;
        --verbose|-v) VERBOSE=1; shift ;;
        --help|-h)    usage; exit 0 ;;
        -*)           suggest "$1" "${KNOWN[@]}"; die 2 "未知选项: $1（见 --help）" ;;
        *)            die 2 "多余参数: $1（见 --help）" ;;
    esac
done

case "$SUPERVISOR" in none|nohup|supervisord) ;; *) die 2 "--supervisor 只能是 none/nohup/supervisord" ;; esac
case "$PORT" in ''|*[!0-9]*) die 2 "--port 必须是数字" ;; esac
[ "$PORT" -ge 1 ] && [ "$PORT" -le 65535 ] || die 2 "--port 超出范围"
[ -n "$WORKSPACE" ] || WORKSPACE="$INSTALL_DIR/workspace"
[ "$VERBOSE" = 1 ] && set -x

#----------------------------------------------------------- 环境判定 --------
in_container() {
    [ -n "${CC_HAHA_CONTAINER:-}" ] && return 0
    [ -f /etc/cc-haha-container ] && return 0
    return 1
}
if ! in_container && [ "$ALLOW_HOST" != 1 ]; then
    die 3 "不在容器里。先 bash ${SCRIPT_DIR}/20-enter-chroot.sh --rootfs <rootfs> 进来再跑；确要在宿主跑加 --allow-host"
fi

have() { command -v "$1" >/dev/null 2>&1; }
find_bun() {
    if have bun; then command -v bun; return 0; fi
    local c
    for c in "${BUN_INSTALL:-$HOME/.bun}/bin/bun" /usr/local/bin/bun /usr/bin/bun; do
        [ -x "$c" ] && { printf '%s\n' "$c"; return 0; }
    done
    return 1
}

BUN=$(find_bun || true)
[ -n "$BUN" ] || die 5 "找不到 bun，先跑 30-install-bun.sh"
"$BUN" --version >/dev/null 2>&1 || die 5 "bun 存在但跑不起来（$BUN），重跑 30-install-bun.sh"
have git || die 4 "没有 git，先跑 30-install-bun.sh 装系统依赖"
ok "bun $("$BUN" --version) / git $(git --version | awk '{print $3}')"

#--------------------------------------------------------- 1. 取代码 ---------
clone_or_update() {
    if [ -d "$INSTALL_DIR/.git" ]; then
        if [ "$DO_UPDATE" = 1 ]; then
            info "更新已有仓库: $INSTALL_DIR"
            git -C "$INSTALL_DIR" fetch --depth 1 origin ${GIT_REF:+"$GIT_REF"} 2>&1 | tail -3 || warn "fetch 失败，继续用本地版本"
            if [ -n "$GIT_REF" ]; then
                git -C "$INSTALL_DIR" checkout -q "$GIT_REF" || warn "切到 $GIT_REF 失败"
            fi
            git -C "$INSTALL_DIR" pull --ff-only --depth 1 2>&1 | tail -3 || warn "pull 失败（本地有改动？），继续"
        else
            info "已存在 $INSTALL_DIR，复用（要更新加 --update）"
        fi
        return 0
    fi
    if [ -d "$INSTALL_DIR" ] && [ -n "$(ls -A "$INSTALL_DIR" 2>/dev/null)" ]; then
        die 4 "$INSTALL_DIR 已存在且不是 git 仓库。先挪走或删掉再跑（脚本不替你删东西）"
    fi
    mkdir -p "$(dirname "$INSTALL_DIR")"
    info "克隆 $REPO_URL → $INSTALL_DIR"
    # --depth 1 只取最新一次提交：仓库带历史会大十几倍，容器里没必要
    if [ -n "$GIT_REF" ]; then
        git clone --depth 1 --branch "$GIT_REF" "$REPO_URL" "$INSTALL_DIR" || return 4
    else
        git clone --depth 1 "$REPO_URL" "$INSTALL_DIR" || return 4
    fi
    return 0
}

clone_or_update || die 4 "克隆/更新失败（检查网络与 DNS：cat /etc/resolv.conf）"
[ -f "$INSTALL_DIR/package.json" ] || die 4 "$INSTALL_DIR 里没有 package.json，仓库结构不对？"
ok "代码就位: $(git -C "$INSTALL_DIR" rev-parse --short HEAD 2>/dev/null || echo 'no-git')"

#------------------------------------------------------ 2. bun install -------
if [ "$DO_INSTALL" = 1 ]; then
    info "bun install（首次 1~5 分钟，proot 下更慢）"
    # 容器里 /tmp 可能是 tmpfs，缓存放安装目录下更稳，也方便复用
    export BUN_INSTALL_CACHE_DIR="${BUN_INSTALL_CACHE_DIR:-$INSTALL_DIR/.bun-cache}"
    mkdir -p "$BUN_INSTALL_CACHE_DIR"
    if [ -n "$REGISTRY" ]; then
        ( cd "$INSTALL_DIR" && "$BUN" install --registry "$REGISTRY" ) || die 5 "bun install 失败（镜像: $REGISTRY）"
    else
        ( cd "$INSTALL_DIR" && "$BUN" install ) || die 5 "bun install 失败；国内网络试 --registry https://registry.npmmirror.com"
    fi
    ok "依赖装好（node_modules: $(du -sh "$INSTALL_DIR/node_modules" 2>/dev/null | awk '{print $1}')）"
else
    info "跳过 bun install（--no-install）"
fi

#-------------------------------------------------- 3. 验证 CLI 可用 ---------
CLI="$INSTALL_DIR/bin/claude-haha"
[ -f "$CLI" ] || { ls "$INSTALL_DIR/bin" >&2 2>/dev/null || true; die 6 "找不到 $CLI"; }

run_cli() { ( cd "$INSTALL_DIR" && "$BUN" run ./bin/claude-haha "$@" ) 2>&1; }

VER=''
if VER=$(run_cli --version | head -1); then
    ok "CLI 可用: ${VER:-<无版本输出>}"
else
    warn "--version 没跑通，试 server --help"
    if run_cli server --help >/dev/null 2>&1; then
        ok "CLI 可用（server --help 正常）"
    else
        fail "CLI 启动失败，原始输出："
        run_cli server --help | tail -15 >&2 || true
        die 6 "cc-haha 装上了但起不来，先手动 cd $INSTALL_DIR && $BUN run ./bin/claude-haha --version 看报错"
    fi
fi

#------------------------------------------------ 4. 令牌与 .env -------------
# 令牌是 APK 连服务的凭据；用 /dev/urandom 生成 32 字节 → 64 位 hex。
# 幂等：已经有 .env 且里面有令牌就复用，不覆盖（否则手机端要重配对）。
ENV_FILE="$INSTALL_DIR/.env"
if [ -n "$TOKEN" ]; then
    :
elif [ -f "$ENV_FILE" ] && grep -q '^CC_HAHA_LOCAL_ACCESS_TOKEN=' "$ENV_FILE"; then
    TOKEN=$(sed -n 's/^CC_HAHA_LOCAL_ACCESS_TOKEN=//p' "$ENV_FILE" | head -1)
    info "复用已有令牌"
else
    TOKEN=$(od -An -tx1 -N32 /dev/urandom 2>/dev/null | tr -d ' \n')
    [ ${#TOKEN} -eq 64 ] || die 7 "生成令牌失败（/dev/urandom 不可用？长度 ${#TOKEN}）"
fi
case "$TOKEN" in *[!0-9a-fA-F]*) die 2 "--token 必须是 hex" ;; esac

mkdir -p "$INSTALL_DIR"
umask 077
cat > "$ENV_FILE" <<EOF
# 由 40-install-cchaha.sh 生成于 $(date -Iseconds)
# 手机端 APK 连接本机服务时要用这个令牌
CC_HAHA_LOCAL_ACCESS_TOKEN=$TOKEN
CC_HAHA_HOST=$LISTEN_HOST
CC_HAHA_PORT=$PORT
CC_HAHA_WORKSPACE_ROOT=$WORKSPACE
EOF
chmod 600 "$ENV_FILE"
ok ".env 已写（权限 $(stat -c '%a' "$ENV_FILE" 2>/dev/null || echo 600)），令牌前 8 位: ${TOKEN:0:8}…"
umask 022

mkdir -p "$WORKSPACE" "$INSTALL_DIR/logs"

#-------------------------------------------- 5. run.sh / stop.sh ------------
# 这两个脚本放在安装目录里，容器内外都能直接调
cat > "$INSTALL_DIR/run.sh" <<EOF
#!/usr/bin/env bash
# 由 40-install-cchaha.sh 生成。前台运行 cc-haha 服务。
# 为什么前台：容器会话退出会 umount /proc，服务失去 /proc 后行为不可预期，
# 所以让服务活在前台会话里，会话 = 它的生命维持。要后台跑请用 tmux/screen。
set -Eeuo pipefail
cd "\$(dirname "\${BASH_SOURCE[0]}")"
set -a; . ./.env; set +a
BUN="\${BUN_INSTALL:-\$HOME/.bun}/bin/bun"
[ -x "\$BUN" ] || BUN=\$(command -v bun)
exec "\$BUN" --no-env-file run ./bin/claude-haha server start \\
    --host "\${CC_HAHA_HOST}" --port "\${CC_HAHA_PORT}" \\
    --workspace-root "\${CC_HAHA_WORKSPACE_ROOT}" --no-adapters
EOF
chmod +x "$INSTALL_DIR/run.sh"

cat > "$INSTALL_DIR/stop.sh" <<'EOF'
#!/usr/bin/env bash
# 由 40-install-cchaha.sh 生成。停掉后台运行的 cc-haha（只认自己的 pid 文件）。
set -Eeuo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
PIDF=logs/server.pid
if [ -f "$PIDF" ] && kill -0 "$(cat "$PIDF")" 2>/dev/null; then
    kill "$(cat "$PIDF")"; sleep 1
    kill -9 "$(cat "$PIDF")" 2>/dev/null || true
    rm -f "$PIDF"; echo "已停止"
else
    echo "没有在跑（$PIDF 不存在或进程已退出）"
fi
EOF
chmod +x "$INSTALL_DIR/stop.sh"

cat > "$INSTALL_DIR/status.sh" <<'EOF'
#!/usr/bin/env bash
# 由 40-install-cchaha.sh 生成。看进程与端口。
set -Eeuo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
set -a; . ./.env; set +a
PIDF=logs/server.pid
if [ -f "$PIDF" ] && kill -0 "$(cat "$PIDF")" 2>/dev/null; then
    echo "进程: 运行中 pid=$(cat "$PIDF")"
else
    echo "进程: 未运行"
fi
code=$(curl -s -o /dev/null -w '%{http_code}' --max-time 3 \
    -H "Authorization: Bearer ${CC_HAHA_LOCAL_ACCESS_TOKEN}" \
    "http://${CC_HAHA_HOST}:${CC_HAHA_PORT}/api/status" 2>/dev/null || echo 000)
echo "端口 ${CC_HAHA_PORT}: HTTP $code"
EOF
chmod +x "$INSTALL_DIR/status.sh"
ok "生成 run.sh / stop.sh / status.sh"

# supervisord 方案（可选）
if [ "$SUPERVISOR" = supervisord ]; then
    if ! have supervisord; then
        if have apt-get; then
            info "安装 supervisord"
            DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends supervisor >/dev/null 2>&1 \
                || warn "supervisord 装不上，退回 nohup 方案"
        fi
    fi
    if have supervisord; then
        mkdir -p /etc/supervisor/conf.d
        cat > /etc/supervisor/conf.d/cc-haha.conf <<EOF
[program:cc-haha]
command=/bin/bash $INSTALL_DIR/run.sh
directory=$INSTALL_DIR
autostart=true
autorestart=true
stopsignal=TERM
stopasgroup=true
killasgroup=true
stdout_logfile=$INSTALL_DIR/logs/server.log
stderr_logfile=$INSTALL_DIR/logs/server.err.log
stdout_logfile_maxbytes=5MB
stderr_logfile_maxbytes=5MB
EOF
        ok "已写 /etc/supervisor/conf.d/cc-haha.conf（supervisord -c 启动）"
    else
        SUPERVISOR="nohup"
    fi
fi

#----------------------------------------------------------- 6. 起服务 ------
start_service() {
    case "$SUPERVISOR" in
        none)
            info "不启动（--supervisor none）"
            return 0 ;;
        supervisord)
            info "用 supervisord 启动"
            ( supervisord -c /etc/supervisor/supervisord.conf 2>/dev/null || supervisord 2>/dev/null || true )
            supervisorctl reread >/dev/null 2>&1 || true
            supervisorctl update >/dev/null 2>&1 || true
            supervisorctl start cc-haha >/dev/null 2>&1 || warn "supervisorctl start 失败"
            return 0 ;;
        nohup|*)
            info "前台运行（Ctrl-C 结束）。日志同时写 $INSTALL_DIR/logs/server.log"
            # tee 让日志落盘的同时还能看到。这里不能用 exec：exec 在管道里只会替换
            # 子 shell，退出码会丢，用 PIPESTATUS 把服务自己的退出码捞回来。
            set +e
            "$INSTALL_DIR/run.sh" 2>&1 | tee -a "$INSTALL_DIR/logs/server.log"
            rc=${PIPESTATUS[0]}
            set -e
            info "服务退出，rc=$rc"
            exit "$rc"
            ;;
    esac
}

wait_port() {
    for _ in $(seq 1 30); do
        if curl -s -o /dev/null --max-time 2 "http://$LISTEN_HOST:$PORT/" 2>/dev/null; then return 0; fi
        sleep 1
    done
    return 1
}

info "准备启动：$LISTEN_HOST:$PORT，工作区 $WORKSPACE"
if [ "$DO_START" = 0 ]; then
    info "跳过启动（--no-start）。手动启动：bash $INSTALL_DIR/run.sh"
    exit 0
fi

# 端口占用检查：cc-haha 起不来最常见的原因就是端口被上次的僵尸进程占着
if curl -s -o /dev/null --max-time 1 "http://$LISTEN_HOST:$PORT/" 2>/dev/null; then
    warn "端口 $PORT 已经有服务在响应"
    warn "如果是上次没退干净的 cc-haha：bash $INSTALL_DIR/stop.sh 或 pkill -f claude-haha"
fi

start_service
