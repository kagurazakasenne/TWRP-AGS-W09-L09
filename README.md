# TWRP 3.7.0 for Huawei MediaPad T3 10 (AGS-W09 / AGS-L09)

华为 MediaPad T3 10（骁龙 425 / MSM8917）的 **TWRP 3.7.0 恢复镜像**，以及为此重新编译的内核与可复现的云端构建流程。

**AGS-L09（LTE 版）与 AGS-W09（WiFi 版）通用** —— 同为 MSM8917 平台，分区布局一致。
本版在 **AGS-L09 硬件**上实测通过（该机运行 AGS-W09 的 LineageOS 17.1，即已在跨型号场景验证）。

> ⚠️ 与 **AGS2-W09 / AGS2-L09（MediaPad T5，麒麟 Kirin 芯片）** 完全不兼容，刷入会变砖。请先确认你的机型。

---

## 下载

成品在 [**Releases**](../../releases/latest) 页面：

| 文件 | 说明 |
|---|---|
| `twrp-3.7.0_9-0-ags_w09.img` | 完整恢复镜像，刷入 `recovery` 分区即可 |
| `kernel-3.18.97-ags-devtmpfs.Image.gz-dtb` | 单独内核（gzip 内核 + 已适配的 DTB），供自行拼装使用 |
| `ags_w09.dtb` | 打过 `board-id` 补丁的设备树 |
| `kernel.config` | 完整内核配置，可核对所有选项 |

每个文件的 SHA256 见 Release 说明；内核配置与源码对应关系见下文「自行编译」。

---

## 刷入

**前提**：bootloader 已解锁、设备已 root（能 `su`）。

### 方式一：临时内存引导（先试，不写盘）

零风险，重启即恢复原状：

```bash
fastboot boot twrp-3.7.0_9-0-ags_w09.img
```

### 方式二：写入 recovery 分区（持久生效）

```bash
# 1. 先备份原厂 recovery（80 MB）
adb shell su -c "dd if=/dev/block/bootdevice/by-name/recovery of=/sdcard/recovery_stock.img bs=4096"

# 2. 推送并写入
adb push twrp-3.7.0_9-0-ags_w09.img /tmp/twrp.img
adb shell su -c "dd if=/tmp/twrp.img of=/dev/block/bootdevice/by-name/recovery bs=4096 conv=fsync"

# 3. 进入
adb reboot recovery
```

也可以用 TWRP 自身：**Install → Install Image → 目标分区选 Recovery**。

### 进入 recovery 的三种方式

| 场景 | 操作 |
|---|---|
| 系统正常运行 | `adb reboot recovery` |
| 已在 TWRP 中 | Reboot → Recovery |
| 关机状态 | 音量上 + 电源，开机过程持续按住 |

### 还原原厂 recovery

```bash
adb shell su -c "dd if=/sdcard/recovery_stock.img of=/dev/block/bootdevice/by-name/recovery bs=4096 conv=fsync"
```

### 救砖（黑屏、出现 `05c6:900e`）

长按电源 20 秒彻底断电，再用 **音量下 + 电源** 进 fastboot，然后 `fastboot reboot` 或写回备份。

---

## 为什么必须重编内核

原厂内核的 defconfig 里 devtmpfs 是关闭的：

```
# CONFIG_DEVTMPFS is not set
```

Android 8.1 的 init 能容忍这个缺失（退回 ueventd 手动创建 `/dev` 节点），但 **Android 9+ 的 init 在 first stage 直接挂载 devtmpfs，失败即 panic**。

TWRP 3.7.0 使用 Android 9 基线的 init，所以在原厂内核下无论怎么拼 ramdisk 都会引导失败 —— 黑屏、掉进 Qualcomm 900E 诊断模式。网上流传的「换 ramdisk 移植 TWRP」的做法在这台机器上撞的正是这堵墙。

本仓库的内核只做了一处功能改动：`CONFIG_DEVTMPFS=y`，其余与 LineageOS 17.1 移植版保持一致。

此外 DTB 的 `qcom,board-id` 需要改为 `0x1000b`（工程版 QRD aboot 报告的 SKU5），零售版的值 `0x1f55` 不会被选中。`patch_dtb.py` 负责这件事。

---

## 自行编译

不需要本地 Linux 环境——Fork 本仓库后直接在 GitHub Actions 里构建。

1. Fork 本仓库
2. 打开 **Actions** → `build-ags-w09-kernel` → **Run workflow**
3. 约 25 分钟，产物在运行记录的 **Artifacts** 里：
   - `ags-w09-kernel`：`kernel_blob`（= `Image.gz` + 补丁后的 DTB）
   - `ags-w09-diagnostics`：`kernel.config`、`ags_w09.dtb`、编译日志

### 构建做了什么

```text
actions/checkout
  → 安装依赖（gcc-multilib / libssl / bc / bison 等）
  → 拉取 aarch64-linux-android-4.9 工具链
  → clone clienthax/android_kernel_huawei_AGS-W09 @ b4cffd28 (android-7.x)
  → clone clienthax/qcom_opensource_wlan_prima
  → bash apply.sh     # 15 个补丁 + binder 回移 + 开启 CONFIG_DEVTMPFS
  → bash build.sh     # merge_msm8937_64_defconfig → Image.gz-dtb → patch_dtb.py
  → 上传 artifacts
```

### 仓库结构

```text
.github/workflows/build.yml   云端构建流程
apply.sh                      打补丁、拷 binder、改 defconfig
build.sh                      编译内核并组装 kernel_blob
patch_dtb.py                  修改 DTB 的 board-id 并注入 ramoops
patches/                      LineageOS 17.1 移植用的 15 个内核补丁
binder/                       binder 驱动回移（Android 10 用户态需要）
```

> `apply.sh` 会把 copy 进来的 binder 源码与 defconfig 统一转成 LF。上游树里部分文件带 CRLF，Kconfig 解析器遇到 `\r` 会直接崩，这一步不能省。

---

## 关于恢复镜像本身

`twrp-3.7.0_9-0-ags_w09.img` 由以下部分拼装：

- **内核**：本仓库编译产物（`kernel_blob`）
- **ramdisk**：取自同为 MSM8917 的小米红米 5A（官方 TWRP `3.7.0_9-0-riva`，SHA256 已与官方清单核对一致），替换为 AGS 的设备配置：
  - `/etc/twrp.fstab` 与 `/etc/recovery.fstab` 换成 AGS 版本（38 项），`/data` 为 **f2fs**（捐赠机型是 ext4，直接使用会挂载失败）
  - 补入 `modemst1/2`（EFS，含 IMEI 与射频校准）、`modem`、`fsg`、`oeminfo`
  - 修正原厂分区表的三处笔误：`bootdail_info`→`bootfail_info`、`modemmst1`→`modemst1`、`msasp`→`msadp`；`/sbl1` 原误指向 `devinfo`，已纠正
  - 移除 `/product`（该分区未格式化，系统也未使用）
  - 设备标识改为 `ags_w09` / `AGS-W09` / `HUAWEI`，界面与备份路径不再显示小米机型

### 已知限制

- TWRP 主题按 720×1280 竖屏设计，在本机 800×1280 上自动缩放至 0.74 倍，布局正常、字号略小
- TWRP 自身不含 `mkfs.f2fs` / `fsck.f2fs`，不要用它对 `/data` 做格式化或修复；挂载与备份还原正常
- AGS-L09 的 LTE 基带在 W09 的 ROM 下不可用（ROM 不含电信配置），与本恢复镜像无关
- 首次进入建议在 Settings 关闭 "Prompt to install TWRP app"

### 验证记录

| 项目 | 结果 |
|---|---|
| 内核横幅 | `3.18.97-gb4cffd28-dirty (builder@lineageos)` |
| `CONFIG_DEVTMPFS` | `y` |
| DTB `qcom,board-id` | `0x1000b`，`msm-id` 含 `0x12f`(8917) / `0x134`(8937) |
| TWRP 版本 | `3.7.0_9-0` |
| `/data` 挂载 | f2fs，23.4 GB，读写正常 |
| `/sdcard` | 已绑定 `/data/media/0` |
| 分区识别 | 62 个分区，fstab 38 项，无挂载失败 |
| 写入校验 | 回读整分区 MD5 与源文件一致 |
| 冷启动 | 重启后从分区正常进入 TWRP |
| 日常入口 | 系统内 `adb reboot recovery` 正常进入 |

---

## 鸣谢

- [clienthax](https://github.com/clienthax) —— AGS-W09 内核源码与 prima 无线驱动
- [gabin8](https://github.com/gabin8) —— [LineageOS 17.1 移植](https://github.com/gabin8/LineageOS-17.1-HUAWEI-MediaPad-T3-10)，本仓库的补丁系列与 DTB 处理方式均来自该工程
- [Team Win Recovery Project](https://twrp.me) —— TWRP 本体
- 小米红米 5A（`riva`）的 TWRP 维护者 —— 提供了同平台的 ramdisk 基础

## 许可

- 内核源码：**GPL-2.0**（派生自 Linux kernel 与上述工程）
- 本仓库的构建脚本与文档：**GPL-2.0**
- TWRP 相关组件遵循其原始许可（GPLv3 及组件各自许可）

详见 [LICENSE](LICENSE)。

---

**免责声明**：刷机有风险。请务必先备份 `recovery`、`boot` 分区。作者不对任何设备损坏、数据丢失负责。
