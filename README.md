# Radxa Dragon Q8B × Proxmox VE 9.3 arm64（原生 BSP ISO）

在 **Radxa Dragon Q8B**（Qualcomm SC8280XP）上运行 **Proxmox VE 9.3 arm64** 的原生 BSP 方案：
以官方 PVE 9.3 arm64 ISO 为底，替换为 Q8B 可用的 Armbian/Radxa 7.3.6-edge-sc8280xp 内核、
补齐 Q8B 的 DTB / 固件 / GRUB 配置，并修补 PVE 安装器与 initrd，使其可以在 Q8B 上完整安装。

| 项目 | 内容 |
|---|---|
| 硬件 | Radxa Dragon Q8B（SC8280XP，8×Cortex-X4/A720，30 GB LPDDR5X，双 2.5GbE TC956x，NVMe） |
| 内核 | `7.3.6-edge-sc8280xp`（Armbian 内核重打包，含 Q8B DTS/驱动） |
| PVE | 9.3.0 / pve-manager 9.3.1（官方 arm64 包） |
| 架构 | arm64，UEFI + device tree（非 ACPI） |
| 虚拟化 | EL2 启动，`/dev/kvm` 可用，已实测 KVM 启动 Debian 13 arm64 虚拟机 |
| ISO | `pve-q8b-9.3-arm64.iso`（见 GitHub Releases） |

## 发布（GitHub Releases）

- **ISO**：[`v0.1.0`](https://github.com/LyricMay/radxa-dragon-q8b-pve/releases/tag/v0.1.0)（在 Q8B 本机构建的 ISO，SHA256 `50ec17e1…`）
- **CI 自动构建**：[`build-6`](https://github.com/LyricMay/radxa-dragon-q8b-pve/releases/tag/build-6)（GitHub Actions 从官方 ISO + 内核 deb 自动构建，SHA256 见该 Release）
- **内核包**：[`kernel-7.3.6-1q8b1`](https://github.com/LyricMay/radxa-dragon-q8b-pve/releases/tag/kernel-7.3.6-1q8b1)（`proxmox-kernel-7.3.6-edge-sc8280xp-q8b-pve_7.3.6-1q8b1_arm64.deb`）
- 自动构建：`workflow_dispatch` 或推送 `v*` tag → 下载官方 ISO（校验 SHA256）+ 内核 deb → 打补丁 → 出 ISO + 3 个 deb + sha256 → 发布 Release

## 仓库结构

```
dtb/                       Q8B 的 EL1 原始 DTB 与 EL2 DTB（/chosen/radxa,enable-kvm = <1>）
firmware/                  Q8B 固件（ADSP/CDSP/GPU/VPU、radxa/dragon-q8b）
patches/
  installer/patch-installer.py   PVE 安装器补丁（内核版本正则 + grub-install --no-nvram）
  initrd/patch-initrd.py         initrd 补丁（模块复制到安装器环境 + tc956x 网卡预加载）
  metrics/                       PVE Web UI/API 硬件监控补丁（CPU/GPU 占用、频率、温度）
  bsp/zz-q8b.cfg                 GRUB 内核命令行（避免重复）
scripts/
  build-iso-ci.sh          通用构建脚本（CI 用）：拉取官方 ISO + 内核 deb → 打补丁 → 出 ISO
  build-debs.sh / build-final-iso.sh / build-iso.sh   在 Q8B 本机（Armbian）上构建用的原始脚本
  09_q8b_dtb                GRUB 钩子：为每个内核生成带 devicetree 的启动项
  q8b-bsp-postinst / q8b-metrics.service / q8b-kernel-postinst / q8b-kernel-postrm
docs/test-report.md        Q8B 真机功能测试报告
docs/kernel-audit.md       内核配置与官方 PVE arm64 内核的对比审计
.github/workflows/build-iso.yml   GitHub Actions：自动拉取 → 构建 → 发布 Release
```

## ISO 相对官方 PVE 9.3 arm64 ISO 的改动

1. `/boot/linux26` = Q8B BSP 内核 `7.3.6-edge-sc8280xp`（EFI zboot）
2. `/boot/initrd.img` = 用 7.3.6 模块 + Q8B 固件重建的 PVE initrd，另加两个补丁：
   - 把 `/lib/modules` 复制进安装器环境（安装器自带 squashfs 只有官方 7.0.14 模块）
   - 切根前 `modprobe tc956x_pci / dwmac_tc956x`，保证安装器环境 eth0/eth1 就绪
3. `/boot/grub/grub.cfg` 新增 3 个 Q8B 启动项（Serial / Graphical / Automated），
   使用 **EL1 原始 DTB**（`/boot/q8b/sc8280xp-radxa-dragon-q8b.dtb`）
4. `/boot/q8b/`：`sc8280xp-radxa-dragon-q8b.dtb`（EL1）与 `...-el2.dtb`（EL2，KVM）
5. `/proxmox/packages/`：移除官方 3 个内核 deb，加入 4 个自建 deb：
   - `proxmox-kernel-7.3.6-edge-sc8280xp-q8b-pve_7.3.6-1q8b1_arm64.deb`
   - `proxmox-kernel-7.3.6_7.3.6-1q8b1_all.deb`
   - `proxmox-default-kernel_2.1.0+q8b1_all.deb`
   - `q8b-pve-bsp_1.1.0_arm64.deb`（DTB、GRUB 钩子、固件、串口 getty、硬件监控补丁）
6. 安装器补丁（`pve-installer.squashfs` 内的 `Proxmox/Install.pm`）：
   - 内核版本正则增加 `edge-sc8280xp` 分支（否则 99% 报 `unable to detect kernel version`）
   - `grub-install` 加 `--no-nvram`（依赖 ESP 的 `\EFI\BOOT\BOOTAA64.EFI`，固件的 “UEFI NVMe Disk” 条目引导）

## 安装步骤

1. 写 U 盘：`dd if=pve-q8b-9.3-arm64.iso of=/dev/sdX bs=4M status=progress conv=fsync`（不要用 Ventoy）
2. 启动后选 **Install Proxmox VE (Q8B, Serial Console)**（串口 `ttyMSM0` 115200，40-pin Pin6/8/10）或 **Q8B, Graphical**
3. 安装器在 **EL1** 下运行（`efivarfs` 可用）；装好的系统默认用 **EL2** DTB 启动（`/dev/kvm` 可用）
4. 文件系统选 **ext4**（默认 LVM）；**不要选 ZFS**（内核未编 ZFS）
5. 首次登录：`https://<IP>:8006`（`root@pam`）

## 已知限制

- **EL2 下 `efivarfs` 不可用**（内核禁用 EFI runtime）：安装器必须在 EL1 运行（ISO 已如此配置）；
  装好后的系统在 EL2 下 efivarfs 不可用，但 PVE 服务正常。
- **ZFS 未启用**：安装选 ext4/LVM（或 XFS）。
- **无 `vhost-net`**：Armbian 内核 `CONFIG_VHOST_MENU` 未开启，虚拟机 virtio-net 走 QEMU 用户态
  （可用，性能略低）。要开启需从源码重编内核（见 `docs/kernel-audit.md`）。
- **内核名不是 `-pve` 后缀**：安装器已打补丁；长期建议以 `-pve` 后缀从源码构建内核。
- **EL2 下 DSP/风扇/音频**：`qcom_q6v5_pas`（-22）、`qcom-iris`（-12）属预期；风扇/音频/VPU 需 `qebspil` 预加载（未集成）。
- **arm64 虚拟机注意事项**（PVE 9.3 arm64 的坑，详见测试报告）：
  - 必须 `bios: ovmf` + `efidisk0`（`qm create` 默认 `bios=seabios`，会导致 VM 空转）
  - 光驱 / cloud-init 盘不能用 `ide2`（arm64 `virt` 机器没有 IDE 总线）→ 用 `scsi1`
  - cloud-init 的 `cipassword` 不会自动开 `ssh_pwauth`；Debian cloud 镜像默认 `PermitRootLogin prohibit-password`，
    需要自定义 cloud-init（`ssh_pwauth: true`）或 `--cicustom`
- 本机 `nvme1`（原 Windows 盘）在 PCIe 枚举时掉线，与 ISO 无关。

## 硬件监控（PVE Web UI 节点首页）

`q8b-pve-bsp` 1.1.0 起在节点 **Summary** 页面底部显示一块“Q8B 硬件监控”：

| 指标 | 来源 |
|---|---|
| CPU 使用率 | PVE `/nodes/{node}/status` 的 `cpu` |
| CPU 频率（平均 / 最大） | `/sys/devices/system/cpu/cpu*/cpufreq/scaling_cur_freq` |
| CPU 温度 | hwmon `cpuN_*_thermal` / `cpuss*_thermal` 最大值 |
| GPU 使用率 | devfreq `3d00000.gpu` 的 `trans_stat` 时间分布估算（非空闲频点时间占比） |
| GPU 频率（当前 / 最大） | devfreq `3d00000.gpu/cur_freq` / `max_freq` |
| GPU 温度 | hwmon `gpuss*_thermal` 最大值 |

实现：`/nodes/{node}/status` 增加 `q8b` 字段（`PVE/Q8B/Metrics.pm`），前端 `pve-q8b-metrics.js`
（由 `index.html.tpl` 加载）向 `PVE.node.StatusView.prototype.items` 追加一个 5 秒轮询的面板。
独立安装：`bash patches/metrics/install-metrics.sh`（在 PVE 宿主机上）。

## 构建

### PVE 源码构建（`.github/workflows/build-from-source.yml`）

在 arm64 Debian 13（trixie）容器里从 Proxmox 的 git 源码构建带 Q8B 补丁的 PVE 包，再用它们出 ISO：

1. `scripts/build-pve-from-source.sh`
   - 加 Proxmox 官方源（`pve` + `devel`）并安装构建依赖
   - **pve-manager**（`proxmox/pve-manager` @ `ca3bcb0f…` = 9.3.1）：`patches/pve-manager/apply-source-patch.py`
     打补丁（新增 `PVE/Q8B/Metrics.pm`、`PVE/API2/Nodes.pm` 的 `q8b` 字段、`www/manager6/q8b-metrics.js`
     并加入 `JSSRC`，编进 `pvemanagerlib.js`），`make deb` 出 `pve-manager_9.3.1_all.deb`
   - **proxmox-installer**（`proxmox/pve-installer` master = 9.2.14）：`patches/pve-installer/apply-source-patch.py`
     给 `Proxmox/Install.pm` 打内核版本正则 + `--no-nvram` 补丁，`make deb` 出
     `proxmox-installer_9.2.14_arm64.deb`（含 `proxmox-auto-install-assistant`、`proxmox-first-boot`）
2. `scripts/build-iso-ci.sh`（`PVE_SRC_DEBS` 指向上面产出的 deb）
   - `/proxmox/packages` 里的 `pve-manager`、`proxmox-first-boot` 换成源码构建的 deb
   - `pve-installer.squashfs` 用源码构建的 `proxmox-installer` deb 覆盖安装器环境（`Install.pm` 即源码补丁版）
   - 其余步骤（内核、initrd、grub、BSP deb、xorriso）同快速路径
3. 发布 Release（tag `pve-src-N`，含 ISO + sha256 + 全部 deb）

> 说明：`build-iso.yml` 是“官方 PVE 二进制包 + 已构建内核 deb”的快速路径（约 4 分钟）；
> `build-from-source.yml` 是 PVE 源码路径（约 15–25 分钟，含 Rust 编译）。两条路径产出结构相同的 ISO。
> 内核仍来自 Armbian 7.3.6-edge-sc8280xp 源码（`scripts/build-kernel-from-source.sh`，因为 PVE 官方 arm64 内核不支持 Q8B 的 DT/TC956x）。

### 内核源码构建（`scripts/build-kernel-from-source.sh`）

1. 拉取 `armbian/build`（默认固定到 2026-11-22 的 commit `c5a7ea8e…`，此时 `edge` = `7.3.6-edge-sc8280xp`）
2. 把 `patches/kernel/q8b-pve.config.fragment`（vhost-net / virtio / vfio_platform）追加进 `config/kernel/linux-sc8280xp-edge.config`
3. 运行 `./compile.sh kernel BOARD=radxa-dragon-q8b BRANCH=edge RELEASE=trixie KERNEL_CONFIGURE=no`
4. `scripts/repack-kernel-deb.sh` 把产出的 `linux-image-edge-sc8280xp` + `linux-dtb-edge-sc8280xp` deb 重打包为
   `proxmox-kernel-7.3.6-edge-sc8280xp-q8b-pve_7.3.6-1q8b1_arm64.deb`

- **CI（GitHub Actions）**：`.github/workflows/build-iso.yml`
  - 触发：`workflow_dispatch` 或推送 `v*` tag
  - 拉取官方 `proxmox-ve_9.3-1-arm64.iso`（校验 SHA256）与 Q8B 内核 deb（Release 资产），
    运行 `scripts/build-iso-ci.sh` 生成 ISO + 3 个 deb + sha256，发布为 GitHub Release
  - 依赖：`xorriso squashfs-tools zstd cpio dpkg-dev curl`
- **本地（Q8B 的 Armbian 上）**：`scripts/build-debs.sh` → `scripts/build-final-iso.sh`
  （需要 `/root/q8b-pve/iso/pve-9.3-arm64.iso`、`/root/q8b-pve/work/{iso-tree,initrd-new}` 等中间目录）

## 测试

见 [docs/test-report.md](docs/test-report.md) 与 [docs/kernel-audit.md](docs/kernel-audit.md)。
已真机验证：安装器全流程 100%、安装后 PVE 启动、EL2 + `/dev/kvm`、Debian 13 arm64 虚拟机（cloud-init + SSH）、
LXC 容器、快照、vzdump 备份、API token、Web UI 8006。

## 许可

AGPL-3.0（与 Proxmox VE 一致）。内核与 Armbian 补丁来自各自上游，遵循其原许可。
