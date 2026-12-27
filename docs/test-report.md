# Q8B PVE 9.3 arm64 功能测试报告

测试日期：2026-12-27　硬件：Radxa Dragon Q8B（192.168.31.207 / 安装后 192.168.31.250）
系统：Proxmox VE 9.3.0（pve-manager 9.3.1），内核 `7.3.6-edge-sc8280xp`，`CPU: All CPU(s) started at EL2`

> 说明：安装验证使用 `qemu-nbd` 把 80G 的 `nbd-target.img` 作为安装目标盘（不动板载 Armbian 分区），
> 装好的系统通过一个临时包装 initrd（映射镜像内的 LVM 并 switch_root）启动，用于验证安装产物。
> 真实磁盘安装由固件直接引导 ESP 的 GRUB，不需要包装 initrd。

## 1. 安装器（真机，NBD 目标盘）

| 项目 | 结果 |
|---|---|
| 安装器环境网卡 | 7.3.6 模块复制 + `tc956x_pci/dwmac_tc956x` 预加载后 eth0/eth1 出现 |
| 包安装/配置 | 537 个包完成，含 `proxmox-ve 9.3.0`、`proxmox-kernel-7.3.6 7.3.6-1q8b1`、`proxmox-default-kernel 2.1.0+q8b1`、`q8b-pve-bsp 1.0.0` |
| 进度 | 99% `make system bootable` → 100% `installation finished` |
| 目标系统 | LVM：`pve/root` 29.87G、`pve/data` thin 29.75G、`pve/swap` 8G；占用 9.6G |
| GRUB | `/boot/grub/grub.cfg` 生成成功，条目含 `devicetree /boot/q8b/sc8280xp-radxa-dragon-q8b-el2.dtb`；PVE GRUB 带 `fdt.mod` |
| ESP | `EFI/proxmox/{grubaa64.efi,shimaa64.efi,...}`、`EFI/BOOT/BOOTAA64.EFI` |
| 安装器补丁 | 内核版本正则 + `grub-install --no-nvram`（已验证生效） |

## 2. 安装后的 PVE 启动

| 项目 | 结果 |
|---|---|
| `uname -r` | `7.3.6-edge-sc8280xp` |
| CPU 模式 | `All CPU(s) started at EL2` |
| `/dev/kvm` | 存在（crw-rw---- root kvm） |
| `pveversion -v` | proxmox-ve 9.3.0、pve-manager 9.3.1、proxmox-kernel-7.3.6 7.3.6-1q8b1、proxmox-kernel-7.3.6-edge-sc8280xp-q8b-pve 7.3.6-1q8b1 |
| 网络 | vmbr0 192.168.31.250/24（eth1 2.5Gbps），eth0 down（无载波） |
| 服务 | pve-cluster / pvedaemon / pvestatd / pve-ha-lrm / ssh active；pveproxy 监听 8006，`https://127.0.0.1:8006/` → 200 |
| `/etc/pve` | 正常（authkey.pub、cluster-id、nodes、storage 等） |
| 存储 | `local`（dir）active；`local-lvm`（thin）active* |
| efivarfs | EL2 下不存在（预期，PVE 服务不受影响） |

\* `local-lvm` 需在测试中临时放开 `lvm.conf` 的 `global_filter`（PVE 默认过滤 `/dev/nbd.*`，真实磁盘无此问题）。

## 3. 虚拟机（KVM）

| 测试 | 结果 |
|---|---|
| `qm create/start/status/stop/destroy`（空盘） | 通过；QEMU 进程 `kvm -id 100`，QMP `info status` = running；销毁后 LV 移除 |
| **Debian 13 arm64 cloud 镜像**（`debian-13-genericcloud-arm64.qcow2`，导入 local-lvm） | 通过：OVMF 启动、cloud-init 设置主机名 `debvm` 与静态 IP 192.168.31.251/24、串口 `ttyAMA0` 登录、SSH 登录成功 |
| 客户机内核 | `6.12.122+deb13-cloud-arm64`，2 vCPU，966 MiB RAM |
| 虚拟化确认 | 宿主机 `/dev/kvm` + QEMU `-cpu host`（KVM 加速） |

### 测试中发现并已记录到 README 的 arm64 注意点

1. **`qm create` 默认 `bios=seabios`**：arm64 上无固件，VM 空转 99% CPU、无输出 → 必须 `--bios ovmf` + `--efidisk0 local-lvm:0,efitype=4m,pre-enrolled-keys=0`。
2. **`ide2` 不可用**：`-device ide-cd,bus=ide.1: Bus 'ide.1' not found` → cloud-init/ISO 光驱用 `--scsi1`（arm64 `virt` 机器无 IDE）。
3. **cloud-init 密码不自动开 ssh**：PVE cloud-init 的 `cipassword` 未写 `ssh_pwauth`；Debian cloud 镜像默认 `PermitRootLogin prohibit-password` + `PasswordAuthentication no` → 需自定义 cloud-init（`ssh_pwauth: true`）或 `--cicustom`，或先串口登录改 sshd。
4. **qemu-guest-agent**：Debian genericcloud 镜像默认未运行（`qm guest cmd` 报 not running），`agent: enabled=1` 需要镜像内安装/启用。

## 4. LXC 容器

| 项目 | 结果 |
|---|---|
| 模板 | `debian-13-standard_13.6-1_arm64.tar.zst`（129 MB，TUNA 镜像 2.3 秒下载） |
| `pct create/start/status` | 通过（unprivileged，local-lvm 1G，vmbr0 DHCP） |
| `pct exec` | `uname -a` = `7.3.6-edge-sc8280xp`；`/etc/debian_version` = 13.6；`ip -br a` = eth0 192.168.31.198/24；ping 网关 0% loss |
| `pct stop/destroy` | 通过（LV 移除） |
| 备注 | 创建时有 “Systemd 257 detected. You may need to enable nesting” 警告（Debian 13 容器常规提示，可 `--features nesting=1`） |

## 5. 存储 / 备份 / 快照 / 其他

| 测试 | 结果 |
|---|---|
| `qm snapshot 102 pre-test` | 通过（efidisk0 + disk 快照 LV 创建） |
| `vzdump 102 --storage local --compress zstd --mode snapshot` | 通过：274 MB `vma.zst`，8 秒，通知入队 |
| `pve-firewall status` | `Status: disabled/running` |
| `pveum user token add root@pam testtoken` | 通过（token 生成） |
| `pveam update` / 模板列表 | 通过（列出 arm64 模板） |
| `pvecm status` | 未建集群（预期：单节点） |
| `swtpm` | 已安装（Windows 11 VM 的 TPM 2.0 依赖可用） |
| Web UI 8006 / API | 200；`pvesh get /nodes/q8b-pve/status` 正常 |

## 6. 硬件监控 UI 补丁（CPU/GPU 占用、频率、温度）

- 后端：`PVE/Q8B/Metrics.pm` + `PVE/API2/Nodes.pm` 的 `status` 增加 `q8b` 字段。实测返回：
  `{"cpu_freq_mhz":1277,"cpu_freq_max_mhz":2438,"cpu_temp_c":47.5,"gpu_freq_mhz":270,"gpu_freq_max_mhz":690,"gpu_temp_c":38.4,"gpu_usage":0}`
- 前端：`pve-q8b-metrics.js` 已由 `index.html.tpl` 加载（`curl https://127.0.0.1:8006/` 可见 script 标签，JS 正常返回）。
- GPU 占用说明：msm/freedreno 内核无 kgsl `gpu_busy_percentage`、`qcom_stats/gpu` 为空，
  因此用 devfreq `trans_stat` 的频点时间分布估算“非最低频点时间占比”，空闲时为 0%。

## 7. Windows 虚拟机

**未做实际安装**（没有可用的 Windows 11 ARM64 ISO 镜像）。已确认的依赖项：
- `bios=ovmf` + `efidisk0`（UEFI）
- `swtpm` 已安装，可加 `--tpmstate0 local-lvm:1,version=v2.0` 满足 Windows 11 TPM 2.0 要求
- 磁盘用 `virtio-scsi-pci`，安装时需要加载 **virtio-win arm64** 驱动（或改用 SATA/AHCI 安装后切换）
- 安装 ISO 需放 `--scsi1` 或 `--scsi2`（arm64 无 IDE 总线）
- Windows 11 ARM64 需要 UEFI + Secure Boot 可选（PVE 的 OVMF secboot 变体存在：`AAVMF_CODE.secboot.fd`）

## 8. 未覆盖 / 限制

- 真机真实磁盘（nvme0n1 分区或新盘）上的完整安装（未动 Armbian 分区；nvme1 掉线无第二块盘）
- Windows ARM64 实际安装、GPU/VPU 加速（`qcom-iris` -12 属预期）、PCIe 直通（无空闲设备）
- 无 `vhost-net` 加速（内核未开 CONFIG_VHOST_MENU，见 `docs/kernel-audit.md`）
