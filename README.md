# cc-hahaA

把 [cc-haha](https://github.com/NanmiCoder/cc-haha) 改造成**手机本机独立运行**的 Claude Code 客户端。

手机里用 root + chroot 或 proot 跑一个 Ubuntu 容器，容器里跑 Claude Code CLI；App 是它的原生 GUI。不需要电脑，不需要云服务器。

## 两种运行模式

| 模式 | 前提 | 性能 | 说明 |
|---|---|---|---|
| **chroot** | 手机有 root | 原生（~100%） | 内核级隔离，快 |
| **proot** | 无需 root | 慢 10–40% | 用户态 ptrace 模拟，兼容性好 |

App 启动时自动探测：有 root 走 chroot，没有走 proot。

## 目录结构

```
.
├── src/mobile/          # 手机端源码（Expo + React Native，603 文件）
├── src/                 # 补齐的仓库根四目录（shared/server/tools/skills）
├── scripts/             # 容器与部署脚本（7 个，3024 行）
│   ├── 00-detect-env.sh         # 探测 root/chroot/proot 能力
│   ├── 10-bootstrap-rootfs.sh   # 下载 Ubuntu 24.04 arm64 rootfs
│   ├── 20-enter-chroot.sh       # chroot 模式入口
│   ├── 21-enter-proot.sh        # proot 模式入口
│   ├── 30-install-bun.sh        # 容器内装 bun
│   ├── 40-install-cchaha.sh     # 容器内装 cc-haha 服务端
│   ├── 50-healthcheck.sh        # 自检
│   └── sign-apk.sh              # zipalign + apksigner
├── build/               # 构建相关
├── docs/                # 交接文档（含凭证，不入库）
├── apk/                 # 出包产物
├── HANDOFF.md           # 脱敏版交接文档（可公开）
├── AWS-SERVER-INVENTORY.md  # 服务器资产清单（脱敏）
└── SERVER-HEALTH.md     # 服务器体检报告（脱敏）
```

## 快速开始（手机端）

```bash
# 1. 探测环境
bash scripts/00-detect-env.sh

# 2. 准备 rootfs
bash scripts/10-bootstrap-rootfs.sh --cn     # --cn 走 TUNA 镜像

# 3. 进容器（二选一，按上一步的 MODE 输出）
bash scripts/20-enter-chroot.sh --rootfs /data/local/cc-haha/rootfs/ubuntu-24.04-arm64
bash scripts/21-enter-proot.sh  --rootfs /data/local/cc-haha/rootfs/ubuntu-24.04-arm64

# 4. 容器内装环境（30 → 40 → 50）
```

## 构建（Linux 构建机）

需要 **Android SDK（compileSdk 37 / buildTools 37.0.0）+ NDK 27.1.12297006 + JDK 21**，另需 JDK 17（Gradle 插件编译）。

```bash
source /root/cc-hahaA-build/env.sh        # 环境唯一真源
bash /root/cc-hahaA-build/bin/build.sh    # Gradle 全量构建
bash /root/cc-hahaA-build/bin/sign-apk.sh # 签名 → out/cc-hahaA.apk
```

> ⚠️ **内存要求 4 GB 以上**：`:app:minifyReleaseWithR8` 阶段需要 4–6 GB 独占堆。
> 3.8 GB 机器会卡住，可用 `android.enableMinifyInReleaseBuilds=false` 应急（APK +15–25 MB）。

手工方式：

```bash
cd src/mobile
npx expo prebuild --platform android --no-install
cd android && ./gradlew :app:assembleRelease --no-daemon
```

## 状态

| 项 | 状态 |
|---|---|
| 可行性调研 | ✅ 完成 |
| 构建环境（统一到 `/root/cc-hahaA-build`） | ✅ 完成 |
| 容器脚本（7 个 / 3024 行） | ✅ 完成 |
| JS 层重打包（Hermes bundle 替换） | ✅ 跑通 |
| 无 Gradle 打包流水线 | ✅ 迁入并实测 |
| **应用名改 cc-hahaA** | 🔄 卡在 R8 内存 |
| 正式开发 | ⛔ 待接手 |

详见 `docs/00-总交接文档.md`（完整版，含凭证）或 `HANDOFF.md`（脱敏版）。

## 许可

上游 cc-haha 的许可条款适用。二次开发部分遵循同一许可。
