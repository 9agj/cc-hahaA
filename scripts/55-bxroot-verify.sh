#!/bin/bash
# =============================================================================
#  55-bxroot-verify.sh —— bxroot 运行时 22 项实测（可复跑，产证据表）
#
#  对应 docs/00-总交接文档.md 第 7.4 节那张表。每项真跑，不猜。
#
#  用法：
#    sh 55-bxroot-verify.sh            # 跑全部
#    sh 55-bxroot-verify.sh --quick    # 只跑 1-8（不联网、不写盘）
#    sh 55-bxroot-verify.sh --json     # 末尾输出机器可读汇总
#
#  退出码：0 全通过 / 1 有失败 / 2 有跳过
# =============================================================================
set -Eeuo pipefail

RT="${BXROOT_RT:-/data/local/cc-haha/bxroot/rt}"
RF="${BXROOT_ROOTFS:-/data/local/cc-haha/rootfs/u24-test}"
L="$RT/libbxroot.so"
QUICK=0; JSON=0
for a in "$@"; do
  case "$a" in --quick) QUICK=1 ;; --json) JSON=1 ;; esac
done

PASS=0; FAIL=0; SKIP=0
R_IDS=""
say() { printf '\033[36m▸ %s\033[0m\n' "$*"; }
rec() { # id 名称 结果 证据
  case "$3" in
    PASS) PASS=$((PASS+1)); printf '\033[32m  ✓ %-2s %-34s %s\033[0m\n' "$1" "$2" "$4" ;;
    FAIL) FAIL=$((FAIL+1)); printf '\033[31m  ✗ %-2s %-34s %s\033[0m\n' "$1" "$2" "$4" ;;
    SKIP) SKIP=$((SKIP+1)); printf '\033[33m  – %-2s %-34s %s\033[0m\n' "$1" "$2" "$4" ;;
  esac
  R_IDS="$R_IDS
{\"id\":$1,\"name\":\"$2\",\"result\":\"$3\",\"evidence\":\"$4\"}"
}
# 统一执行环境：清掉宿主 CA 变量（不清会让容器内 curl/apt 全挂）
X() { env -u CURL_CA_BUNDLE -u SSL_CERT_FILE -u REQUESTS_CA_BUNDLE -u NODE_EXTRA_CA_CERTS "$@"; }

say "运行时 $RT"
say "rootfs   $RF"

# ── 1-3 launcher ────────────────────────────────────────────────────
v="$(X "$L" --version 2>&1 | head -1)" || true
case "$v" in *"bxroot 0.2."*) rec 1 "launcher --version" PASS "$v" ;;
               *)            rec 1 "launcher --version" FAIL "输出: ${v:-空}" ;; esac

h="$(X "$L" --help 2>&1 | head -3 | tr '\n' ' ')" || true
case "$h" in *"用法"*|*"rootfs"*) rec 2 "--help 完整" PASS "$(echo "$h" | cut -c1-48)" ;;
             *)                   rec 2 "--help 完整" FAIL "输出: ${h:-空}" ;; esac

# 产物齐全（8 件）
n=0; for f in libbxroot.so libbxroot-runtime.so libbxroot-linker.so libbxroot-bridge.so \
              libbxroot-stub-loader.so libbxroot-enter.so libbxroot-ulx.so bx-host; do
  [ -f "$RT/$f" ] && n=$((n+1)); done
[ "$n" -eq 8 ] && rec 3 "8 个产物齐全" PASS "$n/8" || rec 3 "8 个产物齐全" FAIL "$n/8"

# ── 4-8 进容器 ──────────────────────────────────────────────────────
o="$(X "$L" -r "$RF" -0 -l -w /root /bin/echo BXROOT_OK 2>&1 | tail -1)" || true
[ "$o" = "BXROOT_OK" ] && rec 4 "进 rootfs 跑二进制" PASS "BXROOT_OK" || rec 4 "进 rootfs 跑二进制" FAIL "$o"

o="$(X "$L" -r "$RF" -0 -l -w /root /bin/sh -c 'id -u' 2>&1 | tail -1)" || true
[ "$o" = "0" ] && rec 5 "fakeroot → uid=0" PASS "uid=$o" || rec 5 "fakeroot → uid=0" FAIL "uid=$o"

o="$(X "$L" -r "$RF" -0 -l -w /root /bin/sh -c 'pwd' 2>&1 | tail -1)" || true
[ "$o" = "/root" ] && rec 6 "工作目录映射" PASS "pwd=$o" || rec 6 "工作目录映射" FAIL "pwd=$o"

o="$(X "$L" -r "$RF" -0 -l -w / /bin/sh -c 'uname -m' 2>&1 | tail -1)" || true
[ "$o" = "aarch64" ] && rec 7 "内核架构透传" PASS "$o" || rec 7 "内核架构透传" FAIL "$o"

o="$(X "$L" -r "$RF" -0 -l -w / /bin/sh -c '. /etc/os-release; echo "$PRETTY_NAME"' 2>&1 | tail -1)" || true
case "$o" in *Ubuntu*) rec 8 "发行版正确" PASS "$o" ;; *) rec 8 "发行版正确" FAIL "$o" ;; esac

if [ "$QUICK" = "1" ]; then
  say "--quick：跳过 9-22"
  for i in 9 10 11 12 13 14 15 16 17 18 19 20 21 22; do rec "$i" "(quick 跳过)" SKIP "—"; done
else
  # ── 9-13 包管理 ───────────────────────────────────────────────────
  o="$(X "$L" -r "$RF" -0 -l -w / /usr/bin/dpkg --version 2>&1 | grep -o 'version [0-9.]*' | head -1)" || true
  case "$o" in "version"*) rec 9 "dpkg 可用" PASS "$o" ;; *) rec 9 "dpkg 可用" FAIL "${o:-无输出}" ;; esac

  o="$(X "$L" -r "$RF" -0 -l -w / /usr/bin/apt-get --version 2>&1 | head -1)" || true
  case "$o" in apt*) rec 10 "apt 可用" PASS "$(echo "$o" | cut -c1-32)" ;; *) rec 10 "apt 可用" FAIL "${o:-无输出}" ;; esac

  say "11-13 需要联网与写入，耗时约 1 分钟"
  if X "$L" -r "$RF" -0 -l -w / -b /dev:/dev -b /proc:/proc \
       /usr/bin/apt-get update >/tmp/bxv-apt.log 2>&1; then
    rec 11 "apt update 通" PASS "$(grep -o 'Fetched [0-9.]* MB' /tmp/bxv-apt.log | head -1)"
  else
    rec 11 "apt update 通" FAIL "$(tail -1 /tmp/bxv-apt.log)"
  fi

  if X "$L" -r "$RF" -0 -l -w / -b /dev:/dev -b /proc:/proc \
       /usr/bin/dpkg -s ca-certificates >/dev/null 2>&1; then
    rec 12 "ca-certificates 已装" PASS "dpkg -s 命中"
  else
    rec 12 "ca-certificates 已装" FAIL "未安装 → apt install ca-certificates"
  fi

  if X "$L" -r "$RF" -0 -l -w / -b /dev:/dev -b /proc:/proc /usr/bin/apt-get update >/tmp/bxv-apt2.log 2>&1 \
     && ! grep -qi "certificate" /tmp/bxv-apt2.log; then
    rec 13 "证书链自洽（零 warning）" PASS "无证书告警"
  else
    rec 13 "证书链自洽（零 warning）" FAIL "$(grep -i certificate /tmp/bxv-apt2.log | head -1)"
  fi

  # ── 14-15 HTTPS 出网 ──────────────────────────────────────────────
  if command -v curl >/dev/null 2>&1; then
    o="$(X "$L" -r "$RF" -0 -l -w / -b /dev:/dev -b /proc:/proc \
         /usr/bin/curl -sS -o /dev/null -w '%{http_code}' https://mirrors.tuna.tsinghua.edu.cn/ 2>&1 | tail -1)" || true
    [ "$o" = "200" ] && rec 14 "容器内 HTTPS（TUNA）" PASS "HTTP 200" || rec 14 "容器内 HTTPS（TUNA）" FAIL "HTTP ${o:-000}"
    o="$(X "$L" -r "$RF" -0 -l -w / -b /dev:/dev -b /proc:/proc \
         /usr/bin/curl -sSIL -o /dev/null -w '%{http_code}' https://github.com 2>&1 | tail -1)" || true
    [ "$o" = "200" ] && rec 15 "容器内 HTTPS（GitHub）" PASS "HTTP 200" || rec 15 "容器内 HTTPS（GitHub）" FAIL "HTTP ${o:-000}"
  else
    rec 14 "容器内 HTTPS（TUNA）" SKIP "宿主无 curl"
    rec 15 "容器内 HTTPS（GitHub）" SKIP "宿主无 curl"
  fi

  # ── 16-19 bun ─────────────────────────────────────────────────────
  BUN=/root/.bun/bin/bun
  if X "$L" -r "$RF" -0 -l -w /root "$BUN" --version >/dev/null 2>&1; then
    o="$(X "$L" -r "$RF" -0 -l -w /root "$BUN" --version 2>&1 | tail -1)" || true
    rec 16 "bun 可跑" PASS "v$o"

    o="$(X "$L" -r "$RF" -0 -l -w /root "$BUN" -e \
         'console.log(process.platform, process.arch, process.version)' 2>&1 | tail -1)" || true
    case "$o" in linux\ arm64*) rec 17 "process.platform = linux" PASS "$o" ;;
                 *)             rec 17 "process.platform = linux" FAIL "$o" ;; esac

    o="$(X "$L" -r "$RF" -0 -l -w /root "$BUN" -e '
const { Worker } = require("worker_threads");
let d=0,N=4; for(let i=0;i<N;i++){const w=new Worker(`const {parentPort}=require("worker_threads");let s=0;for(let i=0;i<1e6;i++)s+=i;parentPort.postMessage(s);`,{eval:true});w.on("message",m=>{d++;if(d===N)console.log("WORKERS_OK",N)});w.on("error",e=>console.log("ERR",e.message));}' \
         2>&1 | tail -1)" || true
    [ "$o" = "WORKERS_OK 4" ] && rec 18 "多线程 worker ×4" PASS "$o" || rec 18 "多线程 worker ×4" FAIL "$o"

    o="$(X "$L" -r "$RF" -0 -l -w /root "$BUN" -e '
const s=Bun.serve({port:18099,fetch:()=>new Response("BXROOT_HTTP_OK")});
const r=await fetch("http://127.0.0.1:18099/");console.log(r.status,await r.text());s.stop();' \
         2>&1 | tail -1)" || true
    [ "$o" = "200 BXROOT_HTTP_OK" ] && rec 19 "Bun.serve + 自请求" PASS "$o" || rec 19 "Bun.serve + 自请求" FAIL "$o"
  else
    for i in 16 17 18 19; do rec "$i" "(bun 相关)" SKIP "容器内无 $BUN"; done
  fi

  # ── 20-21 bind 读写 ───────────────────────────────────────────────
  TB="$(mktemp -d 2>/dev/null || echo /tmp)"
  o="$(X "$L" -r "$RF" -0 -l -w / -b "$TB:/mnt/t" \
       /bin/sh -c 'echo BIND_WRITE_OK > /mnt/t/probe && cat /mnt/t/probe' 2>&1 | tail -1)" || true
  if [ "$o" = "BIND_WRITE_OK" ] && [ -f "$TB/probe" ]; then
    rec 20 "bind 写穿到宿主" PASS "宿主可见 $TB/probe"
    rec 21 "bind 读回" PASS "BIND_WRITE_OK"
  else
    rec 20 "bind 写穿到宿主" FAIL "$o"
    rec 21 "bind 读回" FAIL "$o"
  fi
  rm -rf "$TB" 2>/dev/null || true

  # ── 22 错误提示 ───────────────────────────────────────────────────
  o="$(X "$L" -r "$RF" -0 -l -w / /bin/definitely-not-exist 2>&1 | tail -1)" || true
  case "$o" in *找不到*|*No\ such*) rec 22 "错误提示友好" PASS "$(echo "$o" | cut -c1-46)" ;;
               *)                   rec 22 "错误提示友好" FAIL "${o:-无输出}" ;; esac
fi

# ── 汇总 ────────────────────────────────────────────────────────────
echo
printf '\033[1m════ 汇总：PASS %s   FAIL %s   SKIP %s ════\033[0m\n' "$PASS" "$FAIL" "$SKIP"
[ "$JSON" = "1" ] && printf '{"pass":%s,"fail":%s,"skip":%s,"items":[%s]}\n' \
  "$PASS" "$FAIL" "$SKIP" "$(echo "$R_IDS" | sed '/^$/d' | paste -sd, -)"

[ "$FAIL" -gt 0 ] && exit 1
[ "$SKIP" -gt 0 ] && exit 2
exit 0
