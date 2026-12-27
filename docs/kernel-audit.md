# Q8B 内核配置 / 启动参数审计（对照官方 PVE arm64 内核）

对比对象：
- Q8B：Armbian `7.3.6-edge-sc8280xp`（`/boot/config-7.3.6-edge-sc8280xp`）
- 官方：PVE `7.0.14-36-pve`（`research/tmp/pve-arm64-iso/config-7.0.14-36-pve`）

## 结论摘要

| 项目 | Q8B (Armbian) | 官方 PVE arm64 | 影响 |
|---|---|---|---|
| `CONFIG_KVM` | y | y | 正常，EL2 下 `/dev/kvm` 可用 |
| `CONFIG_VHOST` / `VHOST_NET` / `VHOST_SCSI` / `VHOST_VSOCK` | **未设置**（`CONFIG_VHOST_MENU` 未开） | m | **无 vhost 加速**：virtio-net 走 QEMU 用户态，VM 网络可用但性能略低 |
| `CONFIG_TUN` | m（已加载） | y | 正常，VM tap 网络可用 |
| `CONFIG_VFIO` / `VFIO_PCI` | y | m | PCIe 直通可用（内置） |
| `CONFIG_VFIO_PLATFORM` | n | m | 平台设备直通不可用（Q8B 上非必需） |
| `CONFIG_VIRTIO_PCI` / `VIRTIO_NET` / `SCSI_VIRTIO` | 未设置/未设置/n | y/y/y | **宿主机不需要**；但该内核不能作为虚拟机 guest 内核使用 |
| `CONFIG_OVERLAY_FS` | m | m | LXC 正常 |
| `CONFIG_CGROUPS` / `CGROUP_BPF` / `CGROUP_PIDS` / `CGROUP_DEVICE` / `SECCOMP` | y | y | LXC 正常 |
| `CONFIG_NF_TABLES` / `NFT_CT` / `NFT_NAT` / conntrack | m | m | PVE 防火墙可用 |
| `CONFIG_BRIDGE` / `LLC` | y | y | vmbr0 正常 |
| `CONFIG_DM_THIN_PROVISIONING` / `PERSISTENT_DATA` | m | m | local-lvm thin pool 正常（已加载） |
| `CONFIG_BLK_DEV_NBD` / `LOOP` / `NVME` / `EXT4` | m / y / y / y | m / y / y / y | 正常 |
| `CONFIG_ZFS` | 无 | 无（PVE 单独提供 zfs 模块） | **ZFS 不可用**（需另编 zfs 模块） |
| `CONFIG_PREEMPT` | `PREEMPT=y` + `PREEMPT_DYNAMIC` | `PREEMPT_LAZY=y` + `PREEMPT_DYNAMIC` | Q8B 默认 full preempt；可用 `preempt=voluntary` 启动参数调整（如追求吞吐） |
| `CONFIG_HZ` | 1000（同官方） | 1000 | — |
| `CONFIG_ARM64_VA_BITS` | 48 | 48 | — |
| `CONFIG_MODULE_SIG` | n | y | 无模块签名校验（不影响使用） |
| `CONFIG_IKCONFIG` | y | n | 有 `/proc/config.gz`，便于审计 |

## 启动参数审计

Q8B 的 cmdline：`console=tty0 console=ttyMSM0,115200n8 clk_ignore_unused pd_ignore_unused pcie_aspm=off panic=15`

- `console=tty0` 在前、`console=ttyMSM0,115200n8` 在后：内核日志同时输出到屏幕与串口（`ttyMSM0` 为最后一个 console，用户态也用它）
- `clk_ignore_unused` / `pd_ignore_unused`：SC8280XP 上避免未用时钟/电源域被关（Q8B 必需）
- `pcie_aspm=off`：解决 NVMe/PCIe 链路掉线（本机 nvme1 仍掉线，属硬件/固件层）
- `panic=15`：panic 后 15 秒自动重启，配合一次性 `grub-reboot` 实现自动回退
- **发现的问题**：安装后系统 GRUB 条目里 cmdline **重复两遍**。原因：安装器生成的
  `/etc/default/grub.d/installer.cfg` 把安装器内核 cmdline 追加到 `GRUB_CMDLINE_LINUX`，
  而 BSP 的 `99-q8b.cfg` 又设置了 `GRUB_CMDLINE_LINUX_DEFAULT`（且 `99-` 排在 `installer.cfg` 之前）。
  已在 1.1.0 改为 `zz-q8b.cfg`（排在 `installer.cfg` 之后）并显式清空 `GRUB_CMDLINE_LINUX`，`update-grub` 后不再重复。

## 优化建议（需要重编内核才能实现，已作为上游项记录）

> 可直接使用的配置片段：`patches/kernel/q8b-pve.config.fragment`（合并进内核 config 后重编）。
> 运行时无需重编的折中：启动参数加 `preempt=voluntary`（内核已开 PREEMPT_DYNAMIC）。

1. 在 Armbian/Radxa 内核配置中启用：
   `CONFIG_VHOST_MENU=y`、`CONFIG_VHOST=m`、`CONFIG_VHOST_NET=m`、`CONFIG_VHOST_VSOCK=m`、`CONFIG_VHOST_SCSI=m`
   （VM 网络/块设备加速；PVE 官方内核即如此）
2. 可选：`CONFIG_VIRTIO_PCI=y`、`CONFIG_VIRTIO_NET=y`、`CONFIG_SCSI_VIRTIO=y`、`CONFIG_VIRTIO_BLK=y`
   让该内核也能作为 guest 内核（便于在 Q8B 上嵌套/测试）
3. 可选：`CONFIG_PREEMPT_LAZY`（贴近 PVE 官方）或保持默认并在 cmdline 加 `preempt=voluntary`
4. 内核包版本号改为 `-pve` 后缀（`7.3.6-1-pve` 形式），即可去掉安装器正则补丁
5. ZFS：另行构建 zfs 模块（需匹配 7.3.6 内核），或安装时使用 ext4/LVM

## 已通过启动参数/配置规避的问题

- 安装阶段必须用 EL1 DTB（`efivarfs` 在 EL2 不可用 → 安装器会中止）
- 运行时用 EL2 DTB（`/chosen/radxa,enable-kvm = <1>`）获得 `/dev/kvm`
- `nvme1` 掉线：`pcie_aspm=off` 已加，仍存在（硬件/固件层，非内核参数可解）
