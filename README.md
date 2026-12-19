# PHICOMM K3 OpenWrt 双内核项目

目标设备：PHICOMM K3（非 K3B），Broadcom bcm53xx/generic，设备 profile `phicomm_k3`。

## 本版本的内置修改

- **中文语言界面**：`configs/k3-common.config` 编入 `luci-i18n-base-zh-cn` 与
  `luci-i18n-firewall-zh-cn`；`files/etc/uci-defaults/99-default-language-zh-cn`
  在首次启动把 LuCI 默认语言设为简体中文（System → System → Language and Style 可再改）。
- **自定义无线固件**：4366C0 无线固件放在 `files/lib/firmware/brcm/`，编译时覆盖官方
  `brcmfmac-firmware-4366c0-pcie` 包安装的同名文件。同内容两份：`brcmfmac4366c-pcie.bin`
  与设备专名 `brcmfmac4366c-pcie.phicomm,k3.bin`，后者让驱动优先加载、消除
  `Direct firmware load ... failed with error -2` 提示。
  固件来自原厂闭源驱动 `dhd.ko` 提取的 4366c0 镜像（版本 10.10.69.74，985,198 字节，
  sha256 `d588782bb31dc74a53caf076e3627725b221e95ad852462a34a030423a00790c`）。
  要换用 .69027 / ac88u 等其他版本，替换该目录下的同名文件即可（去掉下载文件的后缀）。

## 双内核策略
- 稳定基线：OpenWrt `v25.12.6`（25.12 系列当前最新发布）。实际 Linux 内核补丁版本以该 tag 的 `target/linux/bcm53xx/Makefile` 为准。
- 实验基线：独立 OpenWrt 源码树，跟踪 `main`，目标 Linux 6.18。当前 `main` 的 `target/linux/bcm53xx/Makefile` 已原生选择 6.18 并带 `patches-6.18`；移植门禁用于确认内核版本与补丁目录齐备，禁止只改 `KERNEL_PATCHVER`。
- 本工程提供可运行的稳定构建脚本和 6.18 实验构建（含移植门禁）。6.18 内核与 rootfs 已可在 CI 编译并产出 squashfs 固件，但未完成真机无线与刷机验证前，不作为日常固件。

## 在 GitHub 上运行（推荐，无需本地环境）
本工程已内置 GitHub Actions 工作流，可直接在云端编译：

1. 把整个仓库推送到 GitHub，确保包含 `.github/workflows/` 目录。
2. 打开仓库的 `Actions` 页面：

   - `Build PHICOMM K3 (Stable)`：编译稳定版固件。可点 `Run workflow` 手动触发并指定 OpenWrt tag（默认 `v25.12.6`），也可推送 `stable-*` 标签触发。成品会上传到该次运行的 Artifacts；以标签触发时同时发布到 Release。
   - `Build PHICOMM K3 (Experimental 6.18)`：先执行 6.18 移植门禁检查；只有勾选“允许编译”且门禁通过才会真正构建。

3. 运行结束后，在对应运行页面下载 `k3-openwrt-stable-<tag>` 制品，即为可刷写的固件与校验文件。

### 编译日志与日志截断
- OpenWrt 只有详细度含 `s`（`make V=s` 或 `V=99`）时才打印完整编译命令，一次完整构建的日志可达数十 MB；GitHub 对超大步骤日志会自动截断并只保留下载入口，出错时界面上反而看不到真正的报错。
- 本工程改为：界面只显示短行，跳过超长编译命令行并提示省略行数；完整日志写入 `output/logs/` 并作为制品上传（`k3-build-logs-<tag>`，构建失败时也照常上传）。
- 构建失败时脚本会在界面末尾直接打印日志末尾的短行（含真实报错）。要拿全量日志，下载该次运行的 `k3-build-logs-*` 制品，或用运行页面里的 raw log。
- 编译详细度由工作流输入 `openwrt_verbosity` 控制：`s`（默认，打印完整命令，报错最清楚）、`1`（安静档，日志更小，但失败时只提示用 `-j1 V=s` 重跑）。本地可用 `OPENWRT_VERBOSITY=1 ./scripts/build_stable.sh`。

> GitHub 托管 runner 的磁盘和内存有限：工作流会先清理无用组件释放空间，并为构建设置 6 小时超时。Free 套餐有每月分钟数限制，且长期不活跃的公开仓库其定时触发会失效，因此本项目默认只使用「手动触发 + 打标签触发」。

## 本地运行
```bash
sudo ./scripts/install_dependencies.sh
./scripts/fetch_stable.sh
./scripts/build_stable.sh
```
输出目录：`output/stable/`，完整编译日志：`output/logs/build-stable.log`。建议 100 GB 可用空间、16 GB RAM（32 GB 更佳）。

启用可选代理插件（passwall / OpenClash）：
```bash
ENABLE_PROXY_FEEDS=1 ./scripts/build_stable.sh
```
该开关做三件事：把 `feeds.conf.addons` 里的三条 `src-git` 行追加进 `feeds.conf.default`（幂等，注释与空行不会写入）、移除官方 feeds 中与代理 feed 重名的旧包（xray-core、sing-box、chinadns-ng 等）、把 `configs/k3-proxy.config` 合并进 `.config`，使最终固件包含 `luci-app-passwall` 与 `luci-app-openclash`。

追加前会先做语法自检。OpenWrt 的 `scripts/feeds` 用 `s/#.+$//` 去掉注释，只认「`#` 后面还有字符」的注释行，**单独一个 `#` 成行会被判为语法错误**（`Syntax error in feeds.conf.default, line N`，退出码 25）。脚本会顺带清掉这类空注释行与行尾 CR，校验不通过时直接给出中文提示并中止，不会留下写了一半的 `feeds.conf.default`。

passwall 上游仓库已从 `xiaorouji` 组织迁到 `Openwrt-Passwall` 组织。旧地址 `https://github.com/xiaorouji/openwrt-passwall.git` 现在返回 404，会导致 `feeds/passwall_luci` 拉取失败，并在 feed 阶段报 `find: 'feeds/passwall_luci': No such file or directory` 后以非零码退出；`feeds.conf.addons` 已改用新地址。第三方 feed 是滚动分支，正式构建前建议把 `;main` / `;master` 换成审核过的 commit 哈希。OpenClash 还可能需要额外核心文件配置。

Go 工具链版本（启用代理插件时必看）：第三方滚动 feed 里的每个 Go 程序都在 `go.mod` 中声明了最低 Go 版本。实测（2026-12，取自 `Openwrt-Passwall/openwrt-passwall-packages` 与 `vernesong/OpenClash` 的当前版本）：

| Go 程序 | 版本 | `go.mod` 最低要求 |
|---|---|---|
| `xray-core` | 26.11.9 | **go 1.27**（决定下限） |
| `v2ray-plugin` | 5.57.0 | go 1.26.11 |
| `sing-box` | 1.14.9 | go 1.26.0 |
| `hysteria` | 2.14.1 | go 1.26.0 |
| `xray-plugin` | 1.8.24 | go 1.25 |
| `geoview` | 0.2.9 | go 1.25.0 |

下限由 `xray-core` 的 **go 1.27** 决定。这里有两道坎：一是 OpenWrt 稳定版 v25.12.6 自带的 Go 只有 1.26.9，且强制 `GOTOOLCHAIN=local`、不允许 go 命令自动下载新工具链；二是 v25.12.6 的官方 packages feed 已把 golang 重构成**版本化多包**（`lang/golang/` 下是 `golang` 元包、`golang1.26`、`golang1.27`，只提供 `golang1.27/host`，**不再提供裸名 `golang/host`**），而 passwall、xray 等几乎所有 Go 程序仍统一写 `PKG_BUILD_DEPENDS:=golang/host`。两者叠加会让 configure 报 `requires go >= 1.27`，或让 defconfig 阶段刷出大量 `build dependency on 'golang/host', which does not exist`，继而在 `tmp/.config-package.in` 产生多行 `syntax error` 并以 `defconfig Error 1` 中止。

其余代理包不需要 Go：`chinadns-ng`、`dns2socks`、`ipt2socks`、`microsocks`、`smartdns`、`tcping`、`v2ray-geodata` 走 C 或预编译二进制，`naiveproxy`、`shadow-tls`、`shadowsocks-rust`、`shadowsocksr-libev`、`simple-obfs` 分别用 C/C++/Rust。`luci-app-openclash` 是纯 LuCI/shell 包（`PKGARCH:=all`、`Build/Compile` 为空），其内核在运行期下载，也不参与 Go 编译。

启用代理 feed 时，`setup_feeds.sh` 会自动调用 `scripts/upgrade_golang_feed.sh`：把 `sbwml/packages_lang_golang` 的 **27.x 分支（Go 1.27.5）整仓克隆**到 `feeds/packages/lang/golang`（该目录即单包 feed 根，内含 `golang/Makefile`（`PKG_NAME:=golang`，提供 `golang/host`）与上一级被 `include ../golang-*.mk` 引用的 `golang-package.mk` 等文件）。**替换目录后会执行 `scripts/feeds update -i packages` 只重建 packages 索引、不做 git pull**——因为 `feeds install` 只按既有索引建符号链接、不会重扫目录，跳过这一步会导致仍安装旧的 `golang1.27`、`golang/host` 依旧缺失。最后才 `feeds install -a`。整个流程可重复执行，已是达标单包时跳过替换；候选分支版本不足或结构异常时**先验证后落地**，不会破坏现有目录。可用 `GOLANG_FEED_BRANCH`、`GOLANG_MIN_VERSION`、`GOLANG_FEED_REPO` 覆盖分支、最低版本与镜像地址。不启用代理插件时不替换，仍用 OpenWrt 官方 Go。

## 脚本一览
| 脚本 | 作用 |
|---|---|
| `scripts/install_dependencies.sh` | 安装构建依赖（自动适配本地 sudo 与 CI root） |
| `scripts/check_host.sh` | 打印主机信息并检查基础工具 |
| `scripts/fetch_stable.sh` | 拉取稳定版 OpenWrt 源码并切到指定 tag |
| `scripts/setup_feeds.sh` | 按需追加第三方 feed、清理重名旧包、整仓替换 golang 单包 feed 并重建 packages 索引、安装（幂等） |
| `scripts/upgrade_golang_feed.sh` | 启用代理 feed 时整仓替换为 sbwml 单包 Go（默认 27.x，Go 1.27.5，提供 `golang/host`） |
| `scripts/build_stable.sh` | 编译稳定版固件，可重复执行 |
| `scripts/prepare_experimental.sh` | 拉取实验源码并执行 6.18 移植门禁 |
| `scripts/build_experimental.sh` | 门禁通过后编译实验固件 |
| `scripts/audit_target.sh` | 查看 bcm53xx / K3 的目标定义与设备树线索 |
| `scripts/collect_router_facts.sh` | 在 K3 设备上只读采集系统信息 |
| `scripts/verify_artifacts.sh` | 校验产物校验和并列出文件 |

## 6.18 实验分支
```bash
./scripts/prepare_experimental.sh
```
若当前 OpenWrt 源码缺少 bcm53xx 的 6.18 补丁目录或未选择 6.18，脚本会停止。当前 `main` 已满足该门禁；完成审核后：
```bash
ALLOW_EXPERIMENTAL_BUILD=1 ./scripts/build_experimental.sh
```

### 实验版默认关闭 initramfs

`main`（6.18）给 bcm53xx 的 `FEATURES` 增加了 `ramdisk`，默认会额外构建一个内嵌整套 rootfs 的 initramfs 恢复镜像，封包工具 `trx` 对它写死 32 MiB 上限（`-m 33554432`）。开启 `ENABLE_PROXY_FEEDS` 后 xray-core、sing-box 等 Go 程序会让该镜像超过 32 MiB，触发 `trx: fread failure or file too large`。

- `configs/k3-experimental.config` 因此显式设置 `# CONFIG_TARGET_ROOTFS_INITRAMFS is not set`，只产出刷机用的 squashfs 主固件；主固件走 `otrx` 封包，没有 32 MiB 限制，与稳定版产物形态一致。
- 若需要一个 initramfs 临时/救砖镜像，请用**不带**第三方代理插件的精简配置单独构建，使其控制在 32 MiB 内；不要把 passwall/OpenClash 编进 initramfs。

## 安全
禁止自动执行 `mtd write`、`nandwrite`、`ubiformat`、`flash_erase` 或强制 sysupgrade。编译成功不代表可刷写；先核对镜像格式、DTS 分区、恢复方式并完成真机测试。
