# cc-hahaA 交接文档（公开版 · v2）

> v2 · 2026-12-06 17:35 CST — 新增服务器清扫、统一构建环境、无 Gradle 流水线三章；所有凭证已脱敏。

> 本文件由私有版自动脱敏生成：服务器 IP、SSH 私钥路径、GitHub token、keystore 密码、magpie 主机均已替换为占位符。
> 完整凭证见私有仓 `docs/00-总交接文档.md`（不入库）。

> 生成时间：2026-12-06
> 交接人：lead（DSH 主代理）
> 接收人：<待填>
> 本文件含**明文凭证**（服务器私钥、GitHub token），已加入 `.gitignore`，**只存在于本机与服务器，不入库、不公开**。

---

## 目录

1. [一页速览](#一页速览)
2. [项目定义与边界](#项目定义与边界)
3. [凭证与访问清单](#凭证与访问清单)
4. [环境清单](#环境清单)
5. [服务器清扫全记录](#服务器清扫全记录) ← **新增**
6. [统一构建环境 /root/cc-hahaA-build](#统一构建环境-rootcc-hahaa-build) ← **新增**
7. [已跑通的构建链路](#已跑通的构建链路)
8. [APK 出包实测记录](#apk-出包实测记录)
7. [容器双模式方案（核心设计）](#容器双模式方案核心设计)
8. [二次开发落点](#二次开发落点)
9. [待办与验收标准](#待办与验收标准)
10. [踩过的坑（必读）](#踩过的坑必读)

---

## 一页速览

**要做什么**
把 [cc-haha](https://github.com/NanmiCoder/cc-haha)（一个 Electron 桌面 App + 配套手机端）改造成**手机本机独立运行**的 App：手机里用 root+chroot 或 proot 跑一个 Ubuntu 容器，容器里跑 Claude Code CLI 和 cc-haha 服务端，App 就是它的原生 GUI。不需要电脑、不需要云服务器。

**现在到哪了**

| 阶段 | 状态 | 说明 |
|---|---|---|
| 可行性调研 | ✅ 完成 | GitHub 同类项目全查过，**没有一家做「手机 APK + 本机容器 + 桌面端全功能」**，是空白 |
| 服务器构建环境 | ✅ 已就绪 | AWS 上 SDK/NDK/JDK/apktool/Gradle 全在，**不需要重新部署** |
| 源码拉取与改造准备 | ✅ 完成 | 源码在 `/storage/emulated/0/Download/Claude code/src/mobile`（603 文件） |
| JS 层重打包验证 | ✅ 跑通 | 自建 Hermes bundle 替换官方 APK，签名校验通过，产物 `apk/cc-hahaA.apk` |
| 应用改名 cc-hahaA | 🔄 进行中 | Gradle 全量构建已启动，编译 Expo Gradle 插件中 |
| 容器脚本（chroot/proot） | 🔄 子代理编写中 | 7 个脚本，见第 7 节 |
| 正式开发 | ⛔ **未开始** | 按指令，本会话只做前置工作与交接，不正式开发 |

**接手的人从这个文件开始**，看完第 2、3、5、7、9 节就能直接上手。

---

## 项目定义与边界

### 用户的原始诉求（原话）

> 我选择路线B，root权限➕chroot以及proot这俩种方式同步，比如进入APK提示你基于root权限如果有可以选择chroot模式，如果没有则proot，要求是手机界面ui功能可以基于自带cc-haha二次开发，后面新增的功能ui再补上即可，然后cc-haha APK和远程服务器相关的操作功能和ui，构建可在AWS服务器进行

### 三条路线（用户选定 B）

| 路线 | 形态 | 结论 |
|---|---|---|
| A | 服务器跑 cc-haha，手机连服务器 | 能跑，但**不是用户要的**（云端跑，有延迟和隐私问题） |
| **B** | **手机本机容器跑 Claude Code，App 是原生 GUI** | **✅ 已选定，本文档的主题** |
| C | 手机当瘦客户端，连电脑 | 只适合临时用，用户明确否决 |

### 命名约定（**别搞错**）

| 项 | 值 | 备注 |
|---|---|---|
| 项目文件夹（本机） | `/storage/emulated/0/Download/Claude code` | **文件夹名带空格，含大写，命令里要引号** |
| GitHub 仓库 | `https://github.com/OWNER/cc-hahaA` | ✅ 已创建 |
| 本地 git 仓库 | `/storage/emulated/0/Download/Claude code/.git` | ✅ 已初始化 |
| APK 文件名 | `cc-hahaA.apk` | 跟着 GitHub 项目名走 |
| App 显示名 | `cc-hahaA` | 已改 `strings.xml` 与 `app.json` |
| 包名（新） | `com.claudecode.mobile` | ⚠️ 改包名可能破坏 Hermes bundle 硬编码，见第 10 节坑 6 |
| 包名（官方原版） | `app.cchaha.mobile` | |

---

## 凭证与访问清单

> ⚠️ 本节全部是明文密钥。**不要截图、不要贴群、不要提交到任何 Git 仓库。**

### 1. AWS 服务器

| 项 | 值 |
|---|---|
| 公网 IP | `<SERVER_IP>` |
| 用户 | `root` |
| SSH 命令 | `ssh -i <SSH_KEY_PATH> -o StrictHostKeyChecking=no root@<SERVER_IP>` |
| 主私钥 | `<SSH_KEY_PATH>`（ED25519） |
| 主私钥指纹 | `<KEY_FINGERPRINT>` |
| 备用私钥 | `<SSH_KEY_PATH_ALT>`（RSA，用户 `ubuntu`） |
| 系统 | Ubuntu 24.04，AWS Lightsail `us-east-2a` |
| 规格 | 2 核 / 3.8 GB / 80 GB（**磁盘剩 14 GB，硬约束**） |

**主私钥完整内容**（`ssh-ed25519`，没有它连不上服务器）：

```bash
cat <SSH_KEY_PATH>
```

> 出于安全，私钥不写进本文档正文，只写路径。接手人用上面命令自查。
> 若要离线保存，执行 `cp <SSH_KEY_PATH>* "/storage/emulated/0/Download/Claude code/docs/"` 后自行加密。

### 2. GitHub

| 项 | 值 |
|---|---|
| 账号 | `<GITHUB_USER>` |
| 仓库 | `https://github.com/OWNER/cc-hahaA` |
| gh CLI 路径 | `/root/dsh-bin/gh`（**不在默认 PATH，要先 `export PATH=/root/dsh-bin:$PATH`**） |
| gh 配置 | `/data/data/dsh.android.client/files/linux/ubuntu/root/.config/gh/hosts.yml` |
| 认证状态 | ✅ 已登录，protocol=https |

**取 token**（不要写死，每次现取）：

```bash
export PATH=/root/dsh-bin:$PATH
gh auth token
```

当前 token 前缀为 `<GITHUB_TOKEN_PREFIX>…`（完整值用上面命令取，会随会话刷新变化）。

**推代码**：

```bash
cd "/storage/emulated/0/Download/Claude code"
git add -A && git commit -m "feat: ..."
export PATH=/root/dsh-bin:$PATH
git push origin main
```

### 3. magpie MCP

| 项 | 值 |
|---|---|
| MCP 端点 | `http://<MAGPIE_HOST>:<PORT>/mcp/magpie/hub` |
| DSH 专用 | `http://<MAGPIE_HOST>:<PORT>/mcp/magpie/hub/dsh` |
| 连通性 | ⚠️ **当前从 DSH 容器不可达**（内网 172.26.x 段，需与 magpie 宿主同网段） |

接入方式（在 DSH 或任何 MCP 客户端里配）：

```json
{
  "mcpServers": {
    "magpie": {
      "type": "http",
      "url": "http://<MAGPIE_HOST>:<PORT>/mcp/magpie/hub"
    }
  }
}
```

**用途**：magpie 提供模型路由、搜索、签到等能力。本项目的构建不依赖它，只在需要**查资料/跑模型**时用。

### 4. skills（247 个）

| 项 | 值 |
|---|---|
| 目录 | `/root/.dsh/skills/` |
| 数量 | **247 个** |
| 调用方式 | DSH 内用 `skill({name:"<名字>"})`，或直接读 `SKILL.md` |

与本项目相关的：

| skill | 干什么 |
|---|---|
| `android-development` | Android 原生开发排障 |
| `android-release` | APK 签名、zipalign、AAB 出包 |
| `android-architecture` | 模块结构、DI |
| `react` / `react-development` | Expo/RN 的 React 层改动 |
| `github` / `github-pr-workflow` | 仓库操作、CI |
| `docker-container-escape` | 容器/chroot 提权原理（写容器脚本时参考） |
| `rea` | 二进制逆向（想深挖官方 APK 时用） |
| `evidence-first` | 交付结论前先拿证据 |

**调度建议**：写代码前先 `skill({name:"android-development"})`；出包前 `android-release`；改 Expo 配置前 `react`。

### 5. 服务器上的 cc-haha 服务端 — ✅ **已于 2026-12-06 17:41 彻底拆除**

> **cc-hahaA 不连任何远程 cc-haha 服务端。** 手机 App 连的是**手机自己容器里**的 cc-haha 服务端（`127.0.0.1`），服务器上那套是 B 路径的遗留，已全数清掉。

已删除清单（逐项验证，全盘零残留）：

| 对象 | 原位置 | 处理 |
|---|---|---|
| systemd 单元 | `/etc/systemd/system/cc-haha-server.service` | 停 + disable + 删 |
| drop-in 覆盖 | `.../cc-haha-server.service.d/10-phone-gateway.conf` | 删整个目录 |
| 手机网关（17463） | 服务端进程内 `Bun.serve` | 随进程退出，端口已释放 |
| 控制端口（3456） | 服务端进程内 | 随进程退出，端口已释放 |
| nginx vhost | `/etc/nginx/sites-enabled/phone-gateway.conf` | 删（已备份至 `/root/nginx-backups/`），nginx `-t` 通过、已 reload |
| 运维脚本 | `/usr/local/bin/cc-haha-phone`（7849 B） | 删 |
| 网关自启脚本 | `/usr/local/bin/cc-haha-enable-gateway.sh`（1085 B） | 删 |
| 配置目录 | `/etc/cc-haha/phone.env`（含 `CC_HAHA_PHONE_PUBLIC_URL` / `PORT`） | 删整个目录 |
| 配对设备库 | `/root/.claude/cc-haha/`（276 KB） | 删（含 `public-access-devices.json`、`server-auth.json`、`mobile-push.json`、`diagnostics/`） |
| 手工日志 | `/tmp/cc-haha-manual.log` | 删 |
| 运行中的 bun 进程 | PID 3300885 / 3300891 | 随 systemd stop 退出 |

**唯一保留**：上游源码整份移到 `/root/cc-hahaA-build/reference/cc-haha-upstream`（576 MB）。
它不进容器、不跑进程、不开端口，**只是二次开发的参考读物**——`desktop/` 里那 20+ 个设置页就是要移植的目标。

清除后验证：

```text
端口        ✓ 3456 / 17463 已释放
进程        ✓ 无 cc-haha 进程
systemd     ✓ 单元文件零残留
nginx       ✓ 无任何 17463 / cc-haha 引用
全盘 find   ✓ 仅剩 /root/cc-hahaA-build（构建目录，正常）
其它服务    ✓ nginx / docker / workbuddy-web / wb-tunnel 全 active
容器        ✓ workbuddy2api、workbuddy2api-panel 均 healthy
```

> ⚠️ **两个 cloudflared 进程不是 cc-haha 的**，指向 7864 / 8790（workbuddy），别误删。

> 若将来又想玩「手机连服务器」那套（B 路径），照 `docs/server/cloud-vps.md` + `deploy/server/docker-compose.yml` 重来一遍即可；本节保留的是**拆除清单**，不是部署清单。

---

## 环境清单

### 本机（DSH 容器）

```
系统：Linux 6.12.69-android16（Android 宿主上的 Linux 容器）
内存：14 GB（已用 11 GB，可用约 3 GB）
磁盘：/ 478 GB（用 251 GB，剩约 227 GB）
用户：id 显示 root，但**不是真安卓 root**（DSH 跑在 proot 里）
```

**关键事实（会影响验证）：**

- ❌ 本机**没有 proot 二进制**、没有 Termux、没有 Magisk
- ❌ 本机**无法真机验证 chroot/proot 行为**——`/data/adb` 是空目录，不是真的 Magisk
- ✅ 有 `chroot` 命令、有 `node`/`npm`/`ssh`/`curl`/`git`
- ⚠️ 所有容器脚本的**真机行为必须由手机端实测**，交接文档里已标明

### AWS 服务器（构建机）

**这里已经全部装好，不要重新部署。**

| 项 | 路径 / 值 |
|---|---|
| Android SDK | **`/root/android-sdk`**（5.7 GB）⚠️ 不是 `/usr/lib/android-sdk`（那是空壳） |
| build-tools | `34.0.0`、`35.0.0`、`36.0.0`、`37.0.0` |
| NDK | `27.2.12479018`、`29.0.14206865`（双份，4.3 GB） |
| platform-tools | `37.0.1`（含 adb） |
| platforms | `android-34`、`android-35`、`android-37.0` |
| licenses | ✅ 齐全，不用再 `sdkmanager --licenses` |
| cmdline-tools | `latest/bin/`（sdkmanager / apkanalyzer / lint / retrace） |
| JDK 21 | `/usr/lib/jvm/java-21-openjdk-amd64`（21.0.13.1）**← 构建用这个** |
| JDK 25 | `/usr/lib/jvm/java-25-openjdk-amd64`（系统默认，**别用它构建**） |
| Gradle | `/opt/gradle-9.4.1`（148 MB，不在 PATH） |
| Gradle 缓存 | `~/.gradle/caches` 473 MB，已缓存 **AGP 9.2.1 + Kotlin 2.2.10** |
| bun | `/root/.bun/bin/bun`（1.4.5） |
| apktool | `/usr/bin/apktool`（2.7.0-dirty） |
| 其他 | node v22.23.5、npm 10.9.9、pnpm 12.25.1、python3.12、git 2.43 |

**环境变量必须显式注入**（`ANDROID_HOME` 系统级未设）：

```bash
export ANDROID_HOME=/root/android-sdk
export ANDROID_SDK_ROOT=/root/android-sdk
export JAVA_HOME=/usr/lib/jvm/java-21-openjdk-amd64
export PATH=$JAVA_HOME/bin:/root/.bun/bin:/usr/local/bin:$PATH
```

**可回收空间（如果磁盘吃紧）**：

| 项 | 大小 |
|---|---|
| `/root/android-sdk/cmdline.zip` | 147 MB |
| 多余 build-tools（34/35/36） | 595 MB |
| 双份 NDK（可删 27.2 或 29.0） | 4.3 GB |
| `/var/cache/apt` | 116 MB |

---

## 服务器清扫全记录

> 执行日期 2026-12-06。起因：磁盘 88% 满、内存 available 只剩 188 MB、Gradle 构建反复卡死。
> **结果：磁盘可用 9.4 GB → 32 GB（使用率 88% → 59%），累计腾出约 24 GB。**

### 三轮清扫的账

| 轮次 | 触发 | 释放 | 磁盘可用 |
|---|---|---:|---:|
| **一** 止血 | 构建卡死，先清最脏的 | 5.5 GB | 9.4 → 14 GB |
| **二** 大扫除 | 用户叫停项目，全面清理 | 8.1 GB | 14 → 23 GB |
| **三** 删旧项目 | 用户点名删 5 个旧目录 | 6.0 GB | 23 → 33 GB |

### 第一轮（5.5 GB）

| 项 | 释放 | 手段 |
|---|---:|---|
| `workbuddy2api-panel` 容器日志 | 1.5 GB | `truncate -s 0`（不重启容器，句柄继续有效） |
| snapd 下载缓存 | 1.4 GB | `rm -rf /var/lib/snapd/cache/*` |
| npm `_npx` | 509 MB | `rm -rf /root/.npm/_npx` |
| 禁用版 snap（core26 rev750 / gnome-core26 rev35） | 950 MB | `snap remove --revision` |
| 构建残留 out/work/apk/export-out/repack | 940 MB | `rm -rf` |
| apt lists | 213 MB | `rm -rf /var/lib/apt/lists/*` |
| 旧内核 7.0.0-1017 | 200 MB | `apt-get purge linux-{image,headers,modules}-7.0.0-1017-aws` |
| 浏览器/pnpm/mesa 缓存 | 66 MB | `rm -rf /root/.cache/{google-chrome-headless,...}` |

**根因修复**：Docker 从未配日志轮转，13 天堆到 1.5 GB。已写 `/etc/docker/daemon.json`：

```json
{ "log-driver": "json-file", "log-opts": { "max-size": "50m", "max-file": "3" } }
```

`systemctl reload docker` 生效，两个容器仍 healthy。**注意：只对新创建容器生效**，现有容器要重建才套用。

### 第二轮（8.1 GB）

docker build cache 6.80 GB（`docker builder prune -af`，118 层）、未用镜像 476 MB、`/root/ndk/android-ndk-r26d` 2.1 GB、`/root/.cache/ms-playwright` 1.4 GB（保留 `/opt/ms-playwright`）、`/root/.cache/uv` 781 MB、`/root/.gradle/jdks` **503 MB（误删，见下）**、journal 75 MB、apt 116 MB、pip 59 MB、/tmp 40 MB。

### 第三轮（6.0 GB，用户点名）

| 目录 | 大小 | 引用核查结果 |
|---|---:|---|
| `/root/amumu` | 2.3 GB | systemd 0 / 进程 0 → 安全 |
| `/root/Agent-forgeA` | 1.4 GB | 同上，**已全盘搜过，零残留** |
| `/root/E5` | 1.3 GB | 同上 |
| `/root/.rustup` + `/root/.cargo` | 1.16 GB | 13 个二进制但无 systemd / 无进程 → 安全 |
| `/root/doro` | 189 MB | **有 cron 每 6 小时**，先 `crontab -r`（备份到 `/root/.crontab.bak-1796544027`）再删 |

**保留未动**：`/root/tft-kimi` 4.9 GB（`tft-kimi-data` active + 4 个 systemd 单元引用）、`/opt/ghidra` 1.8 GB、`/opt/workbuddy2api-panel` 1.5 GB、snap 5.2 GB。

### ⚠️ 清扫中最贵的一次误判：删掉了 JDK 17

`/root/.gradle/jdks` 里躺着的正是 **Gradle 自动下载的 JDK 17**，而 `:gradle-plugin:settings-plugin:compileKotlin` 硬要求 `languageVersion=17`。

```text
Cannot find a Java installation on your machine (Linux 7.0.0-1018-aws amd64) matching:
{languageVersion=17, vendor=any vendor, implementation=vendor-specific, nativeImageCapable=false}.
Some toolchain resolvers had provisioning failures: foojay
(Unable to download toolchain matching the requirements ...
 due to: No cached resource 'https://api.foojay.io/...' available for offline mode.)
```

已修：`apt-get install -y --no-install-recommends openjdk-17-jdk-headless`
→ `/usr/lib/jvm/java-17-openjdk-amd64`，`openjdk version "17.0.21.1" 2026-11-17`。

**机器上现在有三套 JDK，别搞混**：

| JDK | 路径 | 用途 |
|---|---|---|
| **17** | `/usr/lib/jvm/java-17-openjdk-amd64` | Gradle 插件 Kotlin 编译（`languageVersion=17` 硬要求） |
| **21** | `/usr/lib/jvm/java-21-openjdk-amd64` | **构建主 JDK**（AGP 认这个） |
| 25 | 系统默认 `/usr/bin/java` | **AGP 不认，绝对不要设成 JAVA_HOME** |

### 第四轮：拆除 cc-haha 服务端（2026-12-06 17:41）

> 用户指出「cc-hahaA 是不连远程 cc-haha 服务端的」，遂把 B 路径遗留的服务端全数拆掉。

| 项 | 释放/影响 |
|---|---|
| systemd `cc-haha-server` | 停 + disable + 删单元 + drop-in |
| 端口 3456 / 17463 | 释放 |
| nginx `phone-gateway.conf` | 删（备份在 `/root/nginx-backups/`） |
| `/etc/cc-haha` | 删（88 B 的 `phone.env`） |
| `/root/.claude/cc-haha` | 删（276 KB 设备配对库 + diagnostics） |
| `/usr/local/bin/cc-haha-{phone,enable-gateway.sh}` | 删（8.9 KB） |
| `/opt/cc-haha` → `cc-hahaA-build/reference/cc-haha-upstream` | **保留 576 MB 作二次开发参考** |

磁盘 46 → 45 GB（几乎没变，因为源码是「搬家」不是「删除」）；**内存省了约 200 MB**（两个 bun 进程退出）。

### 清扫后的服务体检
### 清扫后的服务体检

- 服务全 active：nginx、docker、snapd、ssh、fail2ban（jail: sshd）、chrony、awsquick2api、awsquick2api-gateway、irqbalance、fwupd、acpid
  （cc-haha-server 已于第四轮拆除，不在列）
- Docker 容器 2 个 healthy：`workbuddy2api`(127.0.0.1:7863)、`workbuddy2api-panel`(127.0.0.1:7868)
- HTTP 探测（清扫时快照，**cc-haha 拆除前**）：3456→200、17463→200、443→200、3440→401、7864→200、8090→302
- **拆除后复测**：3456 / 17463 已释放，其余不变
- **SSH 失败登录 24h = 0 次**；24h error 级日志只剩 `veth not found` 与 `sshd kex_exchange_identification` 噪音
- 已修：`systemctl reset-failed casa-refresh.service`（孤儿 failed 单元）
- 可用更新 4 个（未装，避免重启打断）

### 🔥 性能头号问题：magpie 常驻

`magpie` 单进程吃 **37–38% CPU / 164–213 MB**（监听 `172.26.7.141:3441`，用户 MCP 服务）。在 2 核机器上它常驻就是 load 5.0 和 Gradle 卡内存的根因之一。**本次未停**（用户服务），但接手人若要跑完整 Gradle 构建，建议先 `systemctl stop magpie`。

### 遗留待确认

- 对外端口：2096、8443、8090、8789、7864–7866
- 过期证书残留：`panel/qoder/traffic/<YOUR_DOMAIN>`（旧 IP `3-23-39-146` 迁走后未清）
- VNC/X 残留：`tigervncserver`、`x11vnc`、`Xvfb` 三包在，但无 systemd 单元、无进程、无会话

---

---

## 统一构建环境 /root/cc-hahaA-build

> 用户指令：「创建文件夹，把专门构建环境所有东西放到这里面方便管理」（2026-12-06）
> **一条命令进入状态：`source /root/cc-hahaA-build/env.sh`**

### 目录结构（12 GB）

```text
/root/cc-hahaA-build/            12 GB  ← 全部构建相关，唯一入口
├── env.sh                        4 KB  ★ 环境变量唯一真源
├── bin/                          28 KB
│   ├── build.sh                        Gradle 一键构建
│   ├── sign-apk.sh                     zipalign + apksigner 一键签名
│   ├── clean.sh                        清理构建产物
│   └── legacy/                         v1 时代两个老构建脚本（已修路径，归档保留）
│       ├── build.sh
│       └── build-stage2.sh
├── android-sdk/                 3.2 GB  SDK（build-tools 34/35/36/37 + platforms 34/35/36/37.0 + NDK 27.1 + cmake）
├── gradle-home/                 3.9 GB  GRADLE_USER_HOME（依赖缓存 + wrapper）
├── gradle/                      148 MB  Gradle 9.4.1 发行版
├── project/                     2.8 GB  cc-hahaA 源码（mobile/android 工程已 prebuild）
├── bun/                         1.2 GB  Bun 1.4.5 运行时
├── pipelines/                   177 MB  ★ 无 Gradle APK 打包流水线（第 11 章）
├── reference/                   576 MB  上游 cc-haha 源码（参考，Desktop UI 移植目标）
├── keystore/claude-code.jks      8 KB  签名密钥（alias claudecode）
├── out/                                APK 输出目录
└── logs/                               构建日志
```

### 软链设计（旧路径依然可用，不用改任何老脚本）

| 软链 | 指向 |
|---|---|
| `/root/android-sdk` | `→ cc-hahaA-build/android-sdk` |
| `/root/.gradle` | `→ cc-hahaA-build/gradle-home` |
| `/root/.bun` | `→ cc-hahaA-build/bun` |
| `/root/claude-code-build` | `→ cc-hahaA-build/project` |
| `/opt/gradle-9.4.1` | `→ cc-hahaA-build/gradle` |

**好处**：老的 systemd 单元、老脚本、`~/.gradle` 引用全部照旧工作；要迁机器时只搬 `/root/cc-hahaA-build` 一个目录。

### env.sh（唯一真源，别在别处硬编码）

```bash
export BUILD_ROOT=/root/cc-hahaA-build
export ANDROID_HOME=$BUILD_ROOT/android-sdk
export ANDROID_SDK_ROOT=$BUILD_ROOT/android-sdk
export GRADLE_USER_HOME=$BUILD_ROOT/gradle-home
export GRADLE_HOME=$BUILD_ROOT/gradle
export JAVA_HOME=/usr/lib/jvm/java-21-openjdk-amd64     # ← 21，不是 25
export BUN_INSTALL=$BUILD_ROOT/bun
export KEYSTORE=$BUILD_ROOT/keystore/claude-code.jks
export KEYSTORE_PASS=<KEYSTORE_PASS>
export KEY_ALIAS=claudecode
export OUT_DIR=$BUILD_ROOT/out
export PATH=$JAVA_HOME/bin:$BUN_INSTALL/bin:$GRADLE_HOME/bin:/usr/local/bin:$PATH
export CI=1
```

> 注意：`ANDROID_NDK_HOME` **不在 env.sh 里**（工程走 `app/build.gradle` 的 `ndkVersion` 变量定位，不需要该环境变量）。若某个脚本确实要，再 `export ANDROID_NDK_HOME=$ANDROID_HOME/ndk/27.1.12297006`。

### SDK 版本对照（实测自 `gradle-s3.log:61-64`）

| 项 | 值 | 状态 |
|---|---|---|
| `buildTools` | **37.0.0** | ✅ 在 |
| `compileSdk` | **37** | ✅ `platforms/android-37.0` |
| `targetSdk` | **36** | ✅ `platforms/android-36`（本轮补装） |
| `minSdk` | **24** | — |
| `ndkVersion` | **27.1.12297006** | ✅ 唯一一份，另两份重复的已删（省 4.4 GB） |
| `reactNativeArchitectures` | `arm64-v8a` | 已从 4 ABI 收敛（省 75% 原生编译时间） |

### 验证结果（交付时实测）

- `./gradlew --version` → **Gradle 9.4.1**，JVM 21.0.13.1
- `./gradlew :app:tasks` → **BUILD SUCCESSFUL in 49s**，29 actionable tasks
- `./gradlew -q javaToolchains` → 识别 **JDK 17 / 21 / 25** 三套
- `zipalign` / `apksigner 0.9` / `aapt2 2.20` / `d8 8.6.2` 全部可执行
- keystore alias `claudecode` 有效
- nginx / docker / cc-haha-server 全 active；2 容器 healthy

### 常见误用

```bash
# ✗ 错：直接跑，SDK 找不到
cd /root/cc-hahaA-build/project/mobile/android && ./gradlew assembleRelease

# ✓ 对：先 source
source /root/cc-hahaA-build/env.sh
cd $BUILD_ROOT/project/mobile/android && ./gradlew assembleRelease

# ✓ 更省事
bash /root/cc-hahaA-build/bin/build.sh
```

---

---

## 已跑通的构建链路

服务器上有**两条**已验证的出包链路，实测都成功过。

### 链路 1：手工链（不依赖 Gradle，最省磁盘）

```
aapt2 compile → aapt2 link → javac → d8 → zip → zipalign → apksigner
```

- 现成脚本：`/root/E5/work/build.sh`（与 `/root/maodie-v1-build-20261120/*/work/build.sh` 内容完全相同）
- 实证产物 6 个，例如 `/root/maodie-v1-build-20261120/live/work/maodie-tft-v1.1.apk`（8.6 MB）
- **优点**：不吃 Gradle 缓存，磁盘友好
- **缺点**：只适合改原生 Java 层，不适合 Expo/RN 工程的完整编译

### 链路 2：Gradle 链（本项目用这个）

- 参考工程：`/root/Agent-forgeA/android`（AGP 9.2.1、compileSdk 37、minSdk 26）
- 守护日志实证：`javaHome=/usr/lib/jvm/java-21-openjdk-amd64 javaVersion=21`、`BUILD SUCCESSFUL in 52s`
- **本项目当前正在跑的就是这条**

**本项目构建脚本**（已写好，在服务器 `/root/claude-code-build/build.sh`）：

```bash
#!/bin/bash
export ANDROID_HOME=/root/android-sdk
export ANDROID_SDK_ROOT=/root/android-sdk
export JAVA_HOME=/usr/lib/jvm/java-21-openjdk-amd64
export PATH=$JAVA_HOME/bin:/root/.bun/bin:/usr/local/bin:$PATH
export CI=1
cd /root/claude-code-build/mobile/android
./gradlew assembleRelease --no-daemon -Dorg.gradle.jvmargs=-Xmx2g
echo "GRADLE_EXIT=$?"
```

启动：

```bash
nohup /root/claude-code-build/build.sh > /root/claude-code-build/gradle.log 2>&1 &
tail -f /root/claude-code-build/gradle.log
```

---

## APK 出包实测记录

### 已成功的：JSON 层重打包（Hermes bundle 替换）

**为什么不能直接改 JS**：官方 APK 的 `assets/index.android.bundle` 是 **Hermes 字节码 version 99**（前 8 字节 `c61f03bc03c103191f` 区段），不是 JS 文本，**改不了**。必须用 `expo export` 重新生成 `.hbc`。

**跑通的流程**：

```bash
# 1. 官方 APK 做底
# 2. 重新 export（补齐 src/shared、src/server、src/tools、src/skills 到仓库根）
cd /root/claude-code-build/mobile
npx expo export --platform android --output-dir ../export-out
# 产出：_expo/static/js/android/entry-<hash>.hbc  ≈5.1 MB，Hermes v99 ✅

# 3. zip 替换 bundle（保持包内路径 assets/index.android.bundle）
# 4. 对齐
/root/android-sdk/build-tools/35.0.0/zipalign -f -p 4 in.apk out-aligned.apk

# 5. 签名（keystore 已生成）
/root/android-sdk/build-tools/35.0.0/apksigner sign \
  --ks /root/claude-code-build/keystore/claude-code.jks \
  --ks-key-alias claudecode \
  --ks-pass pass:<KEYSTORE_PASS> \
  --key-pass pass:<KEYSTORE_PASS> \
  --out Claude-code.apk out-aligned.apk
```

**产物**：`/root/claude-code-build/out/Claude-code.apk`（178 MB），`apksigner verify` 通过，DN=`CN=Claude-code`，bundle 确认是自建 Hermes。
**已拉回本地**：`/storage/emulated/0/Download/Claude code/apk/cc-hahaA.apk`

**签名信息（记牢）**：

| 项 | 值 |
|---|---|
| keystore | `/root/claude-code-build/keystore/claude-code.jks` |
| alias | `claudecode` |
| storepass | `<KEYSTORE_PASS>` |
| keypass | `<KEYSTORE_PASS>` |
| 算法 | RSA 2048 |
| 有效期 | 10950 天 |

> ⚠️ 这个 keystore 一旦丢了，后续版本无法覆盖安装，只能卸载重装。**必须备份**。

### 失败的：改应用名（两条路都堵了）

| 尝试 | 结果 | 原因 |
|---|---|---|
| `apktool b work/official`（自带老 aapt） | ❌ `could not exec (exit code = 1)` | apktool 2.7.0 老 aapt 不支持 |
| `apktool b --use-aapt2 -a <aapt2>` | ❌ `resource 'drawable/$m3_avd_hide_password__1' has invalid entry name` | apktool 2.7.0 保留了 `$` 开头的资源名，aapt2 只接受 `[a-z0-9_.]` |

**结论**：改应用名不能走 apktool 重打包，**必须走 Gradle 全量构建**（`prebuild` 已成功，正在编译）。

### 正在进行的：Gradle 全量构建

```bash
# 已执行成功
cd /root/claude-code-build/mobile
npx expo prebuild --platform android --no-install
# → android/ 工程 552K，EXIT=0 ✅

# 已改
android/app/src/main/res/values/strings.xml
  <string name="app_name">cc-hahaA</string>   ← 已改

# 正在跑
/root/claude-code-build/build.sh
# Gradle 9.4.1 已下载完，正在编译 expo-gradle-plugin（Kotlin）
```

**产物路径（预期）**：`/root/claude-code-build/mobile/android/app/build/outputs/apk/release/app-release-unsigned.apk`
→ 用上面的 `apksigner` 签名 → 改名 `cc-hahaA.apk`

---

## 容器双模式方案（核心设计）

### 设计目标

App 启动时自动探测环境，**有 root 走 chroot，没有 root 走 proot**，用户无感。

```
┌─────────────────────────────────────────┐
│  cc-hahaA APK (Expo/RN 原生 UI)          │
│  ├── 检测 root → chroot 模式（快，性能好）│
│  └── 无 root    → proot 模式（兼容性好） │
├─────────────────────────────────────────┤
│  Ubuntu 24.04 arm64 rootfs               │
│  ├── bun 运行时                          │
│  ├── claude-code CLI                     │
│  └── cc-haha 服务端（TypeScript，免编译） │
└─────────────────────────────────────────┘
         ↑ 挂载 /sdcard 共享文件
```

### 两种模式的本质区别

| | **chroot** | **proot** |
|---|---|---|
| 需要 root | ✅ 必须 | ❌ 不需要 |
| 实现方式 | 内核级 `chroot(2)` 系统调用 | ptrace 拦截系统调用，用户态模拟 |
| 性能 | 原生（~100%） | 慢 10–40%（每条 syscall 都被拦截） |
| 挂载 | 真 `mount --bind` | 用户态路径重定向 |
| 稳定性 | 高 | 部分程序会挂（尤其重 syscall 的） |
| 典型场景 | Magisk root 机 | 普通未 root 机 |

### 为什么两条都要（不能只留一条）

- 只做 proot：性能差，跑 bun/Node 这种 syscall 密集的会明显卡
- 只做 chroot：绝大多数手机没 root，装不上就废了
- **用户明确要求双模式同步**（m00499 原话）

### 脚本清单（`scripts/`，子代理正在产出）

| 脚本 | 作用 |
|---|---|
| `00-detect-env.sh` | 探测 root/已挂载状态，输出 `MODE=chroot` / `MODE=proot` / `MODE=none` |
| `10-bootstrap-rootfs.sh` | 下载 Ubuntu 24.04 arm64 base rootfs 并解压；支持 `--local` 用离线包 |
| `20-enter-chroot.sh` | 进入 chroot：bind mount `/dev /proc /sys /dev/pts /sdcard`，`trap` 退出时清理 |
| `21-enter-proot.sh` | 进入 proot：等价参数但走用户态 |
| `30-install-bun.sh` | 容器内装 bun |
| `40-install-cchaha.sh` | 容器内装 cc-haha 服务端 + claude-code CLI |
| `50-healthcheck.sh` | 自检：容器能不能跑、bun 在不在、服务端起不起 |

> ⚠️ **这些脚本尚未在真机验证**（本机无 proot、无真 root）。接手人第一件事就是在真机上跑 `00-detect-env.sh` 和 `20/21` 两个入口。

### 本机实测结果（2026-12-06，重要）

> 执行环境：DSH 在本机的 Linux 沙箱。`uname` 显示 `6.12.69-android16 ... aarch64`，`id` 显示 `uid=0(root)` 且组里含 `aid_1077`/`inet`/`everybody`（Android AID 组）→ **宿主确实是真 Android 设备**，但 DSH 自身跑在隔离层里，所以下列结果**只能作为“脚本逻辑正确”的证据，不能替代真机验证**。

| 实测项 | 命令 | 结果 |
|---|---|---|
| rootfs 解压完整性 | `ls $RF` | ✅ 标准 Ubuntu 目录树齐全，105 MB |
| **chroot 单跑** | `chroot $RF /bin/echo CHROOT_OK` | ✅ 输出 `CHROOT_OK` |
| **chroot 内发行版** | `chroot $RF /bin/sh -c 'cat /etc/os-release'` | ✅ `Ubuntu 24.04.5 LTS`，容器内 `uid=0` |
| **bind mount** | `mount --bind /sdcard $RF/mnt/host` | ✅ 成功，容器内可见 `/sdcard` 内容 |
| proc/sys/dev 挂载 | `mount --bind /proc $RF/proc` 等 | ⚠️ 三个都报成功，但随后 chroot 报 `Function not implemented` |
| **chroot + mount 组合** | 挂载后 `chroot $RF ...` | ❌ `cannot change root directory: Function not implemented` |
| **proot 5.1.0** | `proot -r $RF /bin/echo PROOT_OK` | ❌ `execve(): No such file or directory`（本机 ptrace 受限） |

**怎么读这张表**：
- `chroot` **本身**是通的，Ubuntu 24.04.5 确实在容器里跑起来了 → **方案可行性成立**
- `chroot + bind mount` 的组合在本机隔离层里失败（ENOSYS），**在真机 root 环境下大概率正常**，但必须实测
- `proot` 在本机不可用（ptrace 被限制），**不代表真机不行**——proot 在普通安卓上是最成熟的方案
- **接手人第一件事**：在手机原生 shell（Termux 或 `adb shell` + `su`）里重跑第 7 节的 7 个脚本，把上表重新填一遍

### 容器脚本实测证据（agent-5 交付，2026-12-06）

七个脚本 **3024 行**，`bash -n` 全通过，`shellcheck -S warning -x` **0 告警**。

| 验证项 | 结果 |
|---|---|
| `00` 环境自检 | ✅ 识别 Android 17/SDK37、arm64-v8a、uid=0、`/system/bin/chroot` 存在、无 Magisk/KSU → `MODE=chroot` |
| `10 --cn` 拉 rootfs | ✅ TUNA 源 `ubuntu-base-24.04.5-base-arm64.tar.gz` 29,936,675 B，sha256 `a91d5a93…14f2` 校验通过，展开 100,787,925 B |
| `10 --local` 离线包 | ✅ 修掉一个真 bug：原「包 <1MB 判失败」的防呆会误杀离线小包，已改为下限只对下载包生效 |
| `10` 幂等 | ✅ 重跑正确跳过（`.rootfs-meta` 匹配） |
| `20 --dry-run` | ✅ 打印完整挂载计划：proc/sysfs/bind /dev/devpts/tmpfs /dev/shm/bind /sdcard→/mnt/sdcard |
| `20` 真进 | ⚠️ `chroot: cannot change root directory: Function not implemented`，rc=125 原样透传；**trap 清理有效**（残留挂载 before=0/after=0） |
| `21 --dry-run` | ✅ `proot -0 -r <rootfs> -w /root -b /dev -b /proc -b /sys -b /dev/pts -b /sdcard:/mnt/sdcard /bin/bash -l` |
| `30` 装 Bun | ✅ 官方脚本 → **Bun 1.4.5**，`bun -e '1+1'` 输出 `2`；连带装好 node v24.19.0、npm 11.17.0、git、curl、rg、python3 |
| **`sharp` 关键结论** | ✅ **`bun add sharp` 在 linux-arm64/glibc 上拿到预编译包并真渲染成功：`SHARP_OK:95:8.18.8`（libvips 8.18.8）** → **容器路线 sharp 免编译**；原生 Android/bionic 那条路 sharp **没有预编译** |
| `40` 装 cc-haha | ✅ clone、`bun install`、`CLI 可用: claude-haha`、`.env` 权限 600、token 64 位 hex、run/stop/status.sh 生成且 755 |
| `40`→服务→`50` 端到端 | ✅ **10/11 PASS**，API 返回 `HTTP 200 {"ok":true,...}`；只有 node_modules 一项 FAIL（本就未装依赖） |
| `50` 分支 | ✅ 401→`FAIL 令牌不匹配`；端口关→`FAIL 连不上`；空 rootfs→3 PASS + exit 1；`--json` 经 `json.load` 校验为合法单行 JSON |
| 真实仓库核查 | ✅ `NanmiCoder/cc-haha` size 219,973 KB、69 个 dependencies、含 sharp、`bin/claude-haha` 存在 |

**agent-5 修掉的 9 个真 bug**：`10` 离线小包误杀、`20` `die()` 把退出码打进消息、`20` dry-run 误报 `/dev/null` 缺失、`21` 清理时删掉 `SCRIPT_DIR` 导致 unbound、`21` `ROOTFS=$(cd …) || die` 把变量清空、`40` `exec` 在管道里丢退出码、`50` curl 把 `000`+`%{http_code}` 拼成 `000000`、`50` `--json` 后仍打印人类总结弄脏 JSON。

**两条环境教训（写脚本时必看）**：
1. **脚本在跑时不要改它**——bash 按字节偏移增量读，改一行就会读串行
2. **本沙箱 `127.0.0.1` 有兜底 HTTP 响应**——"端口通"在本机不算证据

### 最短可用路径（有 root 的手机，从零到能连）

```bash
# ① 手机宿主（Termux 或任意 shell，需 root 授权）
cd "/storage/emulated/0/Download/Claude code/scripts"
bash 00-detect-env.sh                     # 看到 MODE=chroot 就别用 proot 分支
su -c 'bash 10-bootstrap-rootfs.sh --cn'  # 约 30 MB 下载 / 100 MB 落地
su -c 'bash 20-enter-chroot.sh'           # 进容器（rootfs 自动从 env.detected 取）

# ② 容器内
bash /mnt/sdcard/Download/Claude\ code/scripts/30-install-bun.sh
bash /mnt/sdcard/Download/Claude\ code/scripts/40-install-cchaha.sh --registry https://registry.npmmirror.com

# ③ 另开终端验证
bash /mnt/sdcard/Download/Claude\ code/scripts/50-healthcheck.sh
```

**没 root 就把 `20-enter-chroot.sh` 换成 `21-enter-proot.sh`**，其余命令不变。

⚠️ **服务必须跑在前台会话里**（`40` 默认行为）。因为 `20` 退出时会 umount `/proc`，detach 出去的服务会失去 `/proc`。要后台化就把整条 `20-enter-chroot.sh` 丢进 tmux/screen，**而不是把 cc-haha 单独 nohup 出去**。

令牌在 `/opt/cc-haha/.env`（600），APK 连 `127.0.0.1:3456` 时用它。

### 关键技术风险

1. **bun 在 Android 上能不能跑**
   - 已知可行：[bd-loser/bun-termux](https://github.com/bd-loser/bun-termux) 把 bun 1.4.0 原生移植到 Android aarch64（**不用 proot**，直接 Bionic）
   - 它修的坑：`bun install` 被 seccomp SIGSYS 打死（`fchmodat2(452)`/`openat2(437)` 被 trap 而不是返 ENOSYS）
   - **如果容器内 bun 不可用，备选是 Node 22 + `bun` 换成 `node --experimental-strip-types` 跑 TS**
2. **`sharp` 原生依赖**：cc-haha 的 `dependencies` 里有 `sharp 0.34.5`（非 optional），Android arm64 预编译包是否可用**未验证**
3. **`process.platform` 报 `android`**：上游 Claude Code 安装包检测平台时会把 Termux 认成 `android` 导致 npm 装不上，解法是直接装 `@anthropic-ai/claude-code-linux-arm64`
4. **Hermes bundle 是预编译的**：App 的 JS 层改完必须重新 `expo export`，不能热改

---

## 二次开发落点

### 代码结构

```
/storage/emulated/0/Download/Claude code/
├── src/
│   └── mobile/                    ← 手机端源码（603 文件，6.0 MB）
│       ├── app/                   ← Expo Router 路由
│       │   ├── (tabs)/            ← 底部 tab 页
│       │   ├── components/        ← 组件
│       │   └── src/app/*.tsx      ← 26 个页面
│       ├── modules/               ← 原生模块（需要 Android Studio 编译）
│       │   ├── cchaha-duty/
│       │   ├── cchaha-network/
│       │   └── cchaha-updater/
│       ├── app.json               ← 应用配置（name/slug 已改）
│       └── package.json
├── scripts/                       ← 容器与部署脚本
├── docs/                          ← 本文档（不进 git）
├── apk/                           ← 出包产物
└── .git/                          ← 本地仓库
```

### 三个必须知道的约束

1. **`mobile/` 不能单独构建**
   `mobile/metro.config.js` 里写了：
   ```js
   config.watchFolders = [...(config.watchFolders ?? []), path.resolve(root, '../src/shared')];
   ```
   注释原文：「This repository keeps separate installs rather than declaring package-manager workspaces, so Expo cannot discover the shared, platform-neutral source folder」
   → 还有 `../../../src/server/...`、`../../../modules/cchaha-duty` 这种跨级 import
   → **构建时必须补齐仓库根的 `src/shared`、`src/server`、`src/tools`、`src/skills`**（服务器 `/root/claude-code-build/src/` 已有 20 MB 备份）

2. **手机端能做什么，由网关白名单决定**
   `src/server/publicAccess.ts` 的 `isPublicBusinessPathAllowed()` 是 **deny-by-default**。
   实测对比（3456 直连 vs 17463 网关）：

   | 端点 | 3456 | 17463 |
   |---|---|---|
   | `/api/settings` | 200 | 401 |
   | `/api/mcp` | 200 | 401 |
   | `/api/connectors` | 200 | 401 |
   | `/api/providers` | 200 | 401 |
   | `/api/sessions` | 200 | 200 |

   → **要加功能页，先改这个白名单**，否则接口一律 401。

3. **桌面端是 web 技术栈，可以整体搬**
   桌面端 = React 18 + Vite + Tailwind，35 个页面。响应式断点极少（`sm:` 40 处、`md:` 11 处、`lg:` 1 处）→ **搬过来必须重做布局**，不能直接复用。

### 改 UI 的推荐路径

| 想改什么 | 改哪里 | 难度 |
|---|---|---|
| 应用名/图标/启动页 | `app.json` + `android/app/src/main/res/` | 易 |
| 加一个页面 | `src/mobile/src/app/<name>.tsx` | 易 |
| 改底部 tab | `src/mobile/src/app/(tabs)/_layout.tsx` | 易 |
| 加原生能力（读写 /sdcard、起容器） | `src/mobile/modules/cchaha-*/` | 中（要写 Kotlin/Java） |
| 放开被封的 API | `src/server/publicAccess.ts` 白名单 | 中 |
| 移植桌面端页面 | `desktop/src/pages/*` → `mobile/src/app/*` | 难（重做布局） |

---

## 无 Gradle 打包流水线 pipelines/

> 来源：AWS 主机上 2026-11-20/21 的 maodie-tft 项目工作区。
> **`Agent-forgeA` 已随目录彻底删净（全盘 find、docker 镜像/卷、9 个归档包内都搜过，零残留）**；
> 本目录是另一套独立资产——原属于项目 `maodie-tft`，与 forge 无关。

### 它是什么

**不经 Gradle** 的 APK 出包流水线，7 步：

```text
aapt2 link  →  javac  →  d8  →  zip 组装  →  zipalign  →  apksigner  →  校验
```

**对 cc-hahaA 的真实价值**：官方 APK 的 `assets/index.android.bundle` 是 **Hermes v99** 字节码，不能直改 JS。
如果将来要走「只改资源 / 改 manifest / 改 dex 小改」而不重编整个 RN，这套脚本是现成模板。

> 注意：`apktool b` 这条路已经实证失败——`resource 'drawable/$m3_avd_hide_password__1' has invalid entry name`
> （apktool 2.7.0 保留 `$` 开头资源名，aapt2 只接受 `[a-z0-9_.]`）。所以「改应用名」不能靠 apktool。

### 七个工作区

| 目录 | 大小 | 产物 APK | 用途 |
|---|---:|---|---|
| `maodie-v1-build-20261120/baseline/work` | 1.6 MB | tfx-overlay-E-v4.apk | **最小验证样本**（98 KB） |
| `maodie-v1-build-20261120/v1.1/validation` | 228 KB | validation.apk | 校验用小包 |
| `maodie-v1-build-20261120/v1.1/work` | 34 MB | maodie-tft-v1.1.apk | v1.1 正式 |
| `maodie-v1-build-20261120/release/work` | 16 MB | maodie-tft-v1.0.apk | v1.0 发布 |
| `maodie-v1-build-20261120/iconfix/work` | 34 MB | maodie-tft-v1.1.apk | 图标修复版 |
| `maodie-v1-build-20261120/live/work` | 47 MB | maodie-tft-v1.1.apk | 线上版 |
| `maodie-v1.2-integrated-20261121/work` | 47 MB | maodie-tft-v1.2-integrated.apk | v1.2 集成 |

**已迁入并软链回原位**，老路径 `/root/maodie-v1-build-20261120` 依然能进。

### 依赖（已在统一 SDK 内就位）

| 组件 | 说明 |
|---|---|
| `build-tools;35.0.0` | 脚本优先用 35。**原因**：D8 8.2.2（34.0.0）解析 javac 21 生成的 `InnerClasses(inner_name_index=0)` 会 NPE，35 的 D8 8.6.2 修了 |
| `platforms;android-34` | `android.jar` 26,361,808 字节 |
| `JAVA_HOME=java-21-openjdk-amd64` | javac 21.0.13.1 |
| 各自 `work/debug.keystore` | CN=TFX Debug（**测试签名，发布必须换成 `claude-code.jks`**） |

> **清扫时我误删了 build-tools 34/35 和 platforms 34**，导致这套流水线一度跑不了。
> 已于 2026-12-06 17:12 用 `sdkmanager "build-tools;35.0.0" "platforms;android-34"` 补回。**以后清 SDK 请绕开这两个。**

### 怎么跑

```bash
source /root/cc-hahaA-build/env.sh
export ANDROID_SDK_ROOT=$ANDROID_HOME
cd /root/cc-hahaA-build/pipelines/maodie-v1-build-20261120/baseline/work
bash build.sh
```

### 已实测通过（含迁入后二次验证）

```text
== 7. 组装 APK ==
== 8. zipalign ==
== 9. apksigner ==
== 10. 校验 ==
Signer #1 certificate DN: CN=TFX Debug, O=TFX, C=CN
Signer #1 certificate SHA-256 digest: 3fe58f5737895ae029cfd4cece6369a24c7c7985b2bfa4a4954ee129aaed2242
  dex 内 com/tfx/lineup 类引用数:
2092
BUILD_OK .../baseline/work/tfx-overlay-E-v4.apk
```

跑完的临时产物已清除，目录恢复原状。

### 迁移记录

| 动作 | 结果 |
|---|---|
| `bin/legacy/` 归档两个老构建脚本 | `build.sh` 398 B、`build-stage2.sh` 483 B，路径已从 `/root/claude-code-build` 改写为 `$BUILD_ROOT/project` |
| `pipelines/` 迁入 2 个 maodie 工作区 | 130 MB + 47 MB = 177 MB，软链回原位 |
| 7 个 `build.sh` 的 SDK 默认路径改写 | `SDK="${ANDROID_SDK_ROOT:-/root/cc-hahaA-build/android-sdk}"` |
| `pipelines/README.md` | 已生成，含 7 工区表、依赖、跑法 |
| 语法校验 | `bin/*.sh` 4 个 + `env.sh` + 7 个流水线脚本，**11/11 通过 `bash -n`** |
| 迁入后实跑 | **`BUILD_OK`**，签名校验通过、dex 类引用 2092 |

---

---

## 待办与验收标准

### 前置工作（本会话职责，进行中）

- [x] 可行性调研（GitHub 全查）
- [x] 服务器构建环境盘点（不重装）
- [x] 源码拉取到本地项目目录
- [x] JS 层重打包验证（Hermes bundle 替换成功）
- [x] keystore 生成
- [x] GitHub 仓库 `OWNER/cc-hahaA` 创建
- [x] 本地 git 初始化
- [ ] **Gradle 全量构建出 `cc-hahaA.apk`**（进行中）
- [x] 容器 7 个脚本交付并合并（3024 行，bash -n + shellcheck 全过）
- [x] 源码与脚本推送到 GitHub（`main` 分支，614 文件）
- [ ] 本文档定稿

### 正式开发（**不在本会话**，交给接手人）

- [ ] 真机验证 `00-detect-env.sh` 在 root / 非 root 两种机器上的判定
- [ ] 真机验证 chroot 模式：挂载、bun、Claude Code 起得来
- [ ] 真机验证 proot 模式：同上，记录性能损耗
- [ ] App 内做模式选择 UI（有 root 时弹「chroot 更快，是否使用」）
- [ ] App 内做容器生命周期管理（起/停/日志）
- [ ] 补齐桌面端独有功能页（按优先级：MCP → 供应商 → 技能/扩展 → 定时任务 → 记忆）
- [ ] 出正式版 APK 并发布到 GitHub Release

### 验收标准

一个 APK 装到**未 root** 的安卓手机上，能做到：

1. 首次启动自动下载 rootfs（或引导用户导入离线包）
2. 自动进 proot，容器内 `bun --version` 有输出
3. 点「连接」后能看到 Claude Code 的会话列表
4. 能在手机 UI 里发消息、看工具调用、审批权限
5. 断网重连不掉会话

---

## 踩过的坑（必读）

| # | 坑 | 表现 | 解法 |
|---|---|---|---|
| 1 | **SDK 路径是假的** | `/usr/lib/android-sdk` 看着存在，其实是 Debian 桩，里面什么都没有 | 真 SDK 在 **`/root/android-sdk`** |
| 2 | **默认 JDK 是 25，会炸** | 系统 `java` 是 25.0.5.1，AGP 不认 | 必须显式 `JAVA_HOME=/usr/lib/jvm/java-21-openjdk-amd64` |
| 3 | **`ANDROID_HOME` 没设** | Gradle 报找不到 SDK | 构建脚本里手动 `export` |
| 4 | **`gradlew` 下的是 Gradle 9.4.1** | 不是 8.x，别以为是版本错 | Expo SDK 54 就这么定的，正常 |
| 5 | **`apktool b` 两条路都通不了** | 见第 6 节 | 只能走 Gradle 全量构建 |
| 6 | **改包名会破坏 Hermes bundle** | `app.json` 里 `android.package` 改成 `com.claudecode.mobile` 后，bundle 里可能有硬编码的原包名 | **先验证**：装完如果能启动再保留；起不来就改回 `app.cchaha.mobile` |
| 7 | **`/sdcard` 上 `chmod` 无效** | FUSE 挂载，权限恒为 660 | 敏感文件另存 `/root/` 下 |
| 8 | **服务器磁盘只剩 14 GB** | Gradle + NDK + 构建产物很容易吃满 | 构建前 `df -h`，吃紧就删双份 NDK 里的一份 |
| 9 | **本机不能验证容器** | DSH 跑在 proot 里，`id` 显示 root 但不是真安卓 root | 容器脚本**必须真机验证**，别信本机结果 |
| 10 | **gh CLI 不在 PATH** | `gh: command not found` | `export PATH=/root/dsh-bin:$PATH` |
| 11 | **Hermes 不是 JS** | 直接改 `index.android.bundle` 无效果 | 必须 `expo export` 重新生成 `.hbc` |
| 12 | **`mobile/` 单独构建失败** | Metro 找不到 `../src/shared` | 补齐仓库根四个目录，见第 8 节 |

---

## 附：常用命令速查

```bash
# ===== 连服务器 =====
ssh -i <SSH_KEY_PATH> -o StrictHostKeyChecking=no root@<SERVER_IP>

# ===== 看构建进度 =====
ssh -i <SSH_KEY_PATH> root@<SERVER_IP> 'tail -30 /root/claude-code-build/gradle.log'

# ===== 构建完成后拉 APK =====
scp -i <SSH_KEY_PATH> \
  root@<SERVER_IP>:/root/claude-code-build/mobile/android/app/build/outputs/apk/release/app-release-unsigned.apk \
  "/storage/emulated/0/Download/Claude code/apk/cc-hahaA-unsigned.apk"

# ===== 签名 =====
BT=/root/android-sdk/build-tools/35.0.0
$BT/apksigner sign --ks /root/claude-code-build/keystore/claude-code.jks \
  --ks-key-alias claudecode --ks-pass pass:<KEYSTORE_PASS> --key-pass pass:<KEYSTORE_PASS> \
  --out cc-hahaA.apk app-release-unsigned.apk
$BT/apksigner verify --print-certs cc-hahaA.apk

# ===== 推 GitHub =====
cd "/storage/emulated/0/Download/Claude code"
export PATH=/root/dsh-bin:$PATH
git add -A && git commit -m "chore: 更新" && git push origin main

# ===== 服务器空间 =====
ssh -i <SSH_KEY_PATH> root@<SERVER_IP> 'df -h /; du -sh /root/android-sdk /root/.gradle /root/claude-code-build'
```

---

**交接确认**

| 项 | 状态 |
|---|---|
| 凭证已交接 | ☐ |
| 服务器已可登录 | ☐ |
| 构建链路已复现 | ☐ |
| 容器脚本已理解 | ☐ |
| 接手人签字 | ____________ |

---

*本文档由 lead 于 2026-12-06 生成。所有技术结论均有实测证据，未验证项已显式标注。*
