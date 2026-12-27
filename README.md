# Radxa Dragon Q8B × Proxmox VE arm64（原生 BSP ISO）

在 **Radxa Dragon Q8B**（基于 Qualcomm Snapdragon 8cx Gen 3 / SC8280XP 平台）上运行
**Proxmox VE arm64** 的原生 BSP 方案：以官方 PVE arm64 ISO 为底，替换为 Q8B 可用的
Armbian/Radxa `7.3.6-edge-sc8280xp` 内核，补齐 Q8B 的 DTB / 固件 / GRUB 配置，
并修补 PVE 安装器与 initrd，使其可以在 Q8B 上完整安装。

| 项目 | 内容 |
|---|---|
| 硬件 | Radxa Dragon Q8B（Qualcomm Snapdragon 8cx Gen 3 / SC8280XP，8 核 4×Cortex-X1C + 4×Cortex-A78C，30 GB LPDDR5X，双 2.5GbE TC956x，NVMe） |
| 内核 | `7.3.6-edge-sc8280xp`（Armbian 内核重打包，含 Q8B DTS/驱动） |
| PVE | 官方 arm64 包（9.3 起） |
| 架构 | arm64，UEFI + device tree（非 ACPI） |
| 虚拟化 | EL2 启动，`/dev/kvm` 可用，已实测 KVM 启动 Debian 13 arm64 虚拟机 |
| ISO | 由 GitHub Actions 自动构建，见 Releases |

## 自动构建（拉取最新官方 ISO → 打补丁 → 打包 → 发布）

`.github/workflows/build-iso.yml`（手动触发 / 每周一 03:00 UTC 定时 / 推 `v*` tag）：

1. **自动拉取最新官方 PVE arm64 ISO**：从 Proxmox 下载页解析 `proxmox-ve_<版本>-arm64.iso` 的最新版本，
   下载并用官方 `.sha256` 校验
2. 拉取 Q8B 内核 deb（自动从已有 Release 资产里找 `proxmox-kernel-*-q8b-pve_*.deb`，也可用 `kernel_deb_url` 指定）
3. `scripts/build-iso-ci.sh`：
   - 用 `xorriso` 解出 ISO 树（无需 loop 挂载）
   - 解包 `pve-installer.squashfs`，`patches/installer/patch-installer.py` 改 `Install.pm`
     （接受 `7.3.6-edge-sc8280xp` 内核名 + `grub-install --no-nvram`），重新打包
   - 重建 initrd：换 7.3.6 模块 + Q8B 固件，`patches/initrd/patch-initrd.py` 改 `/init`
     （模块复制进安装器环境 + `modprobe tc956x_pci / dwmac_tc956x`）
   - 替换 `/boot/linux26`、`/boot/initrd.img`、`/boot/grub/grub.cfg`（Radxa Dragon Q8B 条目用 EL1 DTB）、`/boot/q8b/*.dtb`
   - `/proxmox/packages`：删官方 3 个内核 deb，放我们的 4 个（kernel、meta、default-kernel meta、`q8b-pve-bsp`）
   - `xorriso` 出 ISO + sha256
4. 发布 GitHub Release：tag `v<PVE 版本>`，含 ISO、sha256、全部 deb

## 仓库结构

```
dtb/                       Q8B 的 EL1 原始 DTB 与 EL2 DTB（/chosen/radxa,enable-kvm = <1>）
firmware/                  Q8B 固件（ADSP/CDSP/GPU/VPU、radxa/dragon-q8b）
patches/
  installer/patch-installer.py   PVE 安装器补丁（内核版本正则 + --no-nvram）
  initrd/patch-initrd.py         initrd 补丁（模块复制到安装器环境 + tc956x 网卡预加载）
  metrics/                       PVE Web UI/API 硬件监控补丁（CPU/GPU 占用、频率、温度、CPU 型号）
  bsp/zz-q8b.cfg                 GRUB 内核命令行（去重 + AppArmor lsm）
  kernel/q8b-pve.config.fragment 推荐的内核配置片段（vhost-net/virtio/vfio_platform，供日后重编内核）
scripts/
  build-iso-ci.sh           构建脚本（CI 与本地通用）：自动拉取最新 ISO → 补丁 → 出 ISO
  build-debs.sh / build-final-iso.sh / build-iso.sh   Q8B 本机（Armbian）上的原始构建脚本
  09_q8b_dtb                 GRUB 钩子：为每个内核生成带 devicetree 的启动项
  grub.cfg.q8b               ISO 的 GRUB 菜单（Radxa Dragon Q8B Serial / Graphical / Automated）
  q8b-bsp-postinst / q8b-kernel-postinst / q8b-kernel-postrm / q8b-metrics.service
docs/test-report.md        真机功能测试报告
docs/kernel-audit.md       内核配置与官方 PVE arm64 内核的对比审计
.github/workflows/build-iso.yml   GitHub Actions：自动拉取最新官方 ISO → 构建 → 发布 Release
```

## ISO 相对官方 PVE arm64 ISO 的改动

1. `/boot/linux26` = Q8B BSP 内核 `7.3.6-edge-sc8280xp`（EFI zboot）
2. `/boot/initrd.img` = 用 7.3.6 模块 + Q8B 固件重建的 PVE initrd，另加两个补丁：
   - 把 `/lib/modules` 复制进安装器环境（安装器自带 squashfs 只有官方 7.0.14 模块）
   - 切根前 `modprobe tc956x_pci / dwmac_tc956x`，保证安装器环境 eth0/eth1 就绪
3. `/boot/grub/grub.cfg` 新增 3 个 **Radxa Dragon Q8B** 启动项（Serial / Graphical / Automated），
   使用 **EL1 原始 DTB**（`/boot/q8b/sc8280xp-radxa-dragon-q8b.dtb`）
4. `/boot/q8b/`：`sc8280xp-radxa-dragon-q8b.dtb`（EL1）与 `...-el2.dtb`（EL2，KVM）
5. `/proxmox/packages/`：移除官方 3 个内核 deb，加入 4 个自建 deb：
   - `proxmox-kernel-7.3.6-edge-sc8280xp-q8b-pve_7.3.6-1q8b1_arm64.deb`
   - `proxmox-kernel-7.3.6_7.3.6-1q8b1_all.deb`
   - `proxmox-default-kernel_2.1.0+q8b1_all.deb`
   - `q8b-pve-bsp_1.2.1_arm64.deb`（DTB、GRUB 钩子、固件、串口 getty、硬件监控补丁、AppArmor lsm cmdline）
6. 安装器补丁（`pve-installer.squashfs` 内的 `Proxmox/Install.pm`）：
   - 内核版本正则增加 `edge-sc8280xp` 分支（否则 99% 报 `unable to detect kernel version`）
   - `grub-install` 加 `--no-nvram`（依赖 ESP 的 `\EFI\BOOT\BOOTAA64.EFI`，固件的 “UEFI NVMe Disk” 条目引导）

## 安装步骤

1. 写 U 盘：`dd if=pve-q8b-<版本>-arm64.iso of=/dev/sdX bs=4M status=progress conv=fsync`（不要用 Ventoy）
2. 启动后选 **Install Proxmox VE (Radxa Dragon Q8B, Serial Console)**（串口 `ttyMSM0` 115200，40-pin Pin6/8/10）或 **Radxa Dragon Q8B, Graphical**
3. 安装器在 **EL1** 下运行（`efivarfs` 可用）；装好的系统默认用 **EL2** DTB 启动（`/dev/kvm` 可用）
4. 文件系统选 **ext4**（默认 LVM）；**不要选 ZFS**（内核未编 ZFS）
5. 首次登录：`https://<IP>:8006`（`root@pam`）

## 硬件监控（PVE Web UI 节点 Summary 页）

`q8b-pve-bsp` 在节点 **Summary** 页面底部显示“Radxa Dragon Q8B 硬件监控”：

| 指标 | 来源 |
|---|---|
| CPU 型号 | `Qualcomm Snapdragon 8cx Gen 3 (SC8280XP)` — 4×Cortex-A78C + 4×Cortex-X1C（替代默认的 “ARM part 0xd4b”） |
| CPU 使用率 | PVE `/nodes/{node}/status` 的 `cpu` |
| CPU 频率（平均 / 最大） | `/sys/devices/system/cpu/cpu*/cpufreq/scaling_cur_freq` / `cpuinfo_max_freq` |
| CPU 温度 | hwmon `cpuN_*_thermal` / `cpuss*_thermal` 最大值 |
| GPU 使用率 | devfreq `3d00000.gpu` 的 `trans_stat` 时间分布估算 |
| GPU 频率（当前 / 最大） | devfreq `3d00000.gpu/cur_freq` / `max_freq` |
| GPU 温度 | hwmon `gpuss*_thermal` 最大值 |

实现：`/nodes/{node}/status` 增加 `q8b` 字段并把 `cpuinfo.model` 换成官方 SoC 名（`PVE/Q8B/Metrics.pm` +
`patches/metrics/apply-metrics.sh`），前端 `pve-q8b-metrics.js`（由 `index.html.tpl` 加载）向
`PVE.node.StatusView.prototype.items` 追加一个 5 秒轮询的面板。

## 已知限制

- **EL2 下 `efivarfs` 不可用**（内核禁用 EFI runtime）：安装器必须在 EL1 运行（ISO 已如此配置）。
- **ZFS 未启用**：安装选 ext4/LVM（或 XFS）。
- **无 `vhost-net`**：Armbian 内核 `CONFIG_VHOST_MENU` 未开启，virtio-net 走 QEMU 用户态（可用，性能略低）。
- **AppArmor**：Armbian 内核默认 `CONFIG_LSM` 不含 apparmor；BSP 的 `zz-q8b.cfg` 在 cmdline 加
  `lsm=landlock,lockdown,yama,integrity,bpf,apparmor` 启用它（已在 Q8B 内核上验证 enabled=Y）。
  未启用时 `pct set --dev0` 会报 `failed to change apparmor profile`，可手动编辑 `/etc/pve/lxc/<id>.conf`
  加 `dev0: /dev/dri/renderD128,...` 绕过。
- **NPU**：CDSP/ADSP remoteproc 在 EL2 下初始化失败（`qcom_q6v5_pas error -22`），无 `/dev/fastrpc-*` 设备，
  NPU 暂不可用（GPU 可用，见测试报告）。
- **arm64 虚拟机**：必须 `bios: ovmf` + `efidisk0`；光驱/cloud-init 不能用 `ide2`（用 `scsi1`）；
  cloud-init 的 `cipassword` 不开 `ssh_pwauth`。
- **Windows 11 ARM64**：可建 VM（OVMF + TPM 2.0 + SATA 系统盘 + `vga=virtio`），ISO 需挂 `scsi1`
  （AHCI CD 在 AAVMF 下不能启动），但当前 PVE 的 `pve-edk2-firmware 4.2026.08` AAVMF 下
  Windows bootmgr 会在接管后卡死（CPU 空转、PC 固定，见 docs/test-report.md §7，同类问题 UTM #7850）；
  换旧版 AAVMF 或换媒体版本可能绕过，尚未验证。
- 本机 `nvme1`（原 Windows 盘）在 PCIe 枚举时掉线，与 ISO 无关。

## 测试

见 [docs/test-report.md](docs/test-report.md) 与 [docs/kernel-audit.md](docs/kernel-audit.md)。

## 许可

AGPL-3.0（与 Proxmox VE 一致）。内核与 Armbian 补丁来自各自上游，遵循其原许可。
