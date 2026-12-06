# AWS 服务器体检与清理报告

> 执行时间：2026-12-06 15:00–15:15（Asia/Shanghai）
> 主机：`<SERVER_IP>`（内网 `<INTERNAL_IP>`，AWS Lightsail us-east-2a）
> 执行人：lead

---

## 一、清理成果

| 指标 | 清理前 | 清理后 | 释放 |
|---|---:|---:|---:|
| 磁盘可用 | **9.4 GB** | **23 GB** | **+13.6 GB** |
| 磁盘使用率 | 88% | 71% | −17 pt |
| 内存可用 | 188 MB | 2398 MB | +2.2 GB |
| Swap 已用 | 5.0 GB | 1.4 GB | −3.6 GB |

### 清理明细

| 项 | 大小 | 说明 |
|---|---:|---|
| Docker build cache | **6.80 GB** | `docker builder prune -af`，118 个构建缓存层 |
| 未使用 Docker 镜像 | 476 MB | `docker image prune -a`，保留 2 个运行中的容器 |
| 多余 NDK `r26d` | **2.1 GB** | `/root/ndk/android-ndk-r26d`，工程实际用 `android-sdk/ndk/27.1.12297006` |
| Playwright 用户缓存 | **1.4 GB** | `/root/.cache/ms-playwright`（系统级 `/opt/ms-playwright` 保留） |
| uv Python 缓存 | 781 MB | `/root/.cache/uv` |
| 系统日志瘦身 | 75 MB | `journalctl --vacuum-size=50M` |
| apt 缓存 | 116 MB | `apt-get clean` |
| pip 缓存 | 59 MB | `/root/.cache/pip` |
| /tmp 旧文件 | ~40 MB | 7 天前 |

### 之前已清理（构建期间）

| 项 | 大小 |
|---|---:|
| NDK `27.2.12479018` | 2.0 GB |
| NDK `29.0.14206865` | 2.4 GB |
| `cmdline.zip` | 147 MB |

**累计释放约 18.2 GB。**

### 保留未动（重要）

| 项 | 大小 | 原因 |
|---|---:|---|
| `/root/.gradle/caches` | 4.4 GB | 构建缓存，删了下次要重下 1 小时 |
| `/root/android-sdk` | 3.4 GB | SDK + build-tools + NDK 27.1 |
| `/root/claude-code-build` | 3.5 GB | 当前构建工程（源码 + node_modules） |
| Docker 2 个运行容器 | — | `workbuddy2api`、`workbuddy2api-panel`，均 healthy |
| snap 全套 | 5.2 GB | 含 `gnome-core26` 2.4 GB，疑似桌面环境，**未确认是否在用前不动** |
| 旧项目 `tft-kimi`/`amumu`/`Agent-forgeA`/`E5` | 8.8 GB | 用户历史项目，**只报告不删** |

---

## 二、系统基线

| 项 | 值 |
|---|---|
| 操作系统 | Ubuntu 24.04.5 LTS |
| 内核 | Linux 7.0.0-1018-aws |
| 架构 | x86-64 |
| CPU | 2 核 Intel Xeon Platinum 8259CL @ 2.5 GHz |
| 内存 | 3.7 GiB |
| Swap | 9 GiB（`/swapfile` 2G + `/swap2` 8G） |
| 磁盘 | 77 GB，可用 23 GB（71%） |
| inode | 9% 已用 |
| 运行时长 | 13 天 21 小时 |
| 时区 | Asia/Shanghai (CST, +0800) |
| 时间同步 | ✅ synchronized（chrony） |

---

## 三、服务健康

### 系统服务

| 服务 | 状态 |
|---|---|
| nginx | active |
| docker | active |
| snapd | active |
| ssh | active |
| fail2ban | active（jail: sshd） |
| chrony | active |
| irqbalance / fwupd / acpid | active |

### 业务服务

| 服务 | 状态 | 端口 | 探测结果 |
|---|---|---|---|
| `cc-haha-server` | active | 3456 | `200` |
| — 手机网关 | active | 17463 | `200` |
| `awsquick2api` | active | 3440 | `401`（需鉴权，正常） |
| `awsquick2api-gateway` | active | — | — |
| nginx | active | 80 / 443 | `200` |
| docker: `workbuddy2api` | healthy | — | — |
| docker: `workbuddy2api-panel` | healthy | — | — |

### 已修复

| 问题 | 处理 |
|---|---|
| `casa-refresh.service` 处于 failed 状态（服务文件已删的孤儿单元） | `systemctl reset-failed`，已清 |

---

## 四、端口清单

| 端口 | 监听 | 用途 |
|---|---|---|
| 22 | 0.0.0.0 | SSH |
| 80 / 443 | 0.0.0.0 | nginx（cc-haha 手机网关 + 其他 vhost） |
| 2096 | * | 待确认 |
| 3440 | * | awsquick2api |
| 3456 | 127.0.0.1 | cc-haha 服务端（仅本地） |
| 17463 | 127.0.0.1 | cc-haha 手机网关（仅本地，经 nginx 暴露） |
| 17464 | 0.0.0.0 | cc-haha 局域网发现 |
| 7864–7866 | 0.0.0.0 | 待确认 |
| 8090 | 0.0.0.0 | 待确认 |
| 8443 | * | 待确认 |
| 8789 | 0.0.0.0 | 待确认 |
| 3441 | <INTERNAL_IP> | magpie（MCP 服务） |
| 1080 | 127.0.0.1 | sing-box（代理） |

⚠️ **建议核查**：`2096`、`8443`、`8090`、`8789`、`7864-7866` 对外监听，确认是否都需要公网可达。

---

## 五、安全状况

| 项 | 结果 |
|---|---|
| fail2ban | ✅ 运行中，sshd jail 已启用 |
| SSH 失败登录（24h） | **0 次** |
| 严重系统错误（24h） | 无（只有 veth 接口噪音和 SSH 探测记录） |
| 可用安全更新 | 4 个 |

**日志里的正常噪音**（不必处理）：
- `networkctl: Interface "veth*" not found` —— Docker 网络创建/销毁的正常记录
- `sshd: kex_exchange_identification: read: Connection reset by peer` —— 公网扫描器探测
- `sshd: fatal: userauth_pubkey: parse publickey packet: incomplete message` —— 同上

---

## 六、性能观察

### 负载

```
load average: 1.77, 3.76, 5.01   （2 核）
```

**15 分钟负载 5.01 = 2.5 倍超载**，但那是构建期间的数据。清理后空闲。

### CPU TOP

| 进程 | CPU | 内存 | 说明 |
|---|---:|---:|---|
| `magpie` | 37.4% | 213 MB | **主要 CPU 消耗者** |
| `magpie-bun` | 2.2% | 113 MB | |
| `python` (2375884) | 1.6% | 82 MB | 已运行 2 天 8 小时 |
| `wb2api` | 1.3% | 81 MB | Docker 容器 |

**结论**：`magpie` 单进程吃 37% CPU，是 load 高的主因。如果不是必须常驻，可以考虑降到按需启动。

### 内存

| 进程 | 内存 |
|---|---:|
| magpie | 213 MB |
| magpie-bun | 113 MB |
| python | 82 MB |
| wb2api | 81 MB |
| dockerd | 78 MB |
| containerd | 40 MB |

**结论**：内存占用健康，最大的 magpie 也只占 5.4%。

---

## 七、遗留资产清单（未动，供决策）

| 路径 | 大小 | 建议 |
|---|---:|---|
| `/snap/gnome-core26` | 2.4 GB | **服务器无头的话可 `snap remove gnome-core26` 省 2.4 GB**，先确认没人用远程桌面 |
| `/root/tft-kimi` | 3.8 GB | 旧项目，用户决定 |
| `/root/amumu` | 2.3 GB | 旧项目，用户决定 |
| `/root/Agent-forgeA` | 1.4 GB | 旧项目，用户决定 |
| `/root/E5` | 1.3 GB | 旧项目，用户决定 |
| `/root/.npm` | 1.2 GB | npm 全局缓存，可 `npm cache clean --force` |
| `/root/.bun` | 1.2 GB | bun 运行时 + 缓存，构建需要，**保留** |
| `/root/.local` | 578 MB | 含 magpie 二进制，**保留** |
| `/root/.rustup` | 746 MB | Rust 工具链，不确定是否需要 |
| `/opt/ghidra` | 1.8 GB | 两个版本（12.1.4 + 12.2），可留一个省 885 MB |
| `/opt/workbuddy2api-panel` | 1.5 GB | 业务数据，**保留** |
| `/opt/awsquick-2api` | 877 MB | 业务服务，**保留** |
| `/var/lib/containerd` | 8.2 GB | 容器运行时（含镜像层），删未用镜像后应已缩小 |

**如果还要再腾空间**，优先级：
1. `snap remove gnome-core26` → 2.4 GB
2. 删旧项目（用户定）→ 最多 8.8 GB
3. `/opt/ghidra` 留一个版本 → 885 MB

---

## 八、结论

| 项 | 判定 |
|---|---|
| 磁盘 | ✅ 23 GB 可用，占 71%，**可以继续构建** |
| 内存 | ✅ 可用 2.4 GB，swap 剩 8.9 GB |
| CPU | ⚠️ 2 核，编译期会满载，magpie 常驻吃 37% |
| 服务 | ✅ 全部 active / healthy，无 failed |
| 安全 | ✅ fail2ban 运行，0 次失败登录 |
| 时间同步 | ✅ 正常 |
| 系统日志 | ✅ 无严重错误 |

**可以直接恢复构建**。2 核 3.7G 编 RN/Expo 项目偏吃力（这是之前 Gradle 卡在内存上的原因），建议：

- 构建时临时停 magpie（省 37% CPU + 213 MB 内存）
- 用 `--max-workers=2 -Xmx2g -XX:MaxMetaspaceSize=640m`
- 每 10 分钟 `df -h /` 盯一次

---

*报告由 lead 于 2026-12-06 生成。所有数据均来自服务器实测。*
