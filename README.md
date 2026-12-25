# ImmortalWrt (MT7915 闭源驱动) 定制固件 — JCG Q20

> **Powered By 小赵先生**

本仓库用于通过 **GitHub Actions** 自动编译适用于 **JCG Q20（MT7621A + MT7915D）** 的 **ImmortalWrt（MT7915 闭源无线驱动 + MTK PPE/HWNAT + Argon + PassWall）** 定制固件，并自动发布至 GitHub Releases。

---

## 一、默认连接信息

| 项目 | 默认值 |
| --- | --- |
| 默认后台管理地址 | `http://192.168.6.1` |
| 子网掩码 | `255.255.255.0` |
| 默认用户名 | `root` |
| 默认密码 | `password`（ImmortalWrt 18.06 `default-settings` 默认密码；首次登录后请及时修改） |
| 默认主题 | **Argon**（`jerrykuku/luci-theme-argon` `18.06` 分支 + `luci-app-argon-config`，保留 `Bootstrap` 保底回退） |
| 默认语言 / 时区 | 简体中文（`zh_cn`） / `Asia/Shanghai (CST-8)` |

---

## 二、上游源码与内置核心组件

- **上游源码**：[`padavanonly/immortalwrt`](https://github.com/padavanonly/immortalwrt)（分支：`mt7915_mtwifi`）
- **目标平台**：`ramips/mt7621` / `jcg_q20`（`mipsel_24kc`，Linux 5.10，Lua LuCI 18.06，fw3 / iptables）
- **闭源无线与硬件加速**：
  - 内核内置 MT7915D 闭源 `mt_wifi` 无线驱动及管理界面 `luci-app-mtwifi`、`l1profile`
  - 保留 MTK PPE/HWNAT 硬件加速（`kmod-ramips_hnat` / `mtkhnat.ko`）与 `luci-app-turboacc-mtk`（仅开启 `hw_flow=1` 硬件加速）
  - **已严格禁用**主线 Flow Offloading（`kmod-ipt-offload`）与 Shortcut-FE（`kmod-fast-classifier` / `kmod-shortcut-fe*`），避免与 MTK PPE/HWNAT 冲突
- **主题与界面定制**：
  - 清理 feeds 及源码内自带的旧版 Argon，拉取适配 Lua LuCI 18.06 的 [`jerrykuku/luci-theme-argon`](https://github.com/jerrykuku/luci-theme-argon)（`18.06` 分支）与 [`jerrykuku/luci-app-argon-config`](https://github.com/jerrykuku/luci-app-argon-config)（`18.06` 分支）
  - 保留 `luci-theme-bootstrap` 作为保底回退主题
  - 在「状态 → 概览」（`admin_status/index.htm`）、Argon 页脚（`footer.htm`）、`/etc/openwrt_release` 与 `/etc/banner` 中均展示 `Powered By 小赵先生`
- **PassWall（fw3 / iptables 透明代理）**：
  - 源码来自 [`Openwrt-Passwall/openwrt-passwall`](https://github.com/Openwrt-Passwall/openwrt-passwall) 与 [`Openwrt-Passwall/openwrt-passwall-packages`](https://github.com/Openwrt-Passwall/openwrt-passwall-packages)（`main` 分支）
  - 内置 `luci-app-passwall`、`luci-i18n-passwall-zh-cn`、`dnsmasq-full`（已替换普通 `dnsmasq`）
  - 匹配 fw3 / iptables 透明代理依赖（`iptables-mod-tproxy` 含 `xt_TPROXY` + `xt_socket`、`ipset`、`ipt2socks`、`kmod-ipt-tproxy`、`kmod-ipt-nat`）
  - 内置 `xray-core`、`sing-box`、`chinadns-ng`、`geoview`、`v2ray-geoip`、`v2ray-geosite`，同时关闭 Haproxy / SmartDNS / NaiveProxy / Shadowsocks-Rust 等冗余大件以控制镜像体积适配 128 MB NAND
  - 上游自带 Go 版本为 `1.20.2`（无法编译最新 `xray-core` / `sing-box`），`diy-part2.sh` 自动将 `feeds/packages/lang/golang` 替换为 [`sbwml/packages_lang_golang`](https://github.com/sbwml/packages_lang_golang) `27.x`（Go 1.27）

---

## 三、JCG Q20 引导与 128MB NAND 闪存注意事项

1. **硬件与闪存分区布局**（参考设备树 `mt7621_jcg_q20.dts`）：
   - 处理器：MediaTek MT7621A（双核四线程 MIPS 1004Kc）+ MT7915D（AX1800 Wi-Fi 6）
   - 内存：256 MB RAM
   - 闪存：128 MB SPI-NAND
   - 分区布局：
     - `Bootloader`：`0x000000 - 0x080000`（512 KiB，只读）
     - `Config`：`0x080000 - 0x100000`（512 KiB）
     - `factory`：`0x100000 - 0x180000`（512 KiB，含无线校准与 MAC 地址，**刷机前务必完整备份！**）
     - `kernel`：`0x200000 - 0x700000`（5 MiB）
     - `ubi`：`0x700000 - 0x7f80000`（约 **120.5 MiB**；固件 `IMAGE_SIZE` 上限为 `91136k` ≈ 89 MiB，末尾保留 512 KiB BBT 坏块表）
2. **刷机与引导要求**：
   - **重要**：JCG Q20 推荐先刷入 **PB-Boot** 或兼容 `0x200000` 起始偏移且支持 5 MB Kernel + UBI 大分区的 **U-Boot**。
   - **请勿使用旧版 Breed 直接刷入 5 MB Kernel 的大分区 UBI 固件**（部分老版 Breed 默认按 4 MB Kernel 分区引导，容易导致启动失败或坏块异常）；若在 U-Boot / PB-Boot 下首次刷入，请使用 `*-jcg_q20-squashfs-factory.bin`。
   - 若设备已运行兼容分区的 OpenWrt / ImmortalWrt，可通过 LuCI 系统升级刷入 `*-jcg_q20-squashfs-sysupgrade.bin`（跨分支或首次从开源 `mt76` 切至闭源 `mt7915` 驱动时，**务必取消勾选“保留配置”**）。
   - 刷机前请核对 Release 附带的 `sha256sums.txt` 校验值。

---

## 四、触发 GitHub Actions 编译

1. 进入仓库页面点击顶部 **Actions** → 选择 **Build ImmortalWrt for JCG Q20**。
2. 点击 **Run workflow**，按需设置输入参数：
   - `publish_release`（默认 `true`）：编译完成后是否自动创建 GitHub Release 并上传固件与 `sha256sums.txt`。
   - `release_tag`（默认留空）：自定义 Release 标签名；留空时自动按 `JCG-Q20-YYYYMMDD-HHMM` 生成。
   - `ssh_debug`（默认 `false`）：是否在 `make defconfig` 校验后开启 tmate SSH 调试会话。
3. 工作流固定使用 `ubuntu-22.04` Runner 以兼容 OpenWrt 18.06 主机工具链编译环境。编译完成后，可在 **Artifacts** 或 **Releases** 页面下载固件与校验和。

---

## 五、目录结构

```text
.
├── .github/workflows/build.yml         # GitHub Actions 自动编译与发布工作流
├── configs/jcg_q20.config              # JCG Q20 精简 seed 配置（适配 128MB NAND）
├── files/etc/uci-defaults/
│   └── 99-custom-defaults              # 首次启动默认配置（IP/主题/语言/时区/HWNAT）
├── scripts/
│   ├── diy-part1.sh                    # feeds 更新前脚本（注入 PassWall feeds）
│   └── diy-part2.sh                    # feeds 安装后脚本（Go 1.27/Argon 18.06/IP/定制声明补丁）
└── README.md
```
