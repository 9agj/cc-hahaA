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
├── src/mobile/          # 手机端源码（Expo + React Native）
├── scripts/             # 容器与部署脚本
│   ├── 00-detect-env.sh         # 探测 root/chroot/proot 能力
│   ├── 10-bootstrap-rootfs.sh   # 下载 Ubuntu 24.04 arm64 rootfs
│   ├── 20-enter-chroot.sh       # chroot 模式入口
│   ├── 21-enter-proot.sh        # proot 模式入口
│   ├── 30-install-bun.sh        # 容器内装 bun
│   ├── 40-install-cchaha.sh     # 容器内装 cc-haha 服务端
│   └── 50-healthcheck.sh        # 自检
├── docs/                # 交接文档（含凭证，不入库）
└── apk/                 # 出包产物
```

## 快速开始

```bash
# 1. 探测环境
bash scripts/00-detect-env.sh

# 2. 准备 rootfs
bash scripts/10-bootstrap-rootfs.sh

# 3. 进容器（二选一，按上一步的 MODE 输出）
bash scripts/20-enter-chroot.sh --rootfs /data/local/cc-haha/rootfs/ubuntu-24.04-arm64
bash scripts/21-enter-proot.sh  --rootfs /data/local/cc-haha/rootfs/ubuntu-24.04-arm64
```

## 构建

在 Linux 构建机上（需要 Android SDK + NDK + JDK 21）：

```bash
cd src/mobile
npx expo prebuild --platform android --no-install
cd android
./gradlew assembleRelease
```

## 状态

前置工作已完成，正式功能开发待接手。详见 `docs/00-总交接文档.md`。

## 许可

上游 cc-haha 的许可条款适用。二次开发部分遵循同一许可。
