# 本仓库说明（龙物 S20P 定制版）

本仓库是 `dqsq2e2/wrt_release` 的定制分支，**只保留龙物 S20P 的 2 套配置**（MT7986A / Filogic 830，2G+128G eMMC，开源/闭源 WiFi 驱动各一套）。每套配置都只构建**单个设备**，其余机型已移除；仍保留定时监听上游源码变更并自动编译发布的能力。

精简后仅支持以下 2 套配置：

| 配置名 | 机型 | 驱动 / 加速 | 源码 |
| --- | --- | --- | --- |
| `S20P-WIFI-YES` | 龙物 S20P（AX6000） | 闭源 mtwifi + HNAT | `chasey-dev/immortalwrt-mt798x-rebase` 25.12 |
| `S20P-WIFI-OPEN` | 龙物 S20P（AX6000） | 开源 mt76 | `VIKINGYFY/immortalwrt` owrt (6.18) |

> **2 套配置均默认编译 Honk**（`honk` 片段），由 `kenzok8/openwrt-honk` 提供**预编译 core**（按 aarch64 架构解压发布包，无需本地 Rust/BPF 工具链），Doona 管理界面默认监听 `127.0.0.1:9527`。内核侧开启 `DEBUG_INFO_BTF` / `BPF_EVENTS` / `CGROUP_BPF` / `XDP_SOCKETS` 等 eBPF 前置，由 `verify_honk_config()` 在 `make defconfig` 后逐项校验。

本分支相对上游的定制（LAN IP、主机名、菜单汉化、新增插件）集中记录在 [第 10 节](#10-龙物-s20p-定制说明)，插件源码与依赖见 [第 7 节](#7-三方插件)。

> **驱动类型说明**：`S20P-WIFI-YES` 使用 `chasey-dev/immortalwrt-mt798x-rebase` 的 `25.12` 分支，是**联发科闭源 WiFi 驱动**（`kmod-mt_wifi` / `CONFIG_MTK_MT_WIFI=m` / `CONFIG_MTK_CHIP_MT7986=y`），并带 `kmod-mediatek_hnat` 硬件加速；`S20P-WIFI-OPEN` 走 `VIKINGYFY/immortalwrt` 的 `owrt` 分支，是**开源 mt76 驱动**，WiFi 由设备 `DEVICE_PACKAGES` 默认带入。两套配置的插件片段相同，差异仅在 WiFi 驱动路线。

---

# 固件使用说明

## 默认登录信息

| 项目 | 默认值 | 备注 |
| --- | --- | --- |
| 管理后台 | `http://192.168.8.1`（也可用 `http://Wall-WRT`） | LuCI 网页界面 |
| 主机名 | `Wall-WRT` | 可用 `HOSTNAME_DEFAULT` 覆盖 |
| 后台用户名 | `root` | SSH 同为 `root` |
| 后台密码 | 首次启动为空 | 首次登录按页面提示设置，之后 SSH 使用同一密码 |
| SSH 登录 | `ssh root@192.168.8.1` | `991_custom_settings` 已解除 dropbear 访问限制 |
| LAN 地址 | `192.168.8.1` | 可用 `LAN_ADDR` 覆盖 |

> 首次开机请立即修改后台密码。Release 正文同步给出 WiFi 密码、LAN 地址和主机名。

### 默认 WiFi

| 频段 | SSID | 密码 |
| --- | --- | --- |
| 2.4G | `XWall` | `12345678` |
| 5G | `XWall-5G` | `12345678` |
| 6G（仅驱动兜底值） | `XWall-6E` | `12345678` |

> S20P 无 6GHz 射频，`XWall-6E` 只是驱动兜底命名。首次开机建议修改 WiFi 密码。

## 内置插件清单

两套配置的插件片段相同（差异仅在 WiFi 驱动）。菜单文案已汉化：**网络向导 → 向导**、**iStore → 商店**、**Docker → 容器**。

| 分类 | 插件 / 菜单 |
| --- | --- |
| 代理与隧道 | RE:HomeProxy、Honk（Doona 界面 `127.0.0.1:9527`）、FullCombo Shark（mihomo + fchomo）、Nikki RS、OpenClash、Tailscale、Cloudflared、EasyTier、Axonhub、WireGuard、AdGuardHome |
| 网络与加速 | TurboACC MTK、EQoS / EQoS-MTK、FullConeNAT Sonic、UPnP、vlmcsd、Lucky、autoreboot、WOL Ultra |
| 容器与商店 | 容器（Dockerman）、docker-compose、商店（iStore）、QuickStart 首页 |
| 存储与终端 | Samba4、mini 磁盘管理、TTYD、tingreader |
| 界面 | Argon 主主题（含 Argon / Aurora 配置）、Aurora 备用主题、Bootstrap 内置主题 |
| 仅闭源版 | mtwifi-cfg、TurboACC MTK、EQoS-MTK |
| 可选（默认不编入） | PassWall（`proxy` 片段）、daed / daede（`daed` 片段）、Vantage 主题（`vantage` 片段）、momo（与 RE:HomeProxy 二选一） |

> 精确包名见 `wrt_core/deconfig/*.config` 与 `wrt_core/deconfig/fragments/*.config`；插件源码仓库见 [第 7 节](#7-三方插件)。Release 正文按要求不列插件说明。

---

# 编译指南

本仓库用于按设备配置自动拉取 OpenWrt / ImmortalWrt 源码、应用自定义补丁与软件包配置，并输出固件到 `firmware/` 目录。

## 1. 环境准备

推荐使用 Ubuntu LTS 或其他主流 Linux 发行版。OpenWrt 编译对磁盘空间、内存和文件系统大小写敏感性有要求，建议预留充足磁盘空间并在原生 Linux 文件系统中编译。

## 2. 安装编译依赖

```bash
sudo apt -y update
sudo apt -y full-upgrade
sudo apt install -y dos2unix libfuse-dev
sudo bash -c 'bash <(curl -sL https://build-scripts.immortalwrt.org/init_build_environment.sh)'
```

容器构建还需要已安装并可正常运行的 Docker。

## 3. 获取源码

```bash
git clone https://github.com/fuofox/LongWu.git
cd LongWu
```

## 4. 编译用法

### 交互式选择

直接运行脚本会列出当前 `wrt_core/compilecfg/*.ini` 与 `wrt_core/deconfig/*.config` 同时存在的设备配置，并提示选择构建模式：

```bash
./build.sh
```

### 直接指定设备

```bash
./build.sh <设备配置名> [debug|container|container_debug|config_preview]
```

构建模式说明：

| 模式 | 命令示例 | 说明 |
| --- | --- | --- |
| 默认 | `./build.sh S20P-WIFI-YES` | 拉取源码、应用配置、下载依赖并完整编译固件。 |
| `debug` | `./build.sh S20P-WIFI-YES debug` | 执行到 `make defconfig` 后停止，用于检查配置，不产出固件。 |
| `container` | `./build.sh S20P-WIFI-YES container` | 使用 Docker 容器执行完整构建，减少本机环境差异。 |
| `container_debug` | `./build.sh S20P-WIFI-YES container_debug` | 在 Docker 容器中执行 debug 流程并进入交互 shell。 |
| `config_preview` | `./build.sh S20P-WIFI-YES config_preview` | 只预览配置片段组合，不拉取源码、不写构建目录。 |

可通过环境变量临时追加或移除配置片段：

```bash
ADD_CONFIG_FRAGMENTS=vantage REMOVE_CONFIG_FRAGMENTS=istore ./build.sh S20P-WIFI-YES config_preview
REMOVE_CONFIG_FRAGMENTS=wall_plugins ./build.sh S20P-WIFI-YES config_preview
```

GitHub Actions 的手动构建也提供 `add_fragments` 与 `remove_fragments` 输入项，语义与上述环境变量一致。

编译完成后，脚本会从 `<BUILD_DIR>/bin/targets/` 收集固件文件到仓库根目录的 `firmware/`。每次完整构建前会清理旧的目标固件文件，`firmware/Packages.manifest` 会被移除。

### 自动云编译与空间控制

`.github/workflows/upstream_watch.yml` 每 6 小时错峰检查一次以下配置对应的上游源码分支，也可以手动指定单个配置或强制构建：

- `S20P-WIFI-YES`
- `S20P-WIFI-OPEN`

检测指纹由上游分支提交、设备配置、公共配置、有效 fragments 和共享构建脚本共同生成。只有不存在成功构建标记时才调用 Release 工作流；构建或发布失败不会写入标记。首次启用监听时会为尚无成功标记的配置执行一次构建。

云编译空间策略：

- 监听配置沿用工作流的并发限制，避免过多大型多设备任务同时发布和写缓存。
- Actions 缓存只保存 `.ccache`、host staging 和 toolchain staging，不保存目标 `build_dir`、目标 staging 或固件输出。
- ccache 上限为 2 GiB；普通 Build 产物只保留 3 天。
- `S20P-WIFI-YES` 和 `S20P-WIFI-OPEN` 不再额外打包所有 kmod，避免在固件之外再次生成大型重复归档。
- Release 上传后执行 `make clean` 并删除目标构建目录、目标 staging、`bin` 和临时发布目录，但保留可复用的 host/toolchain 缓存。
- 每个品牌型号保留最近 2 个日聚合 Release；维护任务清理过期普通缓存和已完成的工作流记录，并为每个配置保留最近 5 个成功指纹标记。

### 固件产物命名

所有云编译产物统一按 **品牌型号-固件类型-日期-构建编号** 命名，日期为 `YYYYMMDD`（东八区），构建编号取 GitHub Actions 的 `GITHUB_RUN_NUMBER`（递增，便于排序与追溯）。例如 `LongWu-S20P-ImmortalWrt-Closed-20261211-42`。

| 配置 | 品牌型号 | 固件类型 | 前缀示例 |
| --- | --- | --- | --- |
| `S20P-WIFI-YES` | `LongWu-S20P` | `ImmortalWrt-Closed`（闭源 mtwifi） | `LongWu-S20P-ImmortalWrt-Closed-20261211-42` |
| `S20P-WIFI-OPEN` | `LongWu-S20P` | `ImmortalWrt-Open`（开源 mt76） | `LongWu-S20P-ImmortalWrt-Open-20261211-42` |

应用范围与规则：

- **固件文件**：`firmware/` 下的镜像与 manifest 重命名为 `<前缀>-<镜像类型后缀>`，保留上游的 `squashfs-sysupgrade` / `squashfs-factory` / `initramfs-kernel` / `fip` 等标识，例如 `...-42-squashfs-sysupgrade.bin`；设备 manifest 为 `<前缀>.manifest`。
- **UART 救砖 BL2 精简**：上游 ATF 在 `mediatek/filogic` 下会一次性生成 8 个 `*-ram-*-bl2.bin`（4 种 SoC × 不同 DDR 类型，供 `mtk_uartboot` 经串口载入片内 SRAM 救砖用），它们不是固件镜像且 BL2 内含 DDR 初始化代码，必须匹配 SoC/DDR。`wrt_core/modules/image_build.sh` 的 `prune_uartboot_bl2_artifacts()` 在 CI 收集后只保留与龙物 S20P（MT7986A / DDR4）匹配的 `mt7986-ram-ddr4-bl2.bin`，改名为 `mt7986-uartboot-bl2.bin`，最终产物为 `<前缀>-uartboot-bl2.bin`；其余 7 个不进 Release。本地构建不注入 `FIRMWARE_NAME_PREFIX`，保持上游原始文件名不变。正常 sysupgrade 不需要这个文件。
- **Release tag 与标题**：按 **品牌-型号-时间** 命名为 `<品牌型号>-<YYYYMMDD>`（如 `LongWu-S20P-20261212`），**不含固件类型与构建编号**。同一天、同一品牌型号的多套配置（如 `ImmortalWrt-Closed` / `ImmortalWrt-Open`）全部上传到同一个 Release 的 Assets，靠固件文件名里的类型与构建编号区分。`wrt_core/ci/publish_release.sh` 负责幂等创建与并发上传，Release 说明统一取自静态文件 `wrt_core/ci/release_body.txt`（只写通用信息，**不列插件说明**）。按 `<品牌型号>-` 前缀只保留最近 2 个日期的聚合 Release。
- **旧格式迁移**：`wrt_core/ci/consolidate_releases.py` 把历史「一次构建一个 Release」的资产迁移到对应的日聚合 Release，确认迁移成功后才删除旧 Release 与 tag；维护任务每次自动执行，也可本地用 `--repo <owner/repo> --apply --delete-old` 手动运行（默认 dry-run）。
- **Actions artifact 名**：直接使用该前缀。

映射的唯一数据源是 `wrt_core/ci/firmware_naming.sh`，重命名由 `wrt_core/ci/rename_firmware.py` 在固件收集完成后执行。只有 CI 注入 `FIRMWARE_NAME_PREFIX` 时才重命名；**本地构建不设置该变量，保持上游原始文件名**。

## 5. 支持设备

设备配置名来自 `wrt_core/compilecfg/` 和 `wrt_core/deconfig/` 中同名文件。当前支持：

| 厂商 / 平台 | 设备（单设备构建） | 配置名 |
| --- | --- | --- |
| CLX | 龙物 S20P（AX6000，MT7986A，2G+128G eMMC）— 闭源 | `S20P-WIFI-YES` |
| CLX | 龙物 S20P（AX6000）— 开源 mt76 | `S20P-WIFI-OPEN` |

> 所有配置均只构建**单个设备**，且 2 套均默认编译 Honk。两套分别对应闭源 mtwifi 与开源 mt76。

示例：

```bash
./build.sh S20P-WIFI-YES
./build.sh S20P-WIFI-OPEN config_preview
```

## 6. 配置来源

每个设备由两类文件共同定义：

- `wrt_core/compilecfg/<设备配置名>.ini`：定义源码仓库、分支、构建目录、默认配置片段、可选提交哈希和容器 SDK 镜像。
- `wrt_core/deconfig/<设备配置名>.config`：定义 OpenWrt 目标平台、设备和软件包配置。

精简后仅保留 2 套配置，各自使用不同上游源码：

| 配置名 | 上游源码 | 分支 | 默认片段 |
| --- | --- | --- | --- |
| `S20P-WIFI-YES` | `chasey-dev/immortalwrt-mt798x-rebase` | `25.12` | `docker_deps,honk,istore,wall_plugins` |
| `S20P-WIFI-OPEN` | `VIKINGYFY/immortalwrt` | `owrt` | `docker_deps,honk,istore,wall_plugins` |

`BUILD_TARGET_SDK` 未配置时，容器构建默认使用 `immortalwrt/sdk:openwrt-25.12`。

`S20P-WIFI-YES` 的上游 `25.12` 分支为闭源厂商驱动路线：设备配置显式启用 `CONFIG_PACKAGE_kmod-mt_wifi=y`、`CONFIG_MTK_MT_WIFI=m`、`CONFIG_MTK_CHIP_MT7986=y`、`CONFIG_MTK_MT_WIFI_DRIVER_VERSION_7673=y`，并加载 `CONFIG_PACKAGE_kmod-mediatek_hnat=y`；开源 `mt76` 驱动在该配置中未启用。WiFi 固件版本固定为 `mt7986-fw-20260601`。本仓库对它的定制（新增插件、LAN、主机名、菜单汉化）见第 10 节。

`S20P-WIFI-OPEN` 走 `VIKINGYFY/immortalwrt` 的 `owrt` 分支（内核 6.18），**开源 mt76 驱动**，WiFi 由设备 `supergateway_s20p` 的 `DEVICE_PACKAGES` 默认带入，配置里不写显式驱动符号。插件片段与闭源版一致，仅驱动路线不同。

> **测试内核适配**：`S20P-WIFI-OPEN` 使用 6.18 内核，测试内核持续更新会引入上游 `config-6.18` 尚未收录的 Kconfig 符号，故构建期在 `include/kernel-defaults.mk` 的 `Kernel/Configure/Default` 注入一次非交互 `make olddefconfig`（`fix_kernel_noninteractive_config()`），避免 `target/linux/compile` 的 `syncconfig` 弹出交互式问答并在 CI 非交互环境下失败。目标平台 Makefile 由 `.config` 中 `CONFIG_TARGET_<board>=y` 推导，避免硬编码平台导致 `CONFIG_TESTING_KERNEL` 校验读到错误的 `KERNEL_*_PATCHVER`。

构建时会按顺序组合配置：

1. 设备专用 `.config`
2. `compile_base.config`
3. `wrt_core/deconfig/fragments/<name>.config` 中的有效配置片段

默认片段由 `compilecfg/*.ini` 的 `CONFIG_FRAGMENTS` 指定：

- iStore 商店及其依赖在公共配置中，不随主题切换；不选主题片段时也会安装。
- `istore` 选择 Argon 主主题和完整的 QuickStart 首页。现有构建配置默认保留此片段。
- `vantage` 选择 Vantage 主主题与仪表盘，配套仅包含网络向导和网口配置的 QuickStart。不安装 NetWiz 或完整 QuickStart。主题适配包含 Docker、管控、网络向导和 iStore 的图标，以及 iStore 的四个侧边栏子菜单和顶部标签。此片段需要支持 ucode 主题的 LuCI；本地编译还需 Node.js 22.12 或以上的 22.x 版本及 npm。
- 两套组合都带 Aurora 备用；两组都不选时使用 Bootstrap。
- `proxy` 选择代理相关软件包，是否默认包含以各设备的 `CONFIG_FRAGMENTS` 为准。
- `honk` 选择 honk、luci-app-honk、GeoIP/GeoSite 数据和 eBPF/BTF 依赖，并控制对应 custom_feed 源码同步与配置校验；**2 套配置均默认包含该片段**。内核前置包含 `DEBUG_INFO_BTF`、`BPF_EVENTS`、`CGROUP_BPF`、`XDP_SOCKETS` 等，由 `verify_honk_config()` 在 `make defconfig` 后逐项校验。注意 OpenWrt 上游**不存在** `config KERNEL_BPF`（只有 `KERNEL_BPF_EVENTS` 等），Wall-WRT 的 `CONFIG_KERNEL_BPF` / `BPF_SYSCALL` / `BPF_JIT` / `NET_SCHED` / `NET_CLS_ACT` 都会被 defconfig 丢弃，因此本仓库不写入也不校验这些符号，否则会触发 "make defconfig dropped required Honk/eBPF settings" 而中断编译。可通过 `REMOVE_CONFIG_FRAGMENTS=honk` 移除。
- `daed` 片段保留为可选项，选择 daed、luci-app-daede 和 eBPF/BTF 依赖，按需通过 `ADD_CONFIG_FRAGMENTS=daed` 使用。
- 只有已显式选择 Dockerman 或明确适合运行 Docker 的设备默认包含 `docker_deps`，统一选择 `luci-app-dockerman`、`docker-compose` 及运行依赖，避免 NAND 空间紧张或无 USB 设备被默认加入 Docker 软件包。

`ADD_CONFIG_FRAGMENTS` 会在默认片段后追加，`REMOVE_CONFIG_FRAGMENTS` 会从最终片段中移除对应配置片段。移除只表示“不追加这个 fragment”，不会反向修改设备 `.config` 或 `compile_base.config` 中已经写明的配置。

Dockerman 源码更新和 Docker nftables 兼容补丁同样以最终生效的 `docker_deps` 片段为开关：包含该片段时执行，不包含时跳过。因此通过 `ADD_CONFIG_FRAGMENTS=docker_deps` 可以临时加入 Docker 软件包并启用补丁，通过 `REMOVE_CONFIG_FRAGMENTS=docker_deps` 可以不再追加 Docker 软件包并禁用补丁。单独调用 `wrt_core/update.sh` 时，Docker 更新和补丁默认关闭，由构建入口传入片段解析结果。

切换到 Vantage 时，同时追加 `vantage` 并移除 `istore`。要构建不含两套主题组合的固件，只移除当前默认的片段即可。iStore 商店和 Mini Disk Manager 仍随公共配置安装。

```bash
ADD_CONFIG_FRAGMENTS=vantage REMOVE_CONFIG_FRAGMENTS=istore ./build.sh S20P-WIFI-YES config_preview
```

云编译时把 `vantage` 填到 `add_fragments`、`istore` 填到 `remove_fragments`。要永久切换某个设备，在其 `.ini` 的 `CONFIG_FRAGMENTS` 将 `istore` 替换成 `vantage`，保留其他片段。

## 7. 三方插件

三方插件主要通过 feeds 机制加入，其中 small-package 源自：

```text
https://github.com/kenzok8/small-package.git
```

本仓库新增的 Wall-WRT 风格插件由 `wall_plugins` 片段控制（构建开关 `WALL_PLUGINS_ENABLED`），源码通过 `wrt_core/modules/custom_feed.sh` 的 `custom_feed_sources` 同步到 custom feed：

| 插件 | 配置项 | 源码仓库（分支 / 包路径） |
| --- | --- | --- |
| RE:HomeProxy | `luci-app-re-homeproxy` | `1andrevich/homeproxy-hiddify`（master，仓库根目录单包） |
| momo | 默认不编入；`momo` / `luci-app-momo` 两行已注释 | `nikkinikki-org/OpenWrt-momo`（main） |
| FullCombo Shark | `mihomo` + `luci-app-fchomo` | `fcshark-org/openwrt-fchomo`（master） |
| Nikki RS | `nikki-rs` + `luci-app-nikki-rs` | `CHKayanami/OpenWrt-nikki-rs`（main） |
| Honk | 由独立的 `honk` 片段负责 | `kenzok8/openwrt-honk` |
| Tailscale | `tailscale` + `luci-app-tailscale-community` | `Tokisaki-Galaxy/luci-app-tailscale-community`（master） |
| Cloudflared | `cloudflared` + `luci-app-cloudflared` | 上游源码内置 |
| AdGuardHome | `luci-app-adguardhome`（核心在 UI 内下载） | small-package |
| WireGuard | `kmod-wireguard` + `luci-proto-wireguard` + `wireguard-tools` | 源码内置 |

同时开启透明代理依赖：`dnsmasq-full`、`kmod-inet-diag`、`kmod-nft-tproxy`、`kmod-nfnetlink-queue`、`kmod-tun`、`v2ray-geoip`、`v2ray-geosite` 等（均写在 `wrt_core/deconfig/fragments/wall_plugins.config`）。

> momo 与 RE:HomeProxy 属同类透明代理，默认只编入 RE:HomeProxy。需要切换时打开 `wall_plugins.config` 中 momo 的两行 `CONFIG_PACKAGE_*=y`，并注释掉 RE:HomeProxy 对应行。Wall-WRT 对代理插件的 DNS / 启动健壮性补丁未移植（非编译必需，移植风险大于收益）。

> 构建期工具链适配：上游 `golang-values.mk` 的 `GO_DEFAULT_VERSION` 仍是 1.26，而 custom_feed 的新版本 Go 包已陆续要求 1.27（`Xray-core 26.11.9` 要求 `1.27`、`axonhub` 的 `go.mod` 目前已到 `>= 1.27.5`），只写 `PKG_BUILD_DEPENDS:=golang/host` 会解析到 `go-1.26` 并报 "requires go >= 1.27 (running go 1.26.11)"。三级适配（都在 `wrt_core/modules/package_source_updates.sh`）：`pin_custom_feed_golang_127()` 在 install feeds 前扫描整个 custom_feed，把所有仍依赖默认 `golang/host` 的 Go 包统一钉到 `golang1.27/host`（幂等、上游默认升到 1.27 后自动停用）；`bump_feed_golang_127_to_1275()` 把 immortalwrt/packages@openwrt-25.12 的 `golang1.27/Makefile` 从 1.27.4 原地升到 1.27.5（含官方 `go1.27.5.src.tar.gz` 的 PKG_HASH）——**这才是关键**：OpenWrt 编译 Go 包用的是 feed 工具链 `staging_dir/hostpkg/lib/go-1.27/bin`，与系统 Go 无关，且 `golang` 包强制 `GOTOOLCHAIN=local` 不会自动下载新版；`wrt_core/setup_ci_environment.sh` 另把 CI runner 预装的系统 Go 升到官方 1.27.5 作为兜底（longsleep PPA 常滞后）。不修 feed 工具链的话 axonhub 会报 "requires go >= 1.27.5 (running go 1.27.4)"。`feeds/packages` 的其余上游包保持原样。

相关增删和同步逻辑位于 `wrt_core/update.sh` 编排的 `wrt_core/modules/` 静态阶段。配置片段只选择 Kconfig，不负责 clone 仓库、修改 feeds 或安装 feeds。

## 8. 项目结构说明

- `build.sh`：主编译入口，负责设备选择、模式选择、配置组合、容器构建和固件收集。
- `firmware/`：完整构建后的固件输出目录，由脚本自动创建和刷新。
- `wrt_core/build_container.sh`：容器内构建入口。
- `wrt_core/update.sh`：源码更新、feeds 调整、软件包同步和补丁应用主流程。
- `wrt_core/pre_clone_action.sh`：GitHub Actions 预克隆辅助脚本。
- `wrt_core/ci/detect_upstream_changes.sh`：读取设备源码元数据、计算上游与配置指纹并生成自动构建矩阵。
- `wrt_core/compilecfg/`：设备构建元信息 `.ini`。
- `wrt_core/deconfig/`：设备和共享默认配置 `.config`。
- `wrt_core/deconfig/fragments/`：可组合配置片段。
- `wrt_core/modules/`：模块化脚本，包括仓库准备、网络重试、feeds/custom_feed、源码修正、LuCI 修正、服务修正、验证、Docker、CUPS 等静态职责模块。
- `wrt_core/patches/`：补丁、默认设置、Wi-Fi 初始化、PBR 规则和其他构建时注入文件。
- `.github/workflows/upstream_watch.yml`：定时检测 2 套保留配置（S20P 开源/闭源）的上游源码变更并自动发布。
- `.github/workflows/ci_maintenance.yml`：定期清理旧缓存、旧工作流记录和旧 Release。

## 9. OAF（应用过滤）功能使用说明

OAF（应用过滤）默认关闭。新版 OAF 使用 `fwx` 配置，首次开启流量统计时在路由器上执行：

```sh
/etc/init.d/appfilter start
uci set fwx.record.enable=1
uci commit fwx
/etc/init.d/appfilter enable
/etc/init.d/appfilter restart
```

第一条命令初始化缺失的配置。旧版如果没有 `/etc/config/fwx`，在 LuCI 的「启动项」启用 `appfilter`，再到应用过滤页面设置所需功能。

## 10. 龙物 S20P 定制说明

本节记录本仓库相对上游 `dqsq2e2/wrt_release` 的全部定制。`S20P-WIFI-YES` 的 `.ini` 默认片段为 `docker_deps,honk,istore,wall_plugins`。

### 10.1 默认网络、主机名与 WiFi 名称

| 项目 | 默认值 | 覆盖方式 | 实现位置 |
| --- | --- | --- | --- |
| LAN IP | `192.168.8.1` | 环境变量 `LAN_ADDR` | `build.sh` → `wrt_core/update.sh` → `wrt_core/modules/target_fixes.sh` 的 `update_default_lan_addr()` |
| 主机名 | `Wall-WRT` | 环境变量 `HOSTNAME_DEFAULT` | 同上，`update_default_hostname()` |
| 默认 WiFi SSID | 见下表 | 修改 `992_set-wifi-uci.sh` 顶部常量 | `wrt_core/patches/992_set-wifi-uci.sh`（uci-defaults）+ `update_default_wifi_ssid()`（闭源 mtwifi 构建期补丁） |

LAN 与主机名均在构建时修改源码树的 `package/base-files/files/bin/config_generate`（首次启动配置生成器），而不是运行时的 `/etc/config/system`——后者会被生成器在首次启动时覆盖回去。主机名替换兼容 `system.@system[-1]` 与 `system.@system[0]` 两种写法；定位不到时仅输出警告，不中断编译。

```bash
HOSTNAME_DEFAULT=MyRouter LAN_ADDR=192.168.8.1 ./build.sh S20P-WIFI-YES config_preview
```

**默认 SSID 命名**（2 套配置一致）：

| 频段 | SSID |
| --- | --- |
| 2.4G | `XWall` |
| 5G | `XWall-5G` |
| 6G（仅驱动兜底值） | `XWall-6E` |

实现分两条链路，命名值保持一致：

- **开源 mt76（`S20P-WIFI-OPEN`）**：`wrt_core/patches/992_set-wifi-uci.sh` 由 `fix_default_set()` 安装为 uci-defaults 脚本。它在 `uci commit wireless` 前用 `apply_xwall_ssid()` 遍历所有 `wifi-iface`，按 device 的 `band` 统一刷新 SSID；case 仅匹配 `clx,s20p` 与 `supergateway,s20p`。uci-defaults 只在首次启动执行一次，不会覆盖用户后续修改。
- **闭源 mtwifi（`S20P-WIFI-YES`）**：`/etc/config/wireless` 由 `mtwifi.uc` 在 hotplug 阶段生成，晚于 uci-defaults，运行时修改会被覆盖。因此 `update_default_wifi_ssid()` 在构建期 patch `package/mtk/applications/mtwifi-cfg-ucode/files/lib/wifi/mtwifi.uc` 的 `get_band_defaults()`，并兜底 patch `wifi-profile/files/mt7986/*.dat` 的 `SSID1=`（converter 会用 uci 值覆盖 dat）。该函数由 `wrt_core/update.sh` 的 `stage_pre_install_source_fixes()` 调用；无 mtwifi 源码树的另一套会静默跳过。

### 10.2 菜单汉化

`wrt_core/modules/luci_fixes.sh` 的 `apply_menu_label_overrides()` 负责三项菜单文案：**网络向导 → 向导**、**iStore → 商店**、**Docker → 容器**。菜单位置调整仍由 `update_menu_location()` 负责（Samba4 → 服务、Tailscale → VPN）。

这些名字由 LuCI controller 的 `_("...")` 作翻译键、再由 `po/zh-cn/*.po` 编译出的 `.lmo` 决定显示值，所以每组同时改 controller 的键与 po 的 `msgstr`；任一组一个文件都没命中就报错中断构建，避免静默失效。该函数在 `update.sh` 的 `stage_post_install_package_fixes()` 末尾执行——不能在 `update_menu_location()` 阶段做，因为 `update_dockerman()` 之后会删掉并重新克隆 `feeds/luci/applications/luci-app-dockerman`，且 `feeds/custom_feed` 是 src-link 符号链接，`find` 默认不跟随。

### 10.3 新增插件

见 [第 7 节](#7-三方插件)。插件源码同步、Kconfig 选择和目录校验由构建开关 `WALL_PLUGINS_ENABLED` 统一控制，该开关由 `wall_plugins` 片段触发；开启时 `custom_feed.sh` 追加 5 个新源码仓库，`verify.sh` 追加对应包目录校验。

### 10.4 云编译与发布

```bash
gh workflow run release_wrt.yml --repo fuofox/LongWu --field model=S20P-WIFI-YES
```

> 当前环境的 HTTP 代理会中断 `github.com` 的 git 连接，执行前需让 `no_proxy` / `NO_PROXY` 包含 `github.com,api.github.com,objects.githubusercontent.com,uploads.github.com`。
