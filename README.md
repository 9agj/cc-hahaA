# cc-hahaA

把 [cc-haha](https://github.com/NanmiCoder/cc-haha) 改造成**手机本机独立运行**的 Claude Code 客户端。

手机里用 [bxroot](https://github.com/qiannianhuanxiang/bxroot)（LD_PRELOAD 用户态容器，**免 root**）跑一个 Ubuntu 容器，容器里跑 Claude Code CLI；App 是它的原生 GUI。不需要电脑，不需要云服务器。

---

## 容器运行时：bxroot

| 项 | 值 |
|---|---|
| 上游 | https://github.com/qiannianhuanxiang/bxroot |
| 版本 | **v0.2.5**（commit `72a1edb`），MIT |
| 机制 | `LD_PRELOAD` 在客户进程内改写路径参数 |
| 需要 root | ❌ **不需要**（也不需要 `chroot` / `mount` / `ptrace`） |
| 架构 | aarch64（硬绑） |
| 内核 | ≥ 4.11（由 `statx` 291 决定） |

**为什么不用 chroot / proot**（本机实测判决）：

| 路线 | 结果 |
|---|---|
| chroot | 裸 `chroot` 能进；一旦 `mount --bind /proc` 再 chroot 就 **`Function not implemented`** |
| proot | **`execve(): No such file or directory`**（ptrace 受限），且 syscall 密集负载慢 3–17 倍 |
| **bxroot** | ✅ bun / apt / HTTPS / 多线程 / HTTP 服务全部跑通，**22/22 验证通过** |

---

## 目录结构

```
.
├── src/mobile/          # 手机端源码（Expo + React Native，603 文件）
├── src/                 # 补齐的仓库根四目录（shared/server/tools/skills）
├── scripts/
│   ├── 00-detect-env.sh         # 探测设备能力（保留，仍有用）
│   ├── 10-bootstrap-rootfs.sh   # 下载 Ubuntu 24.04 arm64 rootfs
│   ├── 11-install-bxroot.sh     # ★ 下载/校验/合并部署 bxroot v0.2.5
│   ├── 20-enter-bxroot.sh       # ★ 进容器统一入口（替代 20-chroot / 21-proot）
│   ├── 20-enter-chroot.sh       # ⛔ 已作废，仅留作参考
│   ├── 21-enter-proot.sh        # ⛔ 已作废，仅留作参考
│   ├── 30-install-bun.sh        # 容器内装 bun（要 glibc 版，不是 musl/Android 版）
│   ├── 40-install-cchaha.sh     # 容器内装 cc-haha 服务端
│   ├── 50-healthcheck.sh        # 自检（11 项）
│   ├── 55-bxroot-verify.sh      # ★ 22 项可复跑验证
│   └── sign-apk.sh              # zipalign + apksigner
├── build/               # 构建相关
├── docs/                # 交接文档（含凭证，不入库）
├── apk/                 # 出包产物
├── HANDOFF.md           # 脱敏版交接文档（可公开）
├── AWS-SERVER-INVENTORY.md  # 服务器资产清单（脱敏）
└── SERVER-HEALTH.md     # 服务器体检报告（脱敏）
```

---

## 快速开始（手机端）

```bash
# 1. 下载并部署 bxroot（自动合并 bin/ 与 lib/，校验官方 SHA256）
bash scripts/11-install-bxroot.sh

# 2. 准备 rootfs
bash scripts/10-bootstrap-rootfs.sh --cn     # --cn 走 TUNA 镜像

# 3. 进容器
bash scripts/20-enter-bxroot.sh                       # 交互 shell
bash scripts/20-enter-bxroot.sh /bin/sh -c 'id; pwd'  # 单条命令
bash scripts/20-enter-bxroot.sh --dry-run             # 只看将要执行的命令

# 4. 容器内装环境（30 → 40）
```

验证：

```bash
bash scripts/55-bxroot-verify.sh          # 全 22 项，约 2 分钟（含联网）
bash scripts/55-bxroot-verify.sh --quick  # 只跑 1-8，8 秒
```

交付时实测：**`PASS 22  FAIL 0  SKIP 0`**

---

## 三个必须知道的坑

1. **bxroot 发行包把 `bin/` 与 `lib/` 分开装** —— 必须合并到同一目录，否则 launcher 报
   `LD_PRELOAD ... cannot be preloaded`，**命令照样跑但路径翻译静默失效**。`11-install-bxroot.sh` 已自动合并。
2. **宿主 CA 环境变量会漏进容器** —— `CURL_CA_BUNDLE` / `SSL_CERT_FILE` / `REQUESTS_CA_BUNDLE` /
   `NODE_EXTRA_CA_CERTS` 指向宿主路径，容器里没这文件 → `curl: (77)`。`20-enter-bxroot.sh` 已用 `env -u` 清掉。
3. **`-w` 与 `-b` 的顺序陷阱** —— `-w` 指向 bind 目标时会 chdir 失败并静默回退到 `/`。
   源码放 rootfs 本体里最稳，或 `-w /` 再在 guest 内 `cd`。

---

## 已知卡点

`bun install` 报 `error: Bun could not find a package.json file to install from`。

- `bun --version` / `bun -e` / `Bun.serve` / `Worker` **全部正常**
- `fs.existsSync("package.json")` 在容器内返回 **`true`**
- 说明 `bun install` 的子命令初始化走了绕过 `LD_PRELOAD` 的路径
- 排查方向见 `docs/00-总交接文档.md` 第 7.6 节（4 条路线，按性价比排序）

---

## 构建（Linux 构建机）

需要 **Android SDK（compileSdk 37 / buildTools 37.0.0）+ NDK 27.1.12297006 + JDK 21**，另需 JDK 17（Gradle 插件编译）。

```bash
source /root/cc-hahaA-build/env.sh        # 环境唯一真源
bash /root/cc-hahaA-build/bin/build.sh    # Gradle 全量构建
bash /root/cc-hahaA-build/bin/sign-apk.sh # 签名 → out/cc-hahaA.apk
```

> ✅ **3.8 GB 内存实测足够**：完整构建（含 R8）实测 **22 分 06 秒**跑完 863 个 task。R8 阶段会**静默 10–20 分钟不打印进度**，属正常，判活看 CPU 与堆活跃度，不要 kill。
> 3.8 GB 机器会卡住，可用 `android.enableMinifyInReleaseBuilds=false` 应急（APK +15–25 MB）。

---

## 状态

| 项 | 状态 |
|---|---|
| 可行性调研 | ✅ 完成（11 个同类项目全查，无人做「APK + 本机容器 + 桌面端全功能」） |
| 构建环境（统一到 `/root/cc-hahaA-build`） | ✅ 完成（12 GB，软链回原位） |
| 容器运行时切 bxroot | ✅ 已跑通 22/22，卡在 `bun install` |
| JS 层重打包（Hermes bundle 替换） | ✅ 跑通（178 MB APK 可装可开） |
| 无 Gradle 打包流水线 | ✅ 迁入并实测 `BUILD_OK` |
| **应用名改 cc-hahaA** | ✅ **已出包**（22m 6s / R8 生效 / 57.4 MB / 真机可启动） |
| 正式开发 | ⛔ 待接手 |

详见 `docs/00-总交接文档.md`（完整版，含凭证）或 `HANDOFF.md`（脱敏版）。

---

## 许可

- 上游 cc-haha 的许可条款适用
- bxroot 为 MIT（https://github.com/qiannianhuanxiang/bxroot）
- 二次开发部分遵循同一许可
