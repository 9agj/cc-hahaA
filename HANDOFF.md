# cc-hahaA 交接文档（公开脱敏版）

> **公开脱敏版 · v3（终版）** · 生成 2026-12-06 19:15 CST
> 交接人：lead（DSH 主代理）
> 接收人：<待填>
>
> 本文件由私有版自动脱敏生成：**服务器 IP、内网地址、SSH 私钥路径、keystore 密码、旧域名、服务端口**均已替换为 `<占位符>`。
> 完整凭证见私有仓 `docs/00-总交接文档.md`（不入 `.git`，只存在于本机与服务器）。
>
> **v3 变更（终版收口）**：①**APK 出包闭环**——Gradle 全量构建 22 分 06 秒成功，R8 生效，57.4 MB 产物已真机验证可启动；②**纠正 v2 的错误结论**——「R8 卡死 / 内存不足」是误判；③新增「超级总结」章节；④踩坑第 22 条重写。

---

## 目录

0. [超级总结](#超级总结只看这一节也够) ← **新增 · 只看这节也够**
1. [一页速览](#一页速览)
2. [项目定义与边界](#项目定义与边界)
3. [凭证与访问清单](#凭证与访问清单)
4. [环境清单](#环境清单)
5. [服务器清扫全记录](#服务器清扫全记录) ← **新增**
6. [统一构建环境 /root/cc-hahaA-build](#统一构建环境-rootcc-hahaa-build) ← **新增**
7. [已跑通的构建链路](#已跑通的构建链路)
8. [APK 出包实测记录](#apk-出包实测记录) ← **重写**
9. [容器运行时：bxroot](#容器运行时bxroot唯一方案proot--chroot-已弃用) ← **已换运行时**
10. [二次开发落点](#二次开发落点)
11. [无 Gradle 打包流水线 pipelines/](#无-gradle-打包流水线-pipelines) ← **新增**
12. [待办与验收标准](#待办与验收标准)
13. [踩过的坑（必读）](#踩过的坑必读)
14. [附：常用命令速查](#附常用命令速查)

---

## 超级总结（**只看这一节也够**）

### 这个项目到底要做什么

把 [cc-haha](https://github.com/NanmiCoder/cc-haha)（Electron 桌面 App + 手机端）改造成**手机本机独立运行**的 App：

```
【目标形态】
手机 App（cc-hahaA）
  └─ bxroot 用户态容器（免 root，LD_PRELOAD 路径改写）
       └─ Ubuntu 24.04 容器
            ├─ Claude Code CLI
            └─ cc-haha 服务端
  └─ 原生 GUI（App 直接连容器内的服务）

不需要电脑、不需要云服务器、不需要 Termux。
```

### 现在到哪了（一句话）

**APK 已经出包并真机验证可启动。** 应用名 `cc-hahaA`，包名 `com.claudecode.mobile`，57.4 MB，`claudecode.jks` 签名，路径 `/storage/emulated/0/Download/Claude code/apk/cc-hahaA.apk`。

### 十条战果（全部有实测证据）

| # | 事项 | 状态 | 关键证据 |
|---|---|---|---|
| 1 | 可行性调研 | ✅ | GitHub 全查，**无一家做「手机 APK + 本机容器 + 桌面端全功能」**，是空白 |
| 2 | 服务器清扫 | ✅ | 三轮共腾出 **24 GB**（9.4 → 32 GB 可用），Docker 日志轮转根因已修 |
| 3 | 统一构建环境 | ✅ | `/root/cc-hahaA-build`（12 GB，5 条软链回原位），`source env.sh` 一条命令 |
| 4 | SDK 补齐 | ✅ | build-tools 35/36/37.0.0、platforms 34/35/36/37.0、ndk 27.1.12297006、cmake 3.22.1 |
| 5 | **Gradle 全量出包** | ✅ | **22m 6s / 863 tasks / `GRADLE_EXIT=0`**，应用名 `cc-hahaA` |
| 6 | **R8 混淆** | ✅ **生效** | dex 内 `Laa;` `Laaa;` `Laab;` 短类名，13.5 MB dex |
| 7 | 签名 | ✅ | `CN=Claude-code, OU=Mobile, O=Claude-code, C=CN`，SHA-256 `fa3802ca…757ec0` |
| 8 | 真机验证 | ✅ | **可正常启动**，应用名显示 cc-hahaA |
| 9 | 容器运行时 | ✅ 已定型 | **bxroot v0.2.5**，22 项实测全通（fakeroot/apt/HTTPS/bun/多线程/HTTP） |
| 10 | 无 Gradle 流水线 | ✅ 已迁入 | `pipelines/` 7 工区 177 MB，实跑 `BUILD_OK`，dex 引用 2092 |

### 五个必须知道的关键事实

**① 构建要 22 分钟，而且中段会「安静」**
R8 全程不打印进度，静默 10–20 分钟是**正常**的。判活看 `CPU > 100%` + `jcmd GC.heap_info` 堆在动，**不要看日志、不要 kill**。
v2 文档里写的「R8 卡死、内存不够」是**误判**，已在第 8 章纠正。

**② 必须重签，否则是 debug 包**
Gradle 产物默认 `CN=Android Debug`（RN 模板 `signingConfig signingConfigs.debug`）。**不分发前必须跑** `bash bin/sign-apk.sh`。

**③ keystore 只有 2.7 KB，但它是命根子**
`keystore/claude-code.jks`。换了它，手机上已装的旧版**无法覆盖升级，必须先卸载**。

**④ 环境只需一条命令**
```bash
source /root/cc-hahaA-build/env.sh
```
`env.sh` 只有一个绝对路径 `BUILD_ROOT=/root/cc-hahaA-build`，其余全派生。**搬机器只要放同一路径，一行不用改。**

**⑤ 容器只能用 bxroot**
proot 在本机 `execve()` 直接失败，chroot 一旦 `mount --bind` 就 `Function not implemented`。bxroot **22/22 通过**，唯一残留卡点是 `bun install` 读不到 package.json（详见第 7.6 节，四条排查路线已备好）。

### 接手人从这里开始

```
第一步  读第 8 章        → 搞清楚出包全流程与 R8 真相
第二步  source env.sh    → 环境就绪
第三步  bash bin/build.sh && bash bin/sign-apk.sh   → 出包
第四步  装手机验证        → application-label 应为 cc-hahaA
第五步  读第 7 章        → 进入容器运行时（bxroot）
第六步  读第 10 章       → 开始 UI 二次开发
```

### 未完成的事（明确交接）

| 事项 | 状态 | 卡在哪 |
|---|---|---|
| 容器内跑通 Claude Code CLI | ⛔ 未开始 | 脚本 `40-install-cchaha.sh` 已备好，需真机验证 |
| **`bun install` 在 bxroot 内** | 🔄 **唯一技术卡点** | `error: Bun could not find a package.json file to install from`，见 7.6 |
| UI 二次开发（移植桌面端 20+ 设置页） | ⛔ 未开始 | 设计落点已列在第 10 章 |
| APK 加多 ABI（armv7/x86_64） | ⚠️ 可选 | 现在是单 `arm64-v8a`；改 `gradle.properties:37` 的 `reactNativeArchitectures` |

---

## 一页速览

**要做什么**
把 [cc-haha](https://github.com/NanmiCoder/cc-haha)（一个 Electron 桌面 App + 配套手机端）改造成**手机本机独立运行**的 App：手机里用 **bxroot**（LD_PRELOAD 用户态容器，免 root）跑一个 Ubuntu 容器，容器里跑 Claude Code CLI 和 cc-haha 服务端，App 就是它的原生 GUI。不需要电脑、不需要云服务器。

**现在到哪了**

| 阶段 | 状态 | 说明 |
|---|---|---|
| 可行性调研 | ✅ 完成 | GitHub 同类项目全查过，**没有一家做「手机 APK + 本机容器 + 桌面端全功能」**，是空白 |
| 服务器构建环境 | ✅ **已就绪并统一** | 全部收进 `/root/cc-hahaA-build`（12 GB），软链回原位；`source env.sh` 一条命令搞定 |
| 源码拉取与改造准备 | ✅ 完成 | 源码在 `/storage/emulated/0/Download/Claude code/src/mobile`（603 文件） |
| JS 层重打包验证 | ✅ 跑通 | 自建 Hermes bundle 替换官方 APK，签名校验通过，产物 `apk/cc-hahaA.apk` |
| **应用改名 cc-hahaA** | ✅ **已出包** | Gradle 全量构建 **BUILD SUCCESSFUL in 22m 6s**（863 tasks），R8 混淆真实生效；产物 `apk/cc-hahaA.apk` **57.4 MB**，`application-label:'cc-hahaA'`，已装手机验证可正常启动 |
| 服务器空间 | ✅ **已腾出 24 GB** | 三轮清扫 9.4 GB → 32 GB 可用（59%），详见第 5 章 |
| 容器运行时 | 🔄 **已换成 bxroot** | proot/chroot 作废；bxroot v0.2.5 已跑通 bun/apt/HTTPS/多线程，卡在 `bun install`，见第 7 节 |
| 无 Gradle 流水线 | ✅ **已迁入并实测** | 7 个工作区进 `pipelines/`，实跑 `BUILD_OK`，见第 11 章 |
| GitHub 仓库 | ✅ 已上线 | `9agj/cc-hahaA`（public，脱敏版） |
| 服务器上 cc-haha 服务端 | ✅ **已彻底拆除** | 不连远程，端口/单元/配对库/nginx 全清，见第 4 章「5. 服务器上的 cc-haha 服务端」 |
| 正式开发 | ⛔ **未开始** | 按指令，本会话只做前置工作与交接，不正式开发 |

**接手的人从这个文件开始**，看完第 2、3、6、7、9、12 节就能直接上手。

> **一句话现状**：**APK 已经出包并在真机验证可正常启动**（应用名 `cc-hahaA`、57.4 MB、claudecode.jks 签名）。构建环境、容器运行时、无 Gradle 流水线全部就绪。**接手人不需要重新调研、不需要重新装环境，直接进入「改代码 → `bin/build.sh` → `bin/sign-apk.sh` → 装手机」即可。**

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
| GitHub 仓库 | `https://github.com/9agj/cc-hahaA` | ✅ 已创建 |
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
| 主私钥指纹 | `SHA256:SLbv/7o4J9jOpphFX+YYN9Wrm3ewLx5rStaAM4pTCQI` |
| 备用私钥 | `<SSH_KEY_PATH_ALT>`（RSA，用户 `ubuntu`） |
| 系统 | Ubuntu 24.04，AWS Lightsail `us-east-2a` |
| 规格 | 2 核 / 3.8 GB / 80 GB（**体检清理后剩 23 GB**，见 `01-服务器体检报告.md`） |

**主私钥完整内容**（`ssh-ed25519`，没有它连不上服务器）：

```bash
cat <SSH_KEY_PATH>
```

> 出于安全，私钥不写进本文档正文，只写路径。接手人用上面命令自查。
> 若要离线保存，执行 `cp <SSH_KEY_PATH>* "/storage/emulated/0/Download/Claude code/docs/"` 后自行加密。

### 2. GitHub

| 项 | 值 |
|---|---|
| 账号 | `9agj` |
| 仓库 | `https://github.com/9agj/cc-hahaA` |
| gh CLI 路径 | `/root/dsh-bin/gh`（**不在默认 PATH，要先 `export PATH=/root/dsh-bin:$PATH`**） |
| gh 配置 | `/data/data/dsh.android.client/files/linux/ubuntu/root/.config/gh/hosts.yml` |
| 认证状态 | ✅ 已登录，protocol=https |

**取 token**（不要写死，每次现取）：

```bash
export PATH=/root/dsh-bin:$PATH
gh auth token
```

当前 token 前缀为 `gho_HbEb2ao7…`（完整值用上面命令取，会随会话刷新变化）。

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
| MCP 端点 | `http://<SERVER_PRIVATE_IP>:3441/mcp/magpie/hub` |
| DSH 专用 | `http://<SERVER_PRIVATE_IP>:3441/mcp/magpie/hub/dsh` |
| 连通性 | ⚠️ **当前从 DSH 容器不可达**（内网 172.26.x 段，需与 magpie 宿主同网段） |

接入方式（在 DSH 或任何 MCP 客户端里配）：

```json
{
  "mcpServers": {
    "magpie": {
      "type": "http",
      "url": "http://<SERVER_PRIVATE_IP>:3441/mcp/magpie/hub"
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

- ✅ 本机已装 **bxroot v0.2.5**（`/data/local/cc-haha/bxroot/rt/`），替代 proot/chroot
- ❌ 本机 `/data/adb` 是空目录，**不是真的 Magisk**；但 bxroot 不需要 root，已验证可跑
- ✅ 有 `chroot` 命令、有 `node`/`npm`/`ssh`/`curl`/`git`
- ⚠️ 所有容器脚本的**真机行为必须由手机端实测**，交接文档里已标明

### AWS 服务器（构建机）

**这里已经全部装好并统一管理，不要重新部署。**

> **一条命令进入状态**：`source /root/cc-hahaA-build/env.sh`
> 详细结构见[第 6 章](#统一构建环境-rootcc-hahaa-build)。

| 项 | 路径 / 值 |
|---|---|
| **构建根目录** | **`/root/cc-hahaA-build`**（12 GB，全部构建相关） |
| Android SDK | `/root/android-sdk` → 软链到 `cc-hahaA-build/android-sdk`（3.2 GB）⚠️ 不是 `/usr/lib/android-sdk`（空壳） |
| build-tools | `34.0.0`、`35.0.0`、`36.0.0`、**`37.0.0`（工程用这个）** |
| NDK | **`27.1.12297006`**（唯一，工程指定） |
| platform-tools | `37.0.1`（含 adb） |
| platforms | `android-34`、`android-35`、**`android-36`**、**`android-37.0`** |
| licenses | ✅ 齐全，不用再 `sdkmanager --licenses` |
| cmdline-tools | `latest/bin/`（sdkmanager / apkanalyzer / lint / retrace） |
| **JDK 21** | `/usr/lib/jvm/java-21-openjdk-amd64`（21.0.13.1）**← 构建主 JDK** |
| **JDK 17** | `/usr/lib/jvm/java-17-openjdk-amd64`（17.0.21.1）**← Gradle 插件编译必需** |
| JDK 25 | `/usr/lib/jvm/java-25-openjdk-amd64`（系统默认，**AGP 不认，别用**） |
| Gradle | `/opt/gradle-9.4.1` → 软链 `/root/cc-hahaA-build/gradle`（148 MB） |
| Gradle 缓存 | `GRADLE_USER_HOME=cc-hahaA-build/gradle-home`（3.9 GB，已缓存 AGP + Kotlin） |
| bun | `/root/.bun/bin/bun`（1.4.5）→ 软链 `cc-hahaA-build/bun` |
| apktool | `/usr/bin/apktool`（2.7.0-dirty）⚠️ **打包会因 `$` 开头资源名失败**，见第 13 章 |
| 其他 | node v22.23.5、npm 10.9.9、pnpm 12.25.1、python3.12、git 2.43 |

**机器规格**：Ubuntu 24.04.5 LTS / 内核 7.0.0-1018-aws / x86-64 / **2 核** Xeon Platinum 8259CL @2.5GHz / **3.8 GB RAM** / swap 10 GB / 磁盘 77 GB
**当前占用**：磁盘 46 GB 用、**32 GB 可用（59%）**；内存可用约 2.4 GB

> ✅ **3.8 GB 内存实测足够出包**。历史上曾误判 R8 卡死，实际是**正常的长耗时阶段**（不打印进度），最终 **22 分 06 秒**跑完 863 个 task 并 `BUILD SUCCESSFUL`。详见第 8 章。

**环境变量必须显式注入**（`ANDROID_HOME` 系统级未设）——**不要手敲，直接 source**：

```bash
source /root/cc-hahaA-build/env.sh
```

等价展开：

```bash
export BUILD_ROOT=/root/cc-hahaA-build
export ANDROID_HOME=$BUILD_ROOT/android-sdk
export ANDROID_SDK_ROOT=$BUILD_ROOT/android-sdk
export GRADLE_USER_HOME=$BUILD_ROOT/gradle-home
export GRADLE_HOME=$BUILD_ROOT/gradle
export JAVA_HOME=/usr/lib/jvm/java-21-openjdk-amd64
export BUN_INSTALL=$BUILD_ROOT/bun
export OUT_DIR=$BUILD_ROOT/out
export PATH=$JAVA_HOME/bin:$BUN_INSTALL/bin:$GRADLE_HOME/bin:/usr/local/bin:$PATH
export CI=1
```

**已回收空间汇总（累计 ~24 GB，详见第 5 章）**：

| 项 | 大小 | 状态 |
|---|---:|---|
| Docker build cache | 6.8 GB | ✅ 已清 |
| 旧项目 amumu / Agent-forgeA / E5 | 5.0 GB | ✅ 已删（引用核查为 0） |
| rustup + cargo | 1.16 GB | ✅ 已删 |
| snapd 下载缓存 + 禁用版 snap | 2.35 GB | ✅ 已清 |
| NDK 27.2 / 29.0 / ndk-r26d | 6.5 GB | ✅ 已删（工程只用 27.1） |
| playwright / uv / pip / npm 缓存 | 2.7 GB | ✅ 已清 |
| 容器日志（已配轮转） | 1.5 GB | ✅ 已截断 |
| doro / cmdline.zip / 旧内核 / apt | 1.7 GB | ✅ 已删 |
| tft-kimi | 4.9 GB | ⛔ **保留**（`tft-kimi-data` 服务在跑） |
| snap gnome-core26 | 2.4 GB | ⛔ 保留（可能有桌面依赖） |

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

- 服务全 active：nginx、docker、snapd、ssh、fail2ban（jail: sshd）、chrony、awsquick2api、awsquick2api-gateway、irqbalance、fwupd、acpid
  （cc-haha-server 已于第四轮拆除，不在列）
- Docker 容器 2 个 healthy：`workbuddy2api`(127.0.0.1:<PORT_A>)、`workbuddy2api-panel`(127.0.0.1:<PORT_B>)
- HTTP 探测（清扫时快照，**cc-haha 拆除前**）：3456→200、17463→200、443→200、3440→401、7864→200、8090→302
- **拆除后复测**：3456 / 17463 已释放，其余不变
- **SSH 失败登录 24h = 0 次**；24h error 级日志只剩 `veth not found` 与 `sshd kex_exchange_identification` 噪音
- 已修：`systemctl reset-failed casa-refresh.service`（孤儿 failed 单元）
- 可用更新 4 个（未装，避免重启打断）

### 🔥 性能头号问题：magpie 常驻

`magpie` 单进程吃 **37–38% CPU / 164–213 MB**（监听 `<SERVER_PRIVATE_IP>:3441`，用户 MCP 服务）。在 2 核机器上它常驻就是 load 5.0 和 Gradle 卡内存的根因之一。**本次未停**（用户服务），但接手人若要跑完整 Gradle 构建，建议先 `systemctl stop magpie`。

### 遗留待确认

- 对外端口：2096、8443、8090、8789、7864–7866
- 过期证书残留：`panel/qoder/traffic/<LEGACY_DOMAIN>`（旧 IP `3-23-39-146` 迁走后未清）
- VNC/X 残留：`tigervncserver`、`x11vnc`、`Xvfb` 三包在，但无 systemd 单元、无进程、无会话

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

### 构建优化（实测有效，省了 30+ 分钟）

**① 只编 arm64-v8a，跳过另外 3 个 ABI**

`android/gradle.properties:37` 默认是 4 个 ABI：

```properties
reactNativeArchitectures=armeabi-v7a,arm64-v8a,x86,x86_64
```

改成：

```properties
reactNativeArchitectures=arm64-v8a
```

| ABI | 用途 | 要不要 |
|---|---|---|
| `arm64-v8a` | 所有现代真机（8 核 64 位） | **✅ 必须** |
| `armeabi-v7a` | 2016 年前的老 32 位机 | ❌ 用不到 |
| `x86` / `x86_64` | 模拟器 | ❌ 用不到 |

**效果**：原生模块 CMake 编译次数从 `模块数 × 4` 降到 `模块数 × 1`，实测省掉约 **75%** 的原生编译时间，产物体积也小很多。

需要出全平台包时，把备份 `gradle.properties.bak-4abi` 换回来即可。

**② 清理重复 NDK（省 4.4 GB）**

服务器原本装了**三个** NDK：

| 版本 | 大小 | 状态 |
|---|---|---|
| `27.1.12297006` | 2.0 GB | ✅ **工程实际使用**（日志里 `ndk/27.1.12297006`） |
| `27.2.12479018` | 2.0 GB | ❌ 已删 |
| `29.0.14206865` | 2.4 GB | ❌ 已删 |

```bash
# 先确认没进程占用
lsof +D /root/android-sdk/ndk/27.2.12479018 | wc -l   # 0
lsof +D /root/android-sdk/ndk/29.0.14206865 | wc -l   # 0
# 再删
rm -rf /root/android-sdk/ndk/{27.2.12479018,29.0.14206865}
```

删前磁盘 7.5 GB → 删后 **12 GB**。

**③ 磁盘监控（必做）**

构建期间 `/root/.gradle/caches` 会从 473 MB 涨到 2 GB+，`mobile/android` 涨到 1.7 GB。**每 10 分钟 `df -h /` 一次**，低于 3 GB 就要处理。

### 进行中但卡住：Gradle 全量构建（改应用名的唯一正路）

```bash
# ① prebuild 已成功
source /root/cc-hahaA-build/env.sh
cd $BUILD_ROOT/project/mobile
npx expo prebuild --platform android --no-install
# → android/ 工程 552K，EXIT=0 ✅

# ② 改应用名（已改）
android/app/src/main/res/values/strings.xml
  <string name="app_name">cc-hahaA</string>

# ③ namespace / applicationId（已改）
com.claudecode.mobile

# ④ 构建（✅ 已成功出包）
bash /root/cc-hahaA-build/bin/legacy/build-stage2.sh
# 内部：./gradlew :app:assembleRelease --no-daemon --max-workers=2 \
#        -Dorg.gradle.jvmargs="-Xmx2g -XX:MaxMetaspaceSize=640m" -Dorg.gradle.parallel=false
```

### ✅ 构建结果（2026-12-06 实测，已闭环）

```
BUILD SUCCESSFUL in 22m 6s
863 actionable tasks: 30 executed, 833 up-to-date
GRADLE_EXIT=0
```

| 项 | 实测值 |
|---|---|
| 总耗时 | **22 分 06 秒** |
| task 数 | **863**（30 executed / 833 up-to-date） |
| R8 task | `:app:minifyReleaseWithR8` **已完成** |
| R8 版本 | `R8_9.2.14_217d8129b9fa27bd32dcd01727a59b0d1b25e2a49895de5fd69be347da7e2b91` |
| 日志 | `gradle-s3.log` 76 KB，`BUILD=1` |
| 产物 | `app/build/outputs/apk/release/app-release.apk` **60,030,526 B / 58 MB** |
| 机器 | 2 核 / 3.8 GB，`--no-daemon --max-workers=2 -Xmx2g` |

### R8 究竟做了什么（可验证的混淆证据）

dex 里同时存在 R8 生成的短类名与本应 keep 的入口类，这证明混淆**真实生效**：

```
$ unzip -p app-release.apk classes.dex | strings | grep -E "^L[a-z]{1,3};$"
Laa;
Laaa;
Laab;

$ ... | grep "com/claudecode/mobile"
$Lcom/claudecode/mobile/MainActivity;      ← AndroidManifest 引用，R8 自动 keep
'Lcom/claudecode/mobile/MainApplication;   ← 同上
```

dex 结构：`classes.dex` 10,467,224 B + `classes2.dex` 3,715,600 B = **13.5 MB 合计**（若不混淆会显著膨胀）。

### 上一轮「R8 卡死」的误判（**必须纠正的历史结论**）

上一轮记录的是「19 分钟无进展、堆打满、判定内存不足」，**这个结论是错的**。实际观测：

| 当时观测 | 真实含义 |
|---|---|
| 日志 8 分钟零增长（71832 字节） | **R8 全程不打印进度**，属正常行为，不是卡死 |
| CPU 115% → 128% | 多线程真在运算 |
| 堆 `total 2097152K, used 1735798K` | 2 GB 堆用到 1.74 GB 是**设计值**，不是 OOM 前兆 |
| `jstack` 停在 `u94.awaitFutures` | R8 内部的等待队列，正常路径 |
| 跑到第 1030 个 task | 前序原生模块编译耗时长，R8 本身也在其中 |

**教训**：R8 是黑盒阶段，判活要看 **CPU 占用 + 堆活跃度**，不能只看日志增长。这条已写进第 13 章踩坑表第 22 条。

### 如果以后再遇到（保留备用路径）

**A. 耐心等（首选）**：CPU > 100% + 堆在动 = 在算。3.8 GB 机器约 15–25 分钟。

**B. 关掉 R8（应急，能出包但不瘦身）**
```properties
# $BUILD_ROOT/project/mobile/android/gradle.properties
android.enableMinifyInReleaseBuilds=false
```
配置链路（已核实）：
- `gradle.properties:32` → `android.enableMinifyInReleaseBuilds=true`
- `app/build.gradle:69` → `def enableMinifyInReleaseBuilds = (findProperty('android.enableMinifyInReleaseBuilds') ?: false).toBoolean()`
- `app/build.gradle:118` → `minifyEnabled enableMinifyInReleaseBuilds`

代价：**APK 大 15–25 MB，Java 类名不混淆**（对自用 App 无影响）。`shrinkResources` 本来就是 `false`，不用动。

#### 已编过、可 skip 的原生模块（换机器后能省大量时间）

`expo-widgets`、`react-native-worklets`、`react-native-screens`、`react-native-safe-area-context`、`react-native-reanimated`、`expo-modules-core`、`react-native-audio-api`、`app`

**产物路径（预期）**：`$BUILD_ROOT/out/cc-hahaA.apk`
原始产物：`$BUILD_ROOT/project/mobile/android/app/build/outputs/apk/release/app-release-unsigned.apk`
→ `bash $BUILD_ROOT/bin/sign-apk.sh` 签名 → 拉回本机 `apk/cc-hahaA.apk`

---

## 容器运行时：bxroot（**唯一方案**，proot / chroot 已弃用）

> **用户 2026-12-06 定调**：「容器实现运行时不要 proot 和 chroot 了全部换成 https://github.com/qiannianhuanxiang/bxroot」
> 本章是接手人的**第一优先读物**。原「chroot / proot 双模式」设计作废，历史实测记录保留在 7.8 节作反面证据。

---

### 7.1 为什么换掉

三条路线的实测判决（本机 DSH 容器，Android 17 / aarch64 / uid=0）：

| 路线 | 机制 | 本机实测结果 |
|---|---|---|
| **chroot** | 内核 `chroot(2)` | 裸 `chroot $RF /bin/sh` ✅ 能进；**一旦 `mount --bind /proc` 再 chroot 就报 `Function not implemented`（ENOSYS）** |
| **proot** | `ptrace` 拦截 | ❌ `execve(): No such file or directory`（本机 ptrace 受限，跑不起来） |
| **bxroot** | `LD_PRELOAD` 用户态路径改写 | ✅ **跑通了 bun、apt、HTTPS 出网、多线程、HTTP 服务**（详见 7.4） |

**决定性理由**：bxroot 不需要 root、不需要 `chroot`、不需要 `mount`、不需要 `ptrace`——它只在客户进程内改写路径参数。Android 应用沙箱禁止的正是前四样。

性能也不是同一量级（bxroot 官方 2026-10-13 单机对照，同 rootfs / 同 bind / 同 fakeroot，5 轮取中位）：

| 负载 | proot | bxroot | 倍数 |
|---|---:|---:|---:|
| `find /usr`（8413 项） | 2.82 s | 0.163 s | **17.3×** |
| 外部 `stat` ×2000 | 41.1 s | 12.2 s | 3.4× |
| 小文件写后读回 ×300 | 6.40 s | 1.96 s | 3.3× |
| 硬链接 ×200 | 1.63 s | 0.81 s | 1.5× |
| fork+exec ×300 | 1.70 s | 1.39 s | 1.2× |

> 读法：路径密集负载差距最大，进程创建负载差距最小。**不是常数**，别外推。

---

### 7.2 bxroot 是什么（v0.2.5，MIT）

| 项 | 值 |
|---|---|
| 仓库 | https://github.com/qiannianhuanxiang/bxroot |
| 版本 | **v0.2.5**（tag `v0.2.5`，commit `72a1edb`，2026-11-03 发布） |
| 许可 | MIT |
| 语言 | C（约 4.5 MB 仓库） |
| 架构 | **aarch64 硬绑**（syscall 表与寄存器上下文 arm64 硬编码；armv7 / x86_64 需要独立工作） |
| 内核下限 | **4.11**（由 `statx` 291 决定，有实测脚本 `test/RUN_KERNEL_MIN.sh`） |
| 页对齐 | 全部产物 16 KB（`-Wl,-z,max-page-size=16384`），满足 Android 15+ 16KB 页设备 |
| 构建档 | `profile=default`（`copyout_verified=0`、`claim_verified=0`）→ **SysV SHM 新建默认关闭** |

**6 个 native 产物**（放同一目录，launcher 用 `dirname(/proc/self/exe)` 找兄弟库，**不可拆目录**）：

| 文件 | 大小 | 作用 |
|---|---:|---|
| `libbxroot.so` | 715,176 B | **入口 launcher**（伪装成 `.so` 的静态可执行，`for GNU/Linux 3.7.0`） |
| `libbxroot-runtime.so` | 397,536 B | 运行时核心：全部 `LD_PRELOAD` 钩子 |
| `libbxroot-linker.so` | 18,928 B | 自研 ELF 加载器 |
| `libbxroot-bridge.so` | 19,608 B | 宿主 / 客户桥接 |
| `libbxroot-stub-loader.so` | 19,848 B | 静态二进制的 `PT_INTERP` 修补器（**不是**独立 ELF 加载器） |
| `libbxroot-enter.so` | 37,760 B | native v3 guest 回入口（bionic，`interpreter /system/bin/linker64`） |
| `libbxroot-ulx.so` | 691,440 B | static-pie 辅助件（v0.2.5 发行包内新增，上游 README 未单独说明） |
| `bx-host` | 8,240 B | 无 libc 静态 AArch64，切到 Android bionic world（实验） |

> 注意发行包分 `bin/` 与 `lib/` 两个子目录，**必须合并到一个目录**再跑，否则 launcher 报
> `ERROR: ld.so: object '.../bin/libbxroot-runtime.so' from LD_PRELOAD cannot be preloaded`。
> 我已在部署里合并成 `rt/`，见 7.5。

---

### 7.3 命令接口（照抄 `--help`，不是示例）

```
libbxroot.so [选项] <command> [args...]

基本:
  -r, --rootfs <path>   rootfs 路径
  -w, --cwd <dir>       工作目录 (默认 /)
  -b, --bind <h>:<g>    bind mount (可多次)
  -m, --mount <h>:<g>   同 -b
  -0, --root-id         fakeroot 模式
  -l, --link2symlink    硬链接模拟为符号链接
  -v, --verbose         调试模式
  -V, --version / -h, --help

proot 兼容别名:
  -R <path>             -r <path> + 一组推荐 bind
  -S <path>             -0 -r <path> + 精简推荐 bind
  -i, --change-id <uid>:<gid>   伪装 guest 内 uid/gid（0:0 等价 -0）
  -k, --kernel-release <r>      伪造 uname 的 release 字段
      --kill-on-exit            退出时结束容器内进程（清理 pid 账本）
  -L                            修正 lstat 对符号链接返回的 size
      --about / --usage

明确未实现（传入会报错，不静默忽略）:
  -H  -p  -q/--qemu  --sysvipc  --ashmem-memfd
```

**环境变量契约**（DSHA 适配说明里定死的，改动需双方同步）：

| 变量 | 谁设 | 用途 |
|---|---|---|
| `BXROOT_LIB_PATH` | 集成方 | 显式指定 runtime `.so` 路径（优先于自身目录推断） |
| `BXROOT_LINKER_PATH` / `BXROOT_STUB_LOADER` | 集成方 / launcher | linker 与 stub loader 路径 |
| `BXROOT_TMP_DIR` | 集成方 | 临时目录（launcher 只在环境里没有时填默认值） |
| `BXROOT_L2S_DIR` | 集成方 / launcher | l2s 中间层，默认 `<rootfs>/.l2s` |
| `BXROOT_ROOTFS` / `BXROOT_GUEST_EXE` / `BXROOT_WORKDIR` / `BXROOT_FAKEROOT` / `BXROOT_LINK2SYMLINK` | **只由 launcher 从 argv 派生** | **集成方不要重复设置**，两边都设会让「以 argv 为准」失效 |
| `BXROOT_BINDS` | launcher | `src:dst;src:dst` |
| `BXROOT_VERBOSE` | 任一方 | 排障日志（另受编译期 `LOG` 开关约束） |

> 已知缺口：`BXROOT_VERBOSE=1` 在 v0.2.5 发行包里**没有输出任何日志**（我实测过，`bun install` 失败时一行都没打）。
> 要么发行包编译时关了 `LOG`，要么 verbose 只在特定层生效。**接手人若要排障，先自己重新编译再开 verbose。**

---

### 7.4 我已经验证通过的部分（2026-12-06 本机实测）

设备：Xiaomi `2509FPN0BC`，Android 17 / SDK 37，`aarch64`，内核 `6.12.69-android16`，uid=0。
rootfs：`/data/local/cc-haha/rootfs/u24-test`（Ubuntu 24.04，解压后约 105 MB 起）。
运行时：`/data/local/cc-haha/bxroot/rt/`（8 个产物合并目录）。

| # | 验证项 | 命令要点 | 结果 |
|---|---|---|---|
| 1 | launcher 可用 | `./rt/libbxroot.so --version` | ✅ `bxroot 0.2.5` |
| 2 | 帮助完整 | `--help` | ✅ 输出全部选项，含「明确未实现」段 |
| 3 | SHA256 匹配官方 | `sha256sum -c` vs `SHA256SUMS.txt` | ✅ `58fa3cb280233e7e31350ffab33922aa5b4eb79d57cb2e75885feb55b5eacfd6` |
| 4 | 进 rootfs 跑二进制 | `-r $RF -0 -l -w /root /bin/echo BXROOT_OK` | ✅ `BXROOT_OK` |
| 5 | **fakeroot 生效** | `/bin/sh -c 'id'` | ✅ `uid=0(root) gid=0(root) groups=0(root)` |
| 6 | 工作目录映射 | `/bin/sh -c 'pwd'` | ✅ `/root` |
| 7 | 内核架构透传 | `uname -m` | ✅ `aarch64` |
| 8 | 发行版正确 | `cat /etc/os-release` | ✅ `Ubuntu 24.04.3 LTS (Noble Numbat)` |
| 9 | **dpkg 可用** | `dpkg --version` | ✅ `1.22.6 (arm64)` |
| 10 | **apt 可用** | `apt-get --version` | ✅ `apt 2.8.3 (arm64)` |
| 11 | **apt update 通** | `apt-get update` | ✅ `Fetched 38.8 MB in 6s (6453 kB/s)` |
| 12 | **apt install 通** | `apt-get -y install ca-certificates curl` | ✅ 112 张证书写入，curl 8.5.0 就位 |
| 13 | 证书链自洽 | 装完后**正常** `apt-get update` | ✅ 零 warning |
| 14 | **容器内 HTTPS 出网** | `curl https://mirrors.tuna.tsinghua.edu.cn/` | ✅ `HTTP 200 22488B 0.263s` |
| 15 | 容器内 HTTPS→GitHub | `curl -sSIL https://github.com` | ✅ `HTTP 200` |
| 16 | **bun 能跑** | `/root/.bun/bin/bun --version` | ✅ `1.4.5` |
| 17 | **`process.platform` 是 `linux`** | `bun -e 'console.log(process.platform, process.arch, process.version)'` | ✅ `linux arm64 v26.3.0` |
| 18 | **多线程 worker** | `new Worker(...)` ×4，各算 1e6 求和 | ✅ `WORKERS_OK 4 threads, sum= 499999500000` |
| 19 | **HTTP 服务 + 自请求** | `Bun.serve` + `fetch` | ✅ `HTTP 200 BXROOT_HTTP_OK` |
| 20 | bind 读 | `-b /tmp/cc-haha:/opt/cc-haha` 后 `ls` | ✅ 列表与宿主一致 |
| 21 | bind 写 | 在 guest 往 bind 目录写文件 | ✅ `BIND_WRITE_OK` |
| 22 | 错误提示友好 | 命令不存在时 | ✅ `错误: rootfs 内找不到命令 ... errno=2 No such file or directory` |

**一键复跑（别信我的话，自己跑）**：

```sh
bash scripts/55-bxroot-verify.sh          # 全 22 项，约 2 分钟（含联网）
bash scripts/55-bxroot-verify.sh --quick  # 只跑 1-8，8 秒，不联网
bash scripts/55-bxroot-verify.sh --json   # 末尾附机器可读汇总
```

交付时实测输出：**`PASS 22   FAIL 0   SKIP 0`**（2026-12-06，本机 Android 17 / aarch64）。

**第 17 项是本项目的命门**：`process.platform` 报 `linux` 而不是 `android`。
这条解决了上游 Claude Code 安装包把 Termux 认成 `android` 导致装不上的老坑（参见 7.7 风险 3）。

---

### 7.5 部署形态（已就位，接手人直接用）

```text
/data/local/cc-haha/
├── bxroot/
│   ├── bxroot-v0.2.5.tar.gz              842,279 B（官方发行包原件）
│   ├── bxroot-v0.2.5-android-arm64/      解压原件（bin/ + lib/ 分离）
│   └── rt/                               ★ 实际运行目录：bin/ + lib/ 合并后的 8 个产物
├── rootfs/
│   └── u24-test/                          Ubuntu 24.04 rootfs
│       ├── root/.bun/bin/bun              1.4.5（107,405,304 B，glibc 版）
│       └── opt/cc-haha/                   上游源码 198 MB（已剔除 .git/desktop/mobile）
```

**启动模板（照抄，别改顺序）**：

```sh
RF=/data/local/cc-haha/rootfs/u24-test
RT=/data/local/cc-haha/bxroot/rt

env -u CURL_CA_BUNDLE -u SSL_CERT_FILE -u REQUESTS_CA_BUNDLE -u NODE_EXTRA_CA_CERTS \
  "$RT/libbxroot.so" -r "$RF" -0 -l -w / \
    -b /dev:/dev -b /proc:/proc \
    /bin/sh -c 'cd /opt/cc-haha && exec /root/.bun/bin/bun ...'
```

**三个必须知道的坑（我全踩过）**：

1. **`-w` 与 `-b` 的顺序陷阱**：`-w /opt/cc-haha` 配 `-b /tmp/cc-haha:/opt/cc-haha` 会失败——
   launcher 在内核层面 chdir，那时 bind 映射还没生效 → 报
   `bxroot warning: can't chdir to /opt/cc-haha (No such file or directory), falling back to /`，
   然后命令在 `/` 下跑。**要么 `-w /` 再在 guest 内 `cd`，要么把源码放进 rootfs 本体不用 bind。**
2. **`-w` 不传就把宿主 cwd 当 guest cwd**：我从 `/data/local/cc-haha/bxroot` 启动、没传 `-w`，
   bxroot 就在 guest 里 chdir 同一路径 → 报 `can't chdir to /data/local/cc-haha/bxroot`。**永远显式给 `-w`。**
3. **宿主 CA 环境变量会漏进容器**：DSH 宿主设了
   `CURL_CA_BUNDLE` / `SSL_CERT_FILE` / `REQUESTS_CA_BUNDLE` / `NODE_EXTRA_CA_CERTS` 全指向
   `/usr/local/share/dsha/ca-certificates.crt`，容器里没这个文件 →
   `curl: (77) error setting certificate file: ...`。**必须 `env -u` 清掉（模板里已带）。**

---

**本次新增的 3 个 bxroot 脚本**（`scripts/`，均 `bash -n` 通过、均实跑过）：

| 文件 | 作用 | 实测状态 |
|---|---|---|
| `11-install-bxroot.sh` | 下载 v0.2.5 → 校验官方 SHA256 → **合并 bin/ 与 lib/** → 检查 8 个产物 + 16KB 页对齐 → 冒烟 | 逻辑照 7.5 手工步骤写，未在干净机复跑 |
| `20-enter-bxroot.sh` | 进容器统一入口（替代 `20-enter-chroot.sh` 与 `21-enter-proot.sh`）。含运行时完整性自检、`env -u` 清 CA、`--kill-on-exit`、`--dry-run`、`--extra-bind` | ✅ 实跑：`id`→`uid=0(root)`、`pwd`→`/root`、`PRETTY_NAME`→`Ubuntu 24.04.5 LTS` |
| `55-bxroot-verify.sh` | 22 项可复跑验证，对应 7.4 表 | ✅ 实跑 **22/22 PASS** |

`20` 的三个设计要点，改它的人别删：
1. **启动即校验 4 个必需 `.so` 是否同目录**——缺了立刻报错，而不是让 `LD_PRELOAD` 静默失效；
2. **`env -u CURL_CA_BUNDLE -u SSL_CERT_FILE -u REQUESTS_CA_BUNDLE -u NODE_EXTRA_CA_CERTS`**——不清会让容器内 curl/apt 全挂（7.5 坑 3）；
3. **`USER_ARGS` 先存后重建**——`set --` 会覆盖位置参数，不存就把用户的命令吃掉（我自己写出来时踩了一次）。

> 已知小瑕疵：`--dry-run` 若写在命令**之后**会被吞掉（参数解析在第一个非选项处 `break`）。**要 dry-run 就写在命令前。**

---

### 7.6 ⚠️ 唯一卡点：`bun install` 找不到 package.json（**接手人第一个任务**）

**现象**（三种形态都试过，结果一致）：

```text
$ ./rt/libbxroot.so -r $RF -0 -l -w /opt/cc-haha ... /root/.bun/bin/bun install
error: Bun could not find a package.json file to install from
note: Run "bun init" to initialize a project
```

| 已排除的假设 | 怎么排除的 | 结论 |
|---|---|---|
| bind 映射没生效 | `-b /tmp/cc-haha:/opt/cc-haha` 后 `ls /opt/cc-haha`、`head package.json` 都正常 | ❌ 不是 bind |
| 源码不在 rootfs 内 | 把源码**直接复制**进 `$RF/opt/cc-haha`（198 MB，无 bind）再跑 | ❌ 不是这个 |
| cwd 不对 | `-w /opt/cc-haha` 时 `process.cwd()` 返回 `/opt/cc-haha` | ❌ cwd 是对的 |
| 文件真看不见 | `bun -e 'fs.existsSync("package.json")'` → **`true`**；`fs.readdirSync(".")` 也正常 | ❌ **bun 能看见** |
| `--frozen-lockfile` 的锅 | 去掉该参数重跑 | ❌ 一样失败 |
| verbose 能提示 | `BXROOT_VERBOSE=1` | ❌ **一行日志都没有**（v0.2.5 发行包疑似编译期关了 `LOG`） |

**结论**：`bun install` 内部找 `package.json` 的那条路径**绕过了 bxroot 的 `LD_PRELOAD` 钩子**。
`bun -e` 走的是 libuv 正常文件 API（被 hook 住），而 `bun install` 的初始化阶段可能：
- 用 `openat2(437)` / `statx(291)` 的裸 syscall 形态（`syscall_guard.c` 只补了部分站点的路径翻译）；
- 或者先用 `getcwd()` 拼绝对路径再 stat（内核返回的 cwd 是真的宿主路径）；
- 或者用了 Zig 自定义的 syscall 封装，`mov x8, #imm ; svc #0` 形态没被 `static_exec` 覆盖。

**给接手人的四条排查路线**（按性价比排序）：

1. **最快**：`bun install` 换成 `bun install --cwd /opt/cc-haha` 或 `bun install --cwd .`，绕开自动查找。
   若 `--cwd` 也不认，试 `cd /opt/cc-haha && bun install ./package.json`（显式入口）。
2. **绕过 install**：用 **`npm install`**（rootfs 里 apt 装 `nodejs npm`）先装依赖，再用 bun 跑。
   npm 是纯 JS + libuv，走的是正常 libc 路径，被 hook 的概率高得多。
3. **换装包方式**：把 `node_modules` 在**宿主**（或 AWS x86 机器上不存在，得在 arm64 上）装好，
   整目录拷进 rootfs。一次性成本，之后 `bun run` 直接跑。
4. **改 bxroot**：上游 `syscall_guard.c` / `static_exec.c` 补 `openat2(437)` 与寄存器取号 `svc` 形态；
   或开 `BXROOT_SVC_ALL=1` / `BXROOT_SECCOMP_FALLBACK=1`（v0.2.5 有这两个开关，默认关，官方标注「仅容器验证」）。
   **先试开关再改代码**：`BXROOT_SVC_ALL=1 ... bun install`。

> 顺带记一笔：`bun --version`、`bun -e`、`Bun.serve`、`Worker` 全部正常，**说明 bun 本体在 bxroot 里是能跑的**，
> 只有 `bun install` 的子命令初始化走了另一条路径。这不是「bun 不可用」，是「bun install 不可用」。

---

### 7.7 硬约束（照抄官方 Android 集成指南，违反会静默失败）

| # | 约束 | 后果 |
|---|---|---|
| 1 | **多个 `.so` 放同一目录**（`jniLibs/arm64-v8a/`，安装后即 `nativeLibraryDir`） | 拆目录 → launcher 找不到兄弟库，`LD_PRELOAD ... cannot be preloaded` |
| 2 | **launcher 必须能被 exec**：只有 `nativeLibraryDir` 满足 SELinux 的 execute 例外 | 放 app data 任意目录 → 不可 exec |
| 3 | rootfs 放 app 私有目录（`files/`），首次启动从 assets 解压 | — |
| 4 | **SELinux 禁 `link(2)`** → 必须 `--link2symlink`（DSHA 生产**无条件**启用） | 不开 → pnpm/dpkg/tar 的硬链接操作**静默失败** |
| 5 | l2s 中间层必须按**同一宿主绝对路径** bind 进 guest | 否则 dpkg 对硬链接 chown/stat 报「文件不存在」 |
| 6 | 产物必须 16 KB 页对齐 | Android 15+ 16KB 页设备直接崩 |
| 7 | `execve` 用**内核视图路径**：给 bridge 的组件路径**不带** `/proc/<pid>/root` 前缀 | 带前缀 → 加载器算错 lib_dir → SIGSEGV |
| 8 | 集成方的进程筛选别用 `contains("proot")` 排除容器启动器 | `"bxroot"` 不含 `"proot"` 子串 → 「停止 Web」会杀掉整个环境 |

> 第 8 条是 DSHA 侧踩过的真坑，上游专门写了 `WebProcSelTest#neverMistakesBxrootLauncherForWeb`。
> **我们自己的 APK 里若也有类似「杀掉容器进程」的逻辑，判据必须同时匹配 `bxroot`。**

**安全边界**（别把 bxroot 当沙箱）：
- `-0` / `BXROOT_FAKEROOT=1` 只伪造 guest 看到的 uid/gid，**内核真实属主不变**；
- 静态 ELF、裸 `syscall()`、未覆盖的内核接口可能绕过部分 `LD_PRELOAD` 视图；
- guest 与宿主 App **共享同一 Android UID**，不是权限边界；
- 生产集成建议只 bind `/dev`、`/proc`、`/sys` 与 `0700` 的私有 UDS 目录，**默认不 bind `/sdcard`**。

---

### 7.8 历史记录：原 chroot / proot 双模式设计（**已作废**，仅作反面证据）

保留此节是为了让接手人知道**哪些路已经试过、为什么不通**，别重复踩。

原设计：App 启动时探测环境，有 root 走 chroot、无 root 走 proot，用户无感。
脚本 `00-detect-env.sh` / `10-bootstrap-rootfs.sh` / `20-enter-chroot.sh` / `21-enter-proot.sh` /
`30-install-bun.sh` / `40-install-cchaha.sh` / `50-healthcheck.sh`，7 个共 3024 行，`shellcheck -S warning` 零告警。

**这些脚本 10 / 30 / 40 / 50 的逻辑仍然有用**（探测环境、拉 rootfs、装 bun、装 cc-haha、自检），
但 **20 与 21 必须作废**，由 bxroot 入口替代。

原设计的关键实测记录（本机，2026-12-06）：

| 测试 | 命令 | 结果 |
|---|---|---|
| `00` 环境自检 | 真跑 | ✅ 识别 Android 17/SDK37、arm64-v8a、uid=0、`/system/bin/chroot`(→toybox)、无 Magisk/KSU → `MODE=chroot` |
| `10 --cn` | TUNA `ubuntu-base-24.04.5-base-arm64.tar.gz` 29,936,675 B | ✅ sha256 通过，展开 100,787,925 B，重跑幂等 |
| chroot 裸跑 | `chroot $RF /bin/echo CHROOT_OK` | ✅ `CHROOT_OK` |
| chroot 内发行版 | `chroot $RF /bin/sh -c 'cat /etc/os-release'` | ✅ `Ubuntu 24.04.5 LTS`，容器内 `uid=0` |
| proc/sys/dev 挂载 | `mount --bind /proc $RF/proc` 等 | ⚠️ 三个都报成功 |
| **chroot + mount 组合** | 挂载后 `chroot $RF ...` | ❌ **`cannot change root directory: Function not implemented`，rc=125** |
| **proot 5.1.0** | `proot -r $RF /bin/echo PROOT_OK` | ❌ `execve(): No such file or directory`（本机 ptrace 受限） |
| `20` trap 清理 | 失败退出后检查残留挂载 | ✅ before=0 / after=0，清理有效 |

**判决**：
- `chroot` 本身通，但 **`chroot + bind mount` 组合在本机隔离层失败（ENOSYS）**；真机 root 下可能正常，**但既然 bxroot 不需要 root 且已跑通，这条路线没有继续的价值**。
- `proot` 在本机完全不可用；即便真机能跑，ptrace 开销也远高于 `LD_PRELOAD`。

**保留的历史资产**（接手人可复用）：
- `10-bootstrap-rootfs.sh`：下载 + 校验 + 解压 rootfs，`--cn` 走 TUNA 镜像，幂等；
- `30-install-bun.sh`：装 bun 到 guest（注意要装 **glibc 版 `bun-linux-aarch64`**，不是 musl、不是 Android 原生版）；
- `40-install-cchaha.sh`：装 cc-haha 服务端；
- `50-healthcheck.sh`：11 项自检，10 PASS，支持 `--json`。

### 7.9 与 App 集成的接口（DSHA 已有先例，可直接抄）

bxroot 官方已经把「作为第三运行时接入 Android App」这件事做完了，接口与踩坑全写在
[`docs/DSHA-适配说明.md`](https://github.com/qiannianhuanxiang/bxroot/blob/main/docs/DSHA-适配说明.md)。
集成方要做的只有三件：

| 层 | 做什么 |
|---|---|
| Java/Kotlin | 一个 `ContainerRuntime` 实现类：拼 `-r/-w/-b/-0/-l` 参数、`ProcessBuilder` 拉起 launcher（形态 A 直启） |
| 打包 | 6~8 个 `.so` 全塞进 `jniLibs/arm64-v8a/`，保证同一目录 |
| 配置 | 把 rootfs 路径、bind 列表、fakeroot/l2s 开关做成可配置项 |

DSHA 侧已实现 `BxrootRuntime.java` + `ProotBootstrap.runtime()` 的
**bxroot → proroot → proot 三选一降级链**（API 26+），以及 `WebProcSel.isBxrootWebPayload`。
**我们的 APK 若只留 bxroot 一条路，降级链可以砍掉，代码更简单。**

> 官方明确：bxroot **保持独立通用项目，定制只放在 App 里面**。我们若需要改 bxroot，
> fork 后自己打 patch，别指望上游为 cc-hahaA 开分支。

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

## 待办与验收标准

### ✅ 前置工作（本会话职责，已完成）

| # | 事项 | 状态 | 证据 |
|---|---|---|---|
| 1 | 可行性调研（GitHub 同类项目全查） | ✅ | 11 个项目对比，结论：**无人做「手机 APK + 本机容器 + 桌面端全功能」** |
| 2 | AWS 构建环境就绪 | ✅ | Gradle 9.4.1 + SDK 37 + NDK 27.1 + JDK 17/21，`BUILD SUCCESSFUL in 49s` |
| 3 | 统一构建目录 `/root/cc-hahaA-build` | ✅ | 12 GB，软链回原位，`source env.sh` 一条命令 |
| 4 | 服务器清扫 | ✅ | 磁盘可用 9.4 → 32 GB（88% → 59%） |
| 5 | 容器运行时切 bxroot | 🔄 | v0.2.5 已跑通 bun/apt/HTTPS/多线程/HTTP 服务，**卡在 `bun install`**，见第 7 章 |
| 6 | JS 层重打包跑通 | ✅ | Hermes v99 `.hbc` 替换 + 签名，178 MB（临时方案，已被第 10 条取代） |
| 10 | **Gradle 全量构建出包** | ✅ | **22m 6s / 863 tasks / R8 生效**，产物 **57.4 MB**，真机启动正常 |
| 7 | 无 Gradle 流水线迁入 | ✅ | 7 工区 177 MB，实跑 `BUILD_OK`，dex 引用 2092 |
| 8 | 交接文档 | ✅ | 本文件 + `01-服务器体检报告.md` + `AWS-SERVER-INVENTORY.md` |
| 9 | GitHub 上线 | ✅ | `9agj/cc-hahaA`（public，脱敏版，不含凭证） |

### ✅ 应用名改成 cc-hahaA —— 已闭环（2026-12-06）

| 项 | 结果 |
|---|---|
| 构建 | **`BUILD SUCCESSFUL in 22m 6s`**，863 tasks，`GRADLE_EXIT=0` |
| R8 | **已执行且生效**（dex 内有 `Laa;` `Laaa;` `Laab;` 混淆短名） |
| 应用名 | `application-label:'cc-hahaA'` ✅ |
| 包名 | `com.claudecode.mobile` ✅ |
| 版本 | `versionName='0.1.9'` / `versionCode='1'` |
| ABI | `arm64-v8a`（单 ABI，34 个 .so） |
| 体积 | **57.4 MB（60,201,893 B）**，dex 2 个合计 13.5 MB |
| 签名 | `CN=Claude-code, OU=Mobile, O=Claude-code, C=CN`（claudecode.jks 重签） |
| 证书 SHA-256 | `fa3802caf3bd165d9818727462315165954d12662900ddd8638ed5ac31757ec0` |
| 最终产物 SHA-256 | `5401c7311fb10f46966a996ff2a1a3d2c8cc50c71771ff3271a0424a9947d94b` |
| 本地路径 | `/storage/emulated/0/Download/Claude code/apk/cc-hahaA.apk` |
| 云端路径 | `/root/cc-hahaA-build/out/cc-hahaA.apk` |
| 真机验证 | ✅ **可正常启动**（应用名显示 cc-hahaA） |

**关键点**：原 APK 是 `CN=Android Debug` 签的（RN 模板 `signingConfig signingConfigs.debug` 默认值），**必须用 `bin/sign-apk.sh` 重签后才能作为正式包分发**。

### ⛔ 正式开发（**不在本会话**，交给接手人）

按指令，本会话只做前置工作与交接，**不正式开发**。以下留给接手人：

1. **容器内跑通 Claude Code CLI**（`40-install-cchaha.sh` 已备好，需真机验证）
2. **UI 二次开发**：把桌面端 20+ 设置页移植进手机 App
   - 桌面端有、手机端没有：`McpSettings`、`Connectors`、`ComputerUse`、`BrowserUse`、`ExtensionMarket`、`MemorySettings` 等
   - 前置工作：`mobile/metro.config.js` 已把 `../src/shared` 加进 watchFolders → **mobile 不能单独构建**，须补齐仓库根 `src/{shared,server,tools,skills}`
   - 布局：桌面端 35 页里响应式断点极少（`sm:` 40 处、`md:` 11 处、`lg:` 1 处）→ **移植必须重做布局**
3. **网关白名单扩权**：`src/server/publicAccess.ts` 的 `isPublicBusinessPathAllowed` 是 deny-by-default，桌面端能用的 `/api/settings`、`/api/mcp`、`/api/connectors`、`/api/providers` 在手机网关上一律 401（实测）

### 验收标准（接手人自查）

| # | 标准 | 怎么验 |
|---|---|---|
| 1 | APK 应用名 = `cc-hahaA` | `aapt2 dump badging app.apk \| grep application-label` |
| 2 | 包名 = `com.claudecode.mobile` | 同上，看 `package: name=` |
| 3 | 签名有效 | `apksigner verify --print-certs app.apk` |
| 4 | 手机能装能开 | `adb install -r app.apk`，启动不崩 |
| 5 | bxroot 起来且 `bun install` 通过 | `libbxroot.so -r $RF -0 -l --kill-on-exit ... bun install` 无 `could not find a package.json` |
| 6 | 容器内 Claude Code 可跑 | `claude --version` 返回版本号 |
| 7 | 桌面端功能在手机可用 | 逐个点开设置页，无 401、无白屏 |
| 8 | 断线可恢复 | 杀进程重进，容器状态不丢 |

---

## 踩过的坑（必读）

| # | 坑 | 表现 | 解法 |
|---|---|---|---|
| 1 | **SDK 路径是假的** | `/usr/lib/android-sdk` 看着存在，其实是 Debian 桩，里面什么都没有 | 真 SDK 在 **`/root/android-sdk`** |
| 2 | **默认 JDK 是 25，会炸** | 系统 `java` 是 25.0.5.1，AGP 不认 | 必须显式 `JAVA_HOME=/usr/lib/jvm/java-21-openjdk-amd64` |
| 3 | **`ANDROID_HOME` 没设** | Gradle 报找不到 SDK | 构建脚本里手动 `export` |
| 4 | **`gradlew` 下的是 Gradle 9.4.1** | 不是 8.x，别以为是版本错 | Expo SDK 54 就这么定的，正常 |
| 5 | **`apktool b` 两条路都通不了** | 见第 8 章 | 只能走 Gradle 全量构建 |
| 6 | **改包名会破坏 Hermes bundle** | `app.json` 里 `android.package` 改成 `com.claudecode.mobile` 后，bundle 里可能有硬编码的原包名 | **先验证**：装完如果能启动再保留；起不来就改回 `app.cchaha.mobile` |
| 7 | **`/sdcard` 上 `chmod` 无效** | FUSE 挂载，权限恒为 660 | 敏感文件另存 `/root/` 下 |
| 8 | **磁盘曾经只剩 9.4 GB** | Gradle + NDK + 构建产物很容易吃满，已清到 32 GB 可用 | 构建前 `df -h`；清扫明细见第 5 章 |
| 9 | **chroot/proot 都已弃用** | `chroot + mount` 报 ENOSYS；`proot` 报 `execve(): No such file or directory`。改 bxroot 后二者皆通 | 见第 7 章。**别再回头趟 proot/chroot** |
| 10 | **gh CLI 不在 PATH** | `gh: command not found` | `export PATH=/root/dsh-bin:$PATH` |
| 11 | **Hermes 不是 JS** | 直接改 `index.android.bundle` 无效果 | 必须 `expo export` 重新生成 `.hbc` |
| 12 | **`mobile/` 单独构建失败** | Metro 找不到 `../src/shared` | 补齐仓库根四个目录，见第 9 节 |
| 13 | **删掉了 Gradle 自动下载的 JDK 17** | `/root/.gradle/jdks` 被当垃圾清掉，构建报 `Cannot find a Java installation ... languageVersion=17` + `foojay ... offline mode` | `apt-get install openjdk-17-jdk-headless`。**三套 JDK 分工见第 6 章** |
| 14 | **清扫把 build-tools 34/35 + platforms 34 一起删了** | maodie 无 Gradle 流水线跑不了（脚本优先 35.0.0，回退 34.0.0） | 已补回：`sdkmanager "build-tools;35.0.0" "platforms;android-34"`。**以后清 SDK 绕开这两个** |
| 15 | **`pgrep -f "GradleDaemon\|gradlew"` 自匹配** | 明明没进程，脚本却报「1 个进程，退出」，卡死整个批次 | 用 `pgrep -x java`；或 `grep -v` 掉自己的 SSH 命令行 |
| 16 | **`set -o pipefail` + `set -e` 互相伤害** | `pgrep \| wc -l` 返回 1（无匹配）时脚本直接死在第 ① 步 | 赋值处补 `\|\| true`：`J=$(pgrep -x java 2>/dev/null \| wc -l \|\| true)` |
| 17 | **`local a="$1" b="$2" c="$3"` 传 2 个参数** | `bash: $3: unbound variable` 直接崩 | 形参按实际传参个数写，别多写 |
| 18 | **`apktool b` 遇 `$` 开头资源名必失败** | `resource 'drawable/$m3_avd_hide_password__1' has invalid entry name`（apktool 2.7.0 会保留 `$`，aapt2 只收 `[a-z0-9_.]`） | 放弃 apktool，走 Gradle 全量构建 |
| 19 | **`bun add sharp` 在原生 Android 上没预编译包** | bionic 不是 glibc，sharp 的 linux-arm64 预编译包用不了，要现场编译 | **必须走容器**（容器内 glibc，实测 `SHARP_OK:95:8.18.8` / libvips 8.18.8） |
| 20 | **bxroot 发行包把 `bin/` 与 `lib/` 分开装** | 直接跑报 `LD_PRELOAD ... cannot be preloaded (cannot open shared object file): ignored`，功能看似正常实为**没生效** | **必须合并到同一目录**（见 7.5）；这是最阴的一个坑 |
| 21 | **`gradle assembleRelease` 不加 `--no-daemon` 会留僵尸** | GradleDaemon 占 2 GB 不释放，下次构建直接 OOM | 一律 `--no-daemon --max-workers=2`，并用 `setsid nohup` 起，避免 SSH 断开带走 |
| 22 | **R8 长时间无日志 ≠ 卡死**（曾据此误判「内存不足」） | R8 全程不打印进度，8 分钟零增长是**正常行为**；实测 3.8 GB 机器 22 分钟跑完 | 判活看 **CPU > 100% + 堆活跃度**（`jcmd <pid> GC.heap_info` + `top`），**不要只看日志**，更不要 kill。详见第 8 章 |

---

## 附：常用命令速查

> 所有路径已统一到 `/root/cc-hahaA-build`，软链保证老路径也照旧可用。

```bash
# ═══════════ 连服务器 ═══════════
ssh -i <SSH_KEY_PATH> -o StrictHostKeyChecking=no root@<SERVER_IP>

# ═══════════ 环境（每次开工第一句）═══════════
source /root/cc-hahaA-build/env.sh
# 之后 $BUILD_ROOT / $ANDROID_HOME / $JAVA_HOME 全部就绪

# ═══════════ 看构建进度 ═══════════
tail -f $BUILD_ROOT/logs/gradle*.log
# 或看还剩多少 task
grep -c "^> Task" $BUILD_ROOT/logs/gradle*.log

# ═══════════ 出包 ═══════════
bash $BUILD_ROOT/bin/build.sh              # Gradle 全量，约 22 分钟（含 R8，正常会静默很久）
# 关 R8 应急出包（仅当确实内存不足时）：
#   echo "android.enableMinifyInReleaseBuilds=false" >> $BUILD_ROOT/project/mobile/android/gradle.properties
bash $BUILD_ROOT/bin/sign-apk.sh           # zipalign + apksigner → $OUT_DIR/cc-hahaA.apk
# ⚠️ 必须重签：Gradle 产物默认是 CN=Android Debug
aapt2 dump badging $OUT_DIR/cc-hahaA.apk | head -1   # 验收 application-label:'cc-hahaA'
bash $BUILD_ROOT/bin/clean.sh              # 清构建产物（不动 SDK/keystore/源码）
ls -la $BUILD_ROOT/out/                    # 成品在这

# ═══════════ 无 Gradle 流水线（最快验证工具链）═══════════
cd $BUILD_ROOT/pipelines/maodie-v1-build-20261120/baseline/work
ANDROID_SDK_ROOT=$ANDROID_HOME bash build.sh
# 期望结尾：BUILD_OK .../tfx-overlay-E-v4.apk

# ═══════════ 拉 APK 回手机 ═══════════
scp -i <SSH_KEY_PATH> \
  root@<SERVER_IP>:$BUILD_ROOT/out/cc-hahaA.apk \
  "/storage/emulated/0/Download/Claude code/apk/cc-hahaA.apk"

# ═══════════ 验证 APK ═══════════
$ANDROID_HOME/build-tools/37.0.0/aapt2 dump badging app.apk | head -3
# 期望：package: name='com.claudecode.mobile' ... application-label:'cc-hahaA'
$ANDROID_HOME/build-tools/37.0.0/apksigner verify --print-certs app.apk

# ═══════════ 服务器空间 ═══════════
df -h /
du -sh $BUILD_ROOT/* | sort -rh
free -m

# ═══════════ 构建「看起来卡住」时的判活三板斧 ═══════════
# 结论先行：R8 阶段静默 10–20 分钟属正常，3.8 GB 机器实测 22 分钟能跑完
PID=$(pgrep -x java | head -1)
jcmd $PID GC.heap_info        # 堆 used 在变 = 在算
top -b -n1 | head -12         # CPU >100% = 在算
jstack $PID | grep -A5 "awaitFutures"   # R8 正常等待队列，不是死锁证据
# 真卡死特征：CPU 掉到 0 且堆不再变化

# ═══════════ 推 GitHub ═══════════
cd "/storage/emulated/0/Download/Claude code"
export PATH=/root/dsh-bin:$PATH
git add -A && git commit -m "docs: 交接文档 v2" && git push origin main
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
