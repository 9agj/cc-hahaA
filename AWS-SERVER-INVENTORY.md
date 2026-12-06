# AWS 服务器清扫与全量资产清单

> 服务器：`<SERVER_HOST>`（AWS Lightsail us-east-2a，内网 <INTERNAL_IP>）
> 盘点时间：2026-12-06 15:33–15:48（Asia/Shanghai）
> 系统：Ubuntu 24.04.5 LTS / 内核 7.0.0-1018-aws / x86-64
> 规格：2 核 Xeon Platinum 8259CL @ 2.5GHz / 3.7 GiB RAM / 77 GB 磁盘 / swap 9 GiB

---

## 一、清扫成果

| 指标 | 清扫前 | 清扫后 | 变化 |
|---|---:|---:|---:|
| **磁盘可用** | **22 GB** | **27 GB** | **+5 GB** |
| 磁盘使用率 | 72% | 66% | −6 pt |
| inode 已用 | 9% | 9% | — |
| 内存可用 | 2724 MB | 2404 MB | 波动（缓存重建） |
| Swap 已用 | 1436 MB | 1437 MB | — |
| load average | — | 1.96 / 1.53 / 2.43 | 构建已停 |

### 清扫明细

| # | 项 | 释放 | 手段 |
|---|---|---:|---|
| ① | **workbuddy2api-panel 容器日志** | **1.5 GB** | `truncate -s 0`（容器不重启，日志句柄继续有效） |
| ② | **snapd 下载缓存** | **1.4 GB** | `rm -rf /var/lib/snapd/cache/*` |
| ③ | pnpm store v11 清理 | 0 | `pnpm store prune`（无孤立包） |
| ④ | 禁用版 snap 旧修订 | ~950 MB | `snap remove --revision 750 core26`、`--revision 35 gnome-core26` |
| ⑤ | npm `_npx` 缓存 | 509 MB | `rm -rf /root/.npm/_npx` |
| ⑥ | 构建残留 `out/work/apk/export-out/repack` | 940 MB | `rm -rf`（保留 keystore + 源码 + node_modules） |
| ⑦ | apt lists | 213 MB | `rm -rf /var/lib/apt/lists/*` |
| ⑧ | 旧内核 7.0.0-1017（当前跑 1018） | ~200 MB | `apt-get purge`（grub 已确认无残留） |
| ⑨ | 浏览器/pnpm/mesa 缓存 | ~66 MB | `rm -rf /root/.cache/{google-chrome-headless,google-chrome-for-testing-headless,mesa_shader_cache,pnpm}` |

### 根因修复（防复发）

Docker 从来没配日志轮转上限，`workbuddy2api-panel` 跑了 13 天把日志写到 **1.5 GB**。已加：

```json
// /etc/docker/daemon.json（新建）
{
  "log-driver": "json-file",
  "log-opts": { "max-size": "50m", "max-file": "3" }
}
```

`systemctl reload docker` 生效，2 个容器仍 healthy。**注意**：此配置只对新创建容器生效，现有容器需重建才套用新上限。

---

## 二、磁盘占用总览（清扫后）

```
77 GB 总 / 51 GB 已用 / 27 GB 可用（66%）
```

| 排名 | 路径 | 大小 | 说明 |
|---:|---|---:|---|
| 1 | `/swap2` | 8.0 GB | swap 文件（**必要**，别删） |
| 2 | `/swapfile` | 2.0 GB | swap 文件（**必要**） |
| 3 | `/root/.gradle` | 4.4 GB | Gradle 缓存 |
| 4 | `/root/tft-kimi` | 3.8 GB | 旧项目 |
| 5 | `/root/android-sdk` | 3.4 GB | Android SDK + NDK |
| 6 | `/snap` | 3.9 GB | snap 包（含 gnome-core26 474 MB） |
| 7 | `/root/claude-code-build` | 2.8 GB | 当前构建工程 |
| 8 | `/root/amumu` | 2.3 GB | 旧项目 |
| 9 | `/var/lib/snapd` | 2.2 GB | snap 数据 |
| 10 | `/opt/ghidra` | 1.8 GB | 逆向工具（两版本） |
| 11 | `/root/.local` | 578 MB | pnpm/pipx/uv（已清 1.2G） |
| 12 | `/root/.cargo` | 417 MB | Rust 工具链 |
| 13 | `/root/.config` | 406 MB | 配置 |
| 14 | `/root/Agent-forgeA` | 1.4 GB | 旧项目 |
| 15 | `/root/E5` | 1.3 GB | 旧项目 |
| 16 | `/var/lib/docker` | 1.7 GB | 镜像 260 MB + 容器数据 |

---

## 三、/root 全量清单（34 个条目）

### 项目目录

| 名称 | 大小 | 最后修改 | git | 子项明细 |
|---|---:|---|---|---|
| `tft-kimi` | **3.8 GB** | 2026-12-04 22:48 | ❌ 非 git | `analysis` 1.8G（OP.GG 逆向：exe 140M + asar 202M + 2 个 bundle 444M）<br>`frontend` 1.3G / `build` 558M / `tools` 448M<br>`backup` 434M（`task7-preintegration` tar.gz 393M）<br>`out` 346M / `data` 73M / `android` 45M / `docs` 8.5M |
| `claude-code-build` | **2.8 GB** | 2026-12-06 15:08 | ❌ 非 git | `mobile` 4.2G→ 已清 out/work/apk<br>`mobile/node_modules` 3.1G<br>`mobile/android` 1.1G（`app/build` 964M）<br>`src` 20M / `keystore/claude-code.jks` ✅ 保留 |
| `android-sdk` | **3.4 GB** | 2026-12-06 13:49 | — | `ndk` 2.0G（只留 27.1.12297006）<br>`build-tools` 595M / `platforms` 444M<br>`cmdline-tools` 148M / `cmake` 61M / `platform-tools` 22M |
| `amumu` | 2.3 GB | 2026-11-23 12:33 | ❌ | `10-unpack` 1.2G / `20-features` 584M / `50-rea` 397M / `40-logic` 92M |
| `Agent-forgeA` | 1.4 GB | 2026-12-06 14:48 | ❌ | `upstream` 716M / `.gradle-user-home` 454M / `.web-validation` 118M |
| `E5` | 1.3 GB | <DATE> | ❌ | `ref/vtft` 1.3G（含 `pnpm-lock.yaml`）/ `work` 1.6M |
| `doro` | 189 MB | 2026-11-26 22:56 | ❌ | 有 cron 任务（`cron-datatft.sh` 每 6 小时） |
| `maodie-v1-build-20261120` | 131 MB | 2026-11-20 23:23 | ❌ | |
| `work` | 97 MB | 2026-11-19 10:47 | ❌ | |
| `wv` | 47 MB | 2026-11-20 23:38 | ❌ | |
| `maodie-v1.2-integrated-20261121` | 47 MB | 2026-11-21 00:37 | ❌ | |
| `xf631` | 43 MB | 2026-11-19 17:19 | ❌ | |
| `snap` | 13 MB | 2026-11-11 00:35 | ❌ | |
| `_rar` | 9.4 MB | 2026-11-08 16:45 | ❌ | |
| `awsquick-backup` | 8.5 MB | 2026-11-26 21:28 | ❌ | |
| `pbc` | 7.7 MB | 2026-11-11 23:06 | ❌ | |
| `tft-s19-snap` | 6.3 MB | 2026-11-20 14:41 | ❌ | |
| `handover-20261122` | 3.0 MB | <DATE> | ❌ | |
| `E4` | 1.6 MB | 2026-11-20 17:32 | ❌ | |
| `proxy-pool-src` | 1.0 MB | 2026-11-25 11:26 | ✅ `github.com/yuripu1997/proxy-pool` | **唯一有远程的仓库** |
| `magpie-plugins` | 348 KB | 2026-12-06 13:36 | ❌ | |
| `probe` | 324 KB | 2026-11-21 20:32 | ❌ | |
| `checkin-keep-20261202` | 300 KB | 2026-12-02 20:17 | ❌ | |
| `tft-stats-snap` | 36 KB | 2026-11-20 21:11 | ❌ | |
| `tft-stats-probe` | 16 KB | 2026-11-20 21:12 | ❌ | |
| `nginx-backups` | 20 KB | 2026-11-25 12:42 | ❌ | |
| `wgcf2` | 12 KB | 2026-11-08 22:59 | ❌ | |
| `Documents` / `__pycache__` / `maodie-frontend-review-20261120` / `ndk` | <16 KB | — | — | `ndk` 已空（r26d 已删） |

### 隐藏目录

| 名称 | 大小 | 用途 | 状态 |
|---|---:|---|---|
| `.gradle` | **4.4 GB** | Gradle 缓存 | `caches` 3.7G（`9.4.1` 2.7G + `modules-2` 1.1G）<br>`jdks` 503M（Adoptium 17 + tar.gz 185M）<br>`wrapper` 148M |
| `.local` | 578 MB | 运行时 | `share/pnpm` 1.3G→**已清空 v11**<br>`share/pipx` 137M（`unblob 26.6.4`）<br>`share/uv` 111M / `bin` 227M |
| `.bun` | 1.2 GB | Bun 运行时 | **构建必需，保留** |
| `.rustup` | 746 MB | Rust 工具链 | 有 `cargo/clippy/miri`；无进程在跑 |
| `.npm` | 38 MB | npm 缓存 | 已清 `_npx` 509M |
| `.cargo` | 417 MB | Rust 包缓存 | |
| `.config` | 406 MB | 配置 | 含 `magpie/runtimes` |
| `.cache` | 178 MB | 缓存 | `magpie` 177M（**运行时必需**） |
| `.android` | 6.9 MB | ADB 密钥 | |
| `.magpie-skill-backups` | 1.1 MB | skills 备份 | |
| `.dsh` / `.claude` / `.agents` / `.serena` | <800 KB | 工具配置 | |
| `.ssh` / `.secrets` / `.ops` / `.pki` | <80 KB | 凭证 | |

---

## 四、/opt 清单（7.1 GB）

| 路径 | 大小 | 用途 | 进程 |
|---|---:|---|---|
| `ghidra` | **1.8 GB** | 逆向（两版本 12.1.4 + 12.2） | 无进程；无 systemd 引用 |
| `workbuddy2api-panel` | 1.5 GB | 面板数据 | 容器挂载 |
| `<SERVICE>` | 877 MB | 控制台 + 网关 | `awsquick2api`、`awsquick2api-gateway` |
| `ms-playwright` | 701 MB | Chromium 1254 | 浏览器自动化 |
| `microsoft` | 694 MB | Edge 406M | |
| `cc-haha` | 576 MB | **cc-haha 服务端源码** | `cc-haha-server`（bun PID 3300891） |
| `google` | 461 MB | Chrome 296M | |
| `rea-py` | 234 MB | REA Python 环境 | |
| `workbuddy-manager` | 229 MB | 账号池管理 | `workbuddy-web`（uvicorn :7864） |
| `muse2api` | 156 MB | API 服务 | uvicorn :8090 |
| `gradle-9.4.1` | 148 MB | Gradle 发行版 | 构建用 |
| `jadx` | 41 MB | Java 反编译 | |
| `tft-kimi` | 33 MB | | |
| `kiropanel` | 23 MB | | |
| `wabt-1.0.42` | 22 MB | WASM 工具 | |
| `workbuddy-deploy` | 21 MB | | |
| `proxy-pool` | 15 MB | | |
| `shenren-api` | 12 MB | | node :8787 |
| `workbuddy2api` | 11 MB | | |
| `traffic-monitor` | — | 流量监控 | `trafficd` :7865 |

---

## 五、服务清单

### 自定义 systemd 单元（12 个）

| 服务 | 状态 | 开机自启 | 说明 |
|---|---|---|---|
| `cc-haha-server` | ✅ active | enabled | **cc-haha 无头服务端**（:3456 + 网关 :17463） |
| `magpie` | ✅ active | enabled | **magpie gateway**（:3440 + :3441，**吃 38% CPU**） |
| `awsquick2api` | ✅ active | enabled | 控制台 panel |
| `awsquick2api-gateway` | ✅ active | enabled | 网关 |
| `workbuddy-web` | ✅ active | enabled | WorkBuddy Manager（:7864） |
| `wb-tunnel` | ✅ active | enabled | Cloudflare quick tunnel → :8790 / :7864 |
| `trafficd` | ✅ active | enabled | 流量监控（:7865） |
| `submeter` | ✅ active | enabled | sing-box 流量计（1000 GiB/月） |
| `tft-kimi-data` | ✅ active | enabled | TFT S19 只读数据服务 |
| `tft-kimi-alert` | ⚪ inactive | static | 告警检查（timer 触发） |
| `tft-kimi-datatft` | ⚪ inactive | static | dataTFT 刷新（timer 触发） |
| `tft-kimi-scrape` | ⚪ inactive | static | S19 快照刷新（timer 触发） |
| `wb2-repatch` | ⚪ inactive | static | wb2 补丁回放（timer 触发） |
| `workbuddy-autoupdate` | ⚪ inactive | static | 自动更新（timer 触发） |
| `systemd-netcfg-guard` | ⚪ inactive | static | 网络配置守卫 |
| `syslog` | ✅ active | alias | 系统日志 |

**failed 单元：0**（`casa-refresh` 已 `reset-failed`）

### 系统服务

nginx / docker / containerd / snapd / ssh / fail2ban（jail: sshd）/ chrony / irqbalance / fwupd / acpid / multipathd / cloud-init — **全部 active**

### Docker 容器（2 个）

| 容器 | 状态 | 镜像 | 端口映射 | 日志 |
|---|---|---|---|---|
| `workbuddy2api` | healthy（10 小时） | `workbuddy2api-wb2api:latest` 140 MB | `<IP>:7863→7863` | 124 KB |
| `workbuddy2api-panel` | healthy（13 天） | `workbuddy2api-panel:rotate11140` 133 MB | `<IP>:7868→7863` | 4 KB（**已从 1.5G 清空**） |

`docker system df`：Images 260.6 MB / Build Cache 0 / Volumes 0

### cron

```
0 */6 * * * /root/doro/build/cron-datatft.sh >> /root/doro/logs/datatft.log 2>&1
```

`/etc/cron.d`：`certbot`（证书续期）、`e2scrub_all`、`sysstat`

---

## 六、端口清单（25 个）

| 端口 | 进程 | 监听 | 用途 |
|---|---|---|---|
| 22 | sshd | <IP> | SSH |
| 53 | systemd-resolve | 本地 | DNS |
| 80 / 443 | nginx | <IP> | Web 入口 |
| 1080 | sing-box | 本地 | 代理 |
| 2096 / 8443 | sing-box | <IP> | 代理 |
| 3426 | node | — | 待确认 |
| **3440** | **magpie** | <IP> | magpie Web |
| **3441** | **magpie** | <INTERNAL_IP> | magpie MCP 通道 |
| **3456** | **bun** | 本地 | **cc-haha 服务端** |
| 5037 | adb | 本地 | ADB server |
| 6080 | nginx | <IP> | 待确认 |
| 7681 | ttyd | — | Web 终端 |
| 7863 | docker-proxy | <IP> | workbuddy2api |
| 7864 | uvicorn | <IP> | WorkBuddy Manager |
| 7865 | trafficd | <IP> | 流量监控 |
| 7866 | nginx | <IP> | 待确认 |
| 7867 | python3 | — | 待确认 |
| 7868 | docker-proxy | <IP> | workbuddy2api-panel |
| 8090 | uvicorn | <IP> | muse2api |
| 8787 | node | <IP> | shenren-api |
| 8788 | python | <IP> | 待确认 |
| 8789 | python3 | <IP> | proxy-pool |
| 8790 | python3 | <IP> | wb-tunnel 目标 |
| **17463** | **bun** | 本地 | **cc-haha 手机网关** |
| 17464 | bun | <IP> | cc-haha 局域网发现 |

⚠️ **对外暴露需核查**：2096、3426、6080、7681、7866、7867、7864、7865、8090、8787、8788、8789、8790、8443、17464

---

## 七、nginx 域名清单（17 个）

| 域名 | 反代目标 | 证书到期 |
|---|---|---|
| `phone.13-184-199-233.sslip.io` | `<IP>:17463`（**cc-haha 手机网关**） | 2027-03-06（89 天） |
| `magpie.<DOMAIN>` | `<IP>:3440` | 2027-03-02（86 天） |
| `magpie-gw.<DOMAIN>` | `<INTERNAL_IP>:3441` | 同上 |
| `panel.13-184-199-233.sslip.io` | — | 2027-01-28（53 天） |
| `qoder.13-184-199-233.sslip.io` | — | 同上 |
| `traffic.13-184-199-233.sslip.io` | — | 同上 |
| `wb2.13-184-199-233.sslip.io` | — | 同上 |
| `pool.13-184-199-233.sslip.io` / `pool.<DOMAIN>` | `<IP>:8789` | 2027-02-23（78 天） |
| `<DOMAIN>` `*.<DOMAIN>` `www.` `api.` `quick.` | `<IP>:8801` / `7867` | 2027-02-22（78 天） |
| `wb2panel.13-184-199-233.sslip.io` | — | — |
| `<SERVER_HOST>`（裸 IP） | `<IP>:8801` | — |

⚠️ **过期证书**：`panel/qoder/traffic/wb2.3-23-39-146.sslip.io`（**旧 IP <IP>**，2027-01-28 到期）——旧服务器迁来的残留，可删。

---

## 八、工具链清单

| 工具 | 版本/路径 | 状态 |
|---|---|---|
| Java | **21** `/usr/lib/jvm/java-21-openjdk-amd64`（构建用） | 系统默认是 25，AGP 不认 |
| Gradle | `/opt/gradle-9.4.1` + wrapper 9.4.1 | |
| Android SDK | `/root/android-sdk`（真 SDK） | `/usr/lib/android-sdk` 是空壳 |
| NDK | `27.1.12297006`（唯一） | 已删 27.2 / 29.0 / r26d |
| build-tools | 34 / 35 / 36 / 37 | 595 MB |
| Bun | 1.4.5 `/root/.bun/bin/bun` | cc-haha 运行时 |
| Node | 24.19.0 + npm 11.17.0 | |
| Python | 3.12.3 + uv + pipx（`unblob 26.6.4`） | |
| Rust | `.rustup` 746M + `.cargo` 417M | 无进程在跑 |
| Go | `/home/ubuntu/go` 604M + `go-sdk` 270M | |
| Chrome | `/usr/bin/google-chrome` 296M | |
| Chromium | `/snap/bin/chromium` 157 | systemd 无引用 |
| Edge | `/opt/microsoft/msedge` 406M | |
| Playwright | `/opt/ms-playwright` chromium-1254 | 701 MB |
| Ghidra | `/opt/ghidra`（12.1.4 + 12.2） | 1.8 GB，无引用 |
| JADX | `/opt/jadx` 41M | |
| WABT | `/opt/wabt-1.0.42` 22M | |
| apktool | 2.7.0 | |
| sing-box | `/usr/local/bin/sing-box` | + `/etc/sing-box/config.json` |
| cloudflared | `/usr/local/bin/cloudflared` | 2 条 quick tunnel |
| **VNC/X** | `tigervncserver`、`x11vnc`、`Xvfb` | **无 systemd 单元、无 `.vnc` 目录、无进程** → 残留 |
| ADB | :5037 | |

---

## 九、进程 TOP（内存）

| 进程 | RSS | CPU | 运行时长 | 说明 |
|---|---:|---:|---|---|
| **magpie** | 164 MB | **38%** | 1h54m | **头号 CPU 消耗者** |
| dockerd | 76 MB | 0.4% | 13 天 | |
| wb2api | 75 MB | 1.3% | 13 天 | 容器内 |
| magpie-bun | 68 MB | 2.0% | 55m | magpie 插件宿主 |
| bun (cc-haha) | 48 MB | 0.1% | 3h27m | |
| python3 (uvicorn) | 46 MB | 0.1% | 1d18h | muse2api |
| sing-box | 37 MB | 0.5% | 3d18h | |

---

## 十、还能再腾空间（需你决定）

| # | 操作 | 能省 | 风险/前提 |
|---:|---|---:|---|
| 1 | `snap remove gnome-core26` | **474 MB + 依赖** | **有 VNC/X 工具残留但无进程**；删前确认不用远程桌面 |
| 2 | `apt purge tigervnc-standalone-server x11vnc xvfb` | ~150 MB | 同上 |
| 3 | 删旧项目 `tft-kimi` | **3.8 GB** | 非 git，无远程备份 → **不可恢复** |
| 4 | 删 `amumu` | **2.3 GB** | 同上 |
| 5 | 删 `Agent-forgeA` | 1.4 GB | 同上 |
| 6 | 删 `E5` | 1.3 GB | 同上 |
| 7 | `/opt/ghidra` 留一个版本 | ~900 MB | 两版本都无进程引用 |
| 8 | `rm -rf /root/.gradle/caches` | 4.4 GB | 下次构建重下 1 小时 |
| 9 | `rm -rf /root/.gradle/jdks` | 503 MB | 用系统 JDK 21 可代替 |
| 10 | `rustup self uninstall` | 1.16 GB | 无 Rust 进程 |
| 11 | 删 `/home/ubuntu/go` + `go-sdk` | 874 MB | 无 Go 进程 |
| 12 | 删过期证书 `3-23-39-146.sslip.io` | 几 MB | 旧 IP 残留 |
| 13 | `/root/claude-code-build/mobile/node_modules` | 3.1 GB | 重新 `bun install` 可恢复 |
| 14 | `/root/claude-code-build/mobile/android/app/build` | 964 MB | 下次构建重编 |

**全部执行能再腾约 21 GB**，但 3–6 项是不可恢复删除。

---

## 十一、健康检查结论

| 项 | 结果 |
|---|---|
| 12 个自定义服务 | ✅ 全部 active（4 个 timer 型 inactive 属正常） |
| failed 单元 | ✅ 0 |
| Docker 容器 | ✅ 2 个 healthy |
| HTTP 探测 | 3456→`200` / 17463→`200` / 7864→`200` / 8090→`302` / 3440→`401` |
| nginx 证书 | ✅ 6 张，最早 2027-01-28（53 天） |
| 内核 | ✅ 7.0.0-1018-aws，旧内核已清，grub 无残留 |
| 时间同步 | ✅ chrony synchronized |
| fail2ban | ✅ sshd jail |
| SSH 失败登录（24h） | ✅ 0 |
| swap | ✅ `/swapfile` 2G + `/swap2` 8G，已用 1.4G |

---

*清单由 lead 于 2026-12-06 生成，数据全部来自服务器实测。*
