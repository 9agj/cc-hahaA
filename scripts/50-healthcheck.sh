#!/usr/bin/env bash
#===============================================================================
#  50-healthcheck.sh —— 一键体检
#
#  可以在两个位置运行：
#    · 容器内（推荐）：检查最全，能验证 bun/sharp/进程/端口/API
#    · 容器外（手机宿主）：脚本会自己把路径映射到 rootfs 里再查；
#      端口和进程共享同一个网络/PID 命名空间，所以照样能查通
#
#  查什么（10 项）：
#    1. 容器形态      当前在不在容器里、是 chroot 还是 proot
#    2. rootfs/目录   rootfs 与 /opt/cc-haha 是否就位
#    3. Bun           可执行、版本号、真跑一行 JS
#    4. 运行期工具    node/npm/git/rg/python3（缺了 MCP 会残废，算 WARN）
#    5. cc-haha 代码  目录、package.json、bin/claude-haha
#    6. 依赖          node_modules 存在且非空
#    7. 进程          claude-haha server 是否在跑
#    8. 端口          TCP 能否连上 127.0.0.1:3456
#    9. API           GET /api/status 带 Bearer 令牌的返回码
#   10. 磁盘         剩余空间够不够（<200MB 报 WARN）
#
#  用法：
#    bash 50-healthcheck.sh
#    bash 50-healthcheck.sh --json
#    bash 50-healthcheck.sh --rootfs /data/local/cc-haha/rootfs/ubuntu-24.04-arm64
#===============================================================================
set -Eeuo pipefail

PROG=$(basename "${BASH_SOURCE[0]}")

if [ -t 1 ]; then
    C_RED=$'\033[31m'; C_GRN=$'\033[32m'; C_YEL=$'\033[33m'; C_DIM=$'\033[2m'; C_OFF=$'\033[0m'
else
    C_RED=''; C_GRN=''; C_YEL=''; C_DIM=''; C_OFF=''
fi

usage() {
    cat <<'EOF'
用法: bash 50-healthcheck.sh [选项]

  --rootfs <目录>    在容器外运行时，用它把路径映射进 rootfs
  --repo-dir <目录>  cc-haha 安装目录（容器内默认 /opt/cc-haha）
  --host <地址>      API 地址（默认 127.0.0.1）
  --port <端口>      API 端口（默认 3456，或读 .env）
  --token <令牌>     访问令牌（默认读 <repo-dir>/.env）
  --timeout <秒>     单次探测超时（默认 3）
  --json             输出机器可读的 JSON（给别的脚本/APK 用）
  --quiet            只输出 FAIL 与最后一行总结
  --help, -h         本帮助

退出码:
  0 全部通过（允许有 WARN）
  1 至少一项 FAIL
  2 参数错误

判定符号:
  PASS 正常   FAIL 必须修   WARN 能跑但有隐患   SKIP 不适用
EOF
}

ROOTFS_OPT=''
REPO_DIR=''
API_HOST=127.0.0.1
API_PORT=''
TOKEN=''
TIMEOUT=3
JSON=0
QUIET=0

need_val() { [ "$2" -ge 2 ] && [ -n "${3:-}" ] || { printf '[错误] %s 需要一个参数（见 --help）\n' "$1" >&2; exit 2; }; }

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
    [ "$bestd" -le 2 ] && [ -n "$best" ] && printf '[提示] 你是不是想写 %s ？\n' "$best" >&2
}

KNOWN=(--rootfs --repo-dir --host --port --token --timeout --json --quiet --help -h)
while [ $# -gt 0 ]; do
    case "$1" in
        --rootfs)    need_val "$1" $# "${2:-}"; ROOTFS_OPT=$2; shift 2 ;;
        --rootfs=*)  ROOTFS_OPT=${1#*=}; shift ;;
        --repo-dir)  need_val "$1" $# "${2:-}"; REPO_DIR=$2; shift 2 ;;
        --repo-dir=*) REPO_DIR=${1#*=}; shift ;;
        --host)      need_val "$1" $# "${2:-}"; API_HOST=$2; shift 2 ;;
        --host=*)    API_HOST=${1#*=}; shift ;;
        --port)      need_val "$1" $# "${2:-}"; API_PORT=$2; shift 2 ;;
        --port=*)    API_PORT=${1#*=}; shift ;;
        --token)     need_val "$1" $# "${2:-}"; TOKEN=$2; shift 2 ;;
        --token=*)   TOKEN=${1#*=}; shift ;;
        --timeout)   need_val "$1" $# "${2:-}"; TIMEOUT=$2; shift 2 ;;
        --timeout=*) TIMEOUT=${1#*=}; shift ;;
        --json)      JSON=1; shift ;;
        --quiet|-q)  QUIET=1; shift ;;
        --help|-h)   usage; exit 0 ;;
        -*)          suggest "$1" "${KNOWN[@]}"; printf '[错误] 未知选项: %s（见 --help）\n' "$1" >&2; exit 2 ;;
        *)           printf '[错误] 多余参数: %s（见 --help）\n' "$1" >&2; exit 2 ;;
    esac
done

#----------------------------------------------------------- 环境与路径 ------
IN_CONTAINER=0
if [ -n "${CC_HAHA_CONTAINER:-}" ] || [ -f /etc/cc-haha/bun.env ]; then IN_CONTAINER=1; fi
CONTAINER_KIND=${CC_HAHA_CONTAINER:-unknown}

# 容器外运行时，所有"容器内路径"都要拼上 rootfs 前缀
PREFIX=''
REPO_IN_CONTAINER=${REPO_DIR:-/opt/cc-haha}
if [ "$IN_CONTAINER" = 0 ]; then
    if [ -n "$ROOTFS_OPT" ]; then
        [ -d "$ROOTFS_OPT" ] || { printf '[错误] rootfs 不存在: %s\n' "$ROOTFS_OPT" >&2; exit 2; }
        PREFIX=$(cd "$ROOTFS_OPT" && pwd)
    elif [ -d /data/local/cc-haha/rootfs ]; then
        # 常见默认位置，挑第一个带 /bin/bash 的
        for d in /data/local/cc-haha/rootfs/*/; do
            [ -x "${d}bin/bash" ] && { PREFIX=${d%/}; break; }
        done
    fi
fi
REPO_PATH="$PREFIX$REPO_IN_CONTAINER"

# 读 .env（容器外就是 rootfs 里的那份）
ENV_FILE="$REPO_PATH/.env"
if [ -f "$ENV_FILE" ]; then
    # 只取需要的键，绝不 `source`：.env 里的变量可能有空格/特殊字符
    [ -n "$API_PORT" ] || API_PORT=$(sed -n 's/^CC_HAHA_PORT=//p' "$ENV_FILE" | head -1 | tr -d '"'"'"'')
    [ -n "$API_HOST" ] && [ "$API_HOST" != 127.0.0.1 ] || API_HOST=$(sed -n 's/^CC_HAHA_HOST=//p' "$ENV_FILE" | head -1 | tr -d '"'"'"'')
    [ -n "$TOKEN" ] || TOKEN=$(sed -n 's/^CC_HAHA_LOCAL_ACCESS_TOKEN=//p' "$ENV_FILE" | head -1 | tr -d '"'"'"'')
fi
API_PORT=${API_PORT:-3456}
API_HOST=${API_HOST:-127.0.0.1}
API_HOST=${API_HOST:-127.0.0.1}

have() { command -v "$1" >/dev/null 2>&1; }

#----------------------------------------------------------- 结果收集 --------
R_NAME=(); R_STAT=(); R_DETAIL=()
add() { R_NAME+=("$1"); R_STAT+=("$2"); R_DETAIL+=("${3:-}"); }

say() {
    # --json 时只输出最后那一行 JSON，人看的行全部静音
    [ "$JSON" = 1 ] && return 0
    [ "$QUIET" = 1 ] && [ "$1" != FAIL ] && return 0
    local color=$C_OFF
    case "$1" in
        PASS) color=$C_GRN ;; FAIL) color=$C_RED ;; WARN) color=$C_YEL ;; SKIP) color=$C_DIM ;;
    esac
    printf '%s%-4s%s %-14s %s\n' "$color" "$1" "$C_OFF" "$2" "${3:-}"
}

report() { add "$2" "$1" "${3:-}"; say "$1" "$2" "${3:-}"; }

#------------------------------------------------------------ 1. 容器 --------
if [ "$IN_CONTAINER" = 1 ]; then
    report PASS "容器形态" "$CONTAINER_KIND"
else
    if [ -n "$PREFIX" ]; then
        report WARN "容器形态" "在宿主上运行，已映射 rootfs=$PREFIX（建议进容器再跑一次）"
    else
        report FAIL "容器形态" "既不在容器里，也没找到 rootfs（用 --rootfs 指定）"
    fi
fi

#------------------------------------------------------- 2. rootfs/目录 ------
if [ -n "$PREFIX" ] || [ "$IN_CONTAINER" = 1 ]; then
    # 容器内 PREFIX 为空，直接看 /
    if [ -x "${PREFIX}/bin/bash" ] || [ -x "${PREFIX}/bin/sh" ]; then
        report PASS "rootfs" "${PREFIX:-/}（有 /bin/bash）"
    else
        report FAIL "rootfs" "${PREFIX:-/} 里没有 /bin/bash"
    fi
else
    report SKIP "rootfs" "未指定 --rootfs"
fi

if [ -f "$REPO_PATH/package.json" ]; then
    report PASS "cc-haha 目录" "$REPO_PATH"
else
    report FAIL "cc-haha 目录" "$REPO_PATH 不存在或缺 package.json（跑 40-install-cchaha.sh）"
fi

#------------------------------------------------------------ 3. Bun --------
BUN=''
for c in "${PREFIX}/root/.bun/bin/bun" "${PREFIX}/usr/local/bin/bun" \
         "$(command -v bun 2>/dev/null || true)" "$HOME/.bun/bin/bun"; do
    [ -n "$c" ] && [ -x "$c" ] && { BUN=$c; break; }
done
if [ -n "$BUN" ]; then
    BV=$("$BUN" --version 2>/dev/null || echo '?')
    SUM=$("$BUN" -e 'console.log(1+1)' 2>/dev/null || echo FAIL)
    if [ "$SUM" = "2" ]; then
        report PASS "Bun" "v$BV（$BUN），JS 引擎可执行"
    else
        report FAIL "Bun" "v$BV 但 bun -e 执行失败（$BUN）"
    fi
else
    report FAIL "Bun" "找不到 bun 可执行文件（跑 30-install-bun.sh）"
fi

#-------------------------------------------------- 4. 运行期工具 ------------
# 在容器外检查时，用 rootfs 里的路径；容器内直接用 PATH
check_tool() {
    local t=$1 path=''
    if [ "$IN_CONTAINER" = 1 ]; then
        path=$(command -v "$t" 2>/dev/null || true)
    else
        local cand
        for cand in "${PREFIX}/usr/bin/$t" "${PREFIX}/usr/local/bin/$t" "${PREFIX}/bin/$t"; do
            [ -x "$cand" ] && { path=$cand; break; }
        done
    fi
    [ -n "$path" ]
}
MISSING=()
for t in node npm git rg python3 curl; do
    check_tool "$t" || MISSING+=("$t")
done
WHERE=$([ "$IN_CONTAINER" = 1 ] && echo "" || echo "rootfs 内")
if [ ${#MISSING[@]} -eq 0 ]; then
    report PASS "运行期工具" "${WHERE:-容器内} node/npm/git/rg/python3/curl 齐"
else
    report WARN "运行期工具" "${WHERE}缺: ${MISSING[*]}（部分 MCP 服务会不可用）"
fi

#----------------------------------------------------- 5. CLI 入口 -----------
if [ -f "$REPO_PATH/bin/claude-haha" ]; then
    report PASS "cc-haha CLI" "bin/claude-haha 存在"
else
    report FAIL "cc-haha CLI" "$REPO_PATH/bin/claude-haha 缺失"
fi

#------------------------------------------------------ 6. node_modules ------
NM="$REPO_PATH/node_modules"
if [ -d "$NM" ] && [ -n "$(ls -A "$NM" 2>/dev/null | head -1)" ]; then
    report PASS "依赖" "node_modules $(du -sh "$NM" 2>/dev/null | awk '{print $1}')"
else
    report FAIL "依赖" "node_modules 缺失或为空（bun install）"
fi

#----------------------------------------------------------- 7. 进程 --------
# 进程名/命令行都试；from 宿主也能看到容器的进程（chroot 不隔离 PID）
PROC_LINE=$(pgrep -af 'claude-haha.*server start' 2>/dev/null | grep -v "$PROG" | head -1 || true)
if [ -n "$PROC_LINE" ]; then
    pid=$(printf '%s' "$PROC_LINE" | awk '{print $1}')
    report PASS "进程" "pid=$pid"
elif [ -f "$REPO_PATH/logs/server.pid" ] && kill -0 "$(cat "$REPO_PATH/logs/server.pid" 2>/dev/null)" 2>/dev/null; then
    report PASS "进程" "pid=$(cat "$REPO_PATH/logs/server.pid")（来自 pid 文件）"
else
    report FAIL "进程" "没有 claude-haha server 在跑"
fi

#------------------------------------------------------------ 8. 端口 -------
# 用 bash 自带的 /dev/tcp 探测，不依赖 nc；容器内外都可用
port_open() {
    if have timeout; then
        timeout "$TIMEOUT" bash -c "exec 3<>/dev/tcp/$API_HOST/$API_PORT" 2>/dev/null
    else
        bash -c "exec 3<>/dev/tcp/$API_HOST/$API_PORT" 2>/dev/null
    fi
}
if port_open; then
    report PASS "端口" "$API_HOST:$API_PORT 可连"
else
    report FAIL "端口" "$API_HOST:$API_PORT 连不上"
fi

#------------------------------------------------------------- 9. API -------
if ! have curl; then
    report SKIP "API" "没有 curl"
elif [ -z "$TOKEN" ]; then
    report WARN "API" "没有令牌（读不到 .env，用 --token 指定）"
else
    # 注意：连不上时 curl 自己也会打印 000 再返回非 0，所以不能再 `|| echo 000`，
    # 否则会拼成 "000000"（这个坑真踩过）
    CODE=$(curl -s -o /tmp/hc.$$ -w '%{http_code}' --max-time "$TIMEOUT" \
              -H "Authorization: Bearer $TOKEN" \
              "http://$API_HOST:$API_PORT/api/status" 2>/dev/null || true)
    [ -n "$CODE" ] || CODE=000
    BODY=$(head -c 200 /tmp/hc.$$ 2>/dev/null || true); rm -f /tmp/hc.$$
    case "$CODE" in
        200) report PASS "API" "HTTP 200 ${BODY:0:80}" ;;
        401|403) report FAIL "API" "HTTP $CODE 令牌不匹配（.env 里的 TOKEN 与手机端不一致）" ;;
        000|000*) report FAIL "API" "连不上（服务没起？）" ;;
        404) report WARN "API" "HTTP 404，端点 /api/status 可能改名了（看看 curl -s .../api/）" ;;
        *)   report FAIL "API" "HTTP $CODE ${BODY:0:80}" ;;
    esac
fi

#----------------------------------------------------------- 10. 磁盘 -------
if [ "$IN_CONTAINER" = 1 ] || [ -n "$PREFIX" ]; then
    target=${PREFIX:-/}
    avail_kb=$(df -Pk "$target" 2>/dev/null | awk 'NR==2{print $4}')
    if [ -n "${avail_kb:-}" ]; then
        avail_mb=$((avail_kb/1024))
        if [ "$avail_mb" -lt 200 ]; then
            report WARN "磁盘" "只剩 ${avail_mb}MB"
        else
            report PASS "磁盘" "剩 ${avail_mb}MB"
        fi
    else
        report SKIP "磁盘" "df 读不到"
    fi
else
    report SKIP "磁盘" "无目标"
fi

#------------------------------------------------------------ 总结 ----------
PASS_N=0; FAIL_N=0; WARN_N=0; SKIP_N=0
for s in "${R_STAT[@]}"; do
    case "$s" in PASS) PASS_N=$((PASS_N+1));; FAIL) FAIL_N=$((FAIL_N+1));;
                 WARN) WARN_N=$((WARN_N+1));; SKIP) SKIP_N=$((SKIP_N+1));; esac
done
TOTAL=${#R_STAT[@]}

if [ "$JSON" = 1 ]; then
    printf '{'
    printf '"container":"%s","rootfs":"%s","pass":%d,"fail":%d,"warn":%d,"skip":%d,"items":[' \
        "$CONTAINER_KIND" "$PREFIX" "$PASS_N" "$FAIL_N" "$WARN_N" "$SKIP_N"
    first=1
    for i in "${!R_NAME[@]}"; do
        [ "$first" = 1 ] || printf ','
        first=0
        name=${R_NAME[$i]//\"/}; det=${R_DETAIL[$i]//\"/}
        printf '{"item":"%s","status":"%s","detail":"%s"}' "$name" "${R_STAT[$i]}" "$det"
    done
    # 末尾补 total/summary/ok 三个字段：调用方（比如手机端 UI）只看这几个就够了
    printf '],"total":%d,"summary":"%d/%d 通过","ok":%s}\n' \
        "$TOTAL" "$PASS_N" "$TOTAL" "$([ "$FAIL_N" -eq 0 ] && echo true || echo false)"
fi

# --json 模式到这里就结束：后面的人类可读总结会把 JSON 弄脏
if [ "$JSON" = 1 ]; then
    [ "$FAIL_N" -eq 0 ] && exit 0 || exit 1
fi

if [ "$FAIL_N" -eq 0 ]; then
    printf '\n%s总结: %d/%d 通过，无失败%s' "$C_GRN" "$PASS_N" "$TOTAL" "$C_OFF"
    [ "$WARN_N" -gt 0 ] && printf '，%d 项警告' "$WARN_N"
    printf '\n'
    exit 0
else
    printf '\n%s总结: %d/%d 通过，%d 项失败%s' "$C_RED" "$PASS_N" "$TOTAL" "$FAIL_N" "$C_OFF"
    [ "$WARN_N" -gt 0 ] && printf '，%d 项警告' "$WARN_N"
    printf '\n'
    exit 1
fi
