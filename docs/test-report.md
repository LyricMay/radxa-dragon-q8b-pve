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

## 4. LXC 容器（CPU / GPU / NPU）

容器 101（`debian-13-standard_13.6-1_arm64`，unprivileged，hostname `lxc1`）：

| 测试 | 结果 |
|---|---|
| 模板 | `debian-13-standard_13.6-1_arm64.tar.zst`（129 MB，TUNA 镜像 2.3 秒下载） |
| `pct create/start/status` | 通过（unprivileged，local-lvm 1G，vmbr0 DHCP） |
| `pct exec` | `uname -a` = `7.3.6-edge-sc8280xp`；`/etc/debian_version` = 13.6；`ip -br a` = eth0 192.168.31.198/24；ping 网关 0% loss |
| **CPU** | `--cores 2` 时容器内 `nproc`=2、`/proc/cpuinfo` 2 个处理器、`cpu.max`=`max 100000`；`pct set 101 --cores 8` 后 `nproc`=8，可跑满 8 核（容器默认只看到分配给它的核数，不是宿主机 8 核） |
| **GPU** | 宿主机 `/dev/dri/card1` + `renderD128`（msm_dpu）。把 `dev0: /dev/dri/renderD128`、`dev1: /dev/dri/card1` 写入 `/etc/pve/lxc/101.conf` 并重启容器后，容器内出现 `/dev/dri/card1`、`/dev/dri/renderD128`，`exec 3<>/dev/dri/renderD128` 与 `card1` 均成功打开（RENDER_OPEN_OK / CARD_OPEN_OK） |
| **NPU** | 不可用：宿主机 `modprobe fastrpc` 后仍无 `/dev/fastrpc-*`；`dmesg` 显示 `qcom_q6v5_pas 1b300000.remoteproc: error -22 initializing firmware qcom/sc8280xp/qccdsp8280.mbn`、`can't start rproc cdsp: -22`（EL2 下 CDSP/ADSP 无法启动），NPU 依赖 CDSP 上的 Hexagon，故无法测试 |
| AppArmor | Armbian 内核 `CONFIG_LSM` 不含 apparmor（`/sys/module/apparmor/parameters/enabled=N`）。在 cmdline 加 `lsm=landlock,lockdown,yama,integrity,bpf,apparmor` 后 `enabled=Y`、LSM 列表含 apparmor（已在 Q8B 内核验证）。**未启用时** `pct set 101 --dev0 /dev/dri/renderD128` 报 `failed to change apparmor profile: Invalid argument`；手动写 `/etc/pve/lxc/101.conf` 的 `dev0:`/`dev1:` 行即可绕过（BSP 1.2.0 的 `zz-q8b.cfg` 已加入该 lsm 参数） |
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

## 6. 硬件监控 UI 补丁（CPU/GPU 占用、频率、温度、CPU 型号）

- 后端：`PVE/Q8B/Metrics.pm` + `PVE/API2/Nodes.pm` 的 `status` 增加 `q8b` 字段，并把
  `cpuinfo.model` 从 `ARM part 0xd4b` 换成 `Qualcomm Snapdragon 8cx Gen 3 (SC8280XP)`。实测返回：
  `{"cpu_model":"Qualcomm Snapdragon 8cx Gen 3 (SC8280XP)","cpu_clusters":"4x Cortex-A78C + 4x Cortex-X1C","cpu_clusters_freq":"4x Cortex-A78C @2.44 GHz + 4x Cortex-X1C @3.00 GHz","cpu_freq_mhz":1334,"cpu_freq_max_mhz":2995,"cpu_temp_c":45.8,"gpu_freq_mhz":270,"gpu_freq_max_mhz":690,"gpu_temp_c":44.1,"gpu_usage":0}`
- 前端：`pve-q8b-metrics.js` 由 `index.html.tpl` 加载，向 `PVE.node.StatusView.prototype.items` 追加
  `q8bMetrics` 组件（5 s 轮询 `/nodes/{node}/status`）。
- **已用 Playwright（chromium headless）真实浏览器验证**：登录 PVE Web UI → 点击节点 → 点左侧菜单
  **Summary** → 页面渲染：
  - CPU(s) 行：`8 x Qualcomm Snapdragon 8cx Gen 3 (SC8280XP) (1 Socket)`
  - 面板标题 `Radxa Dragon Q8B 硬件监控`，含 `CPU 型号 Qualcomm Snapdragon 8cx Gen 3 (SC8280XP) — 4x Cortex-A78C + 4x Cortex-X1C`、
    `CPU 使用率`、`CPU 频率 1.28 GHz / 3.00 GHz`、`CPU 温度 45.8 °C`、`GPU 使用率`、`GPU 频率 270 / 690 MHz`、`GPU 温度 44.1 °C`
  - 注意：面板在节点 **Summary** 页（不是 Datacenter Summary）；`PVE.node.StatusView` 固定高 360px，追加面板后底部会被裁剪，1.2.0 起把父容器高度改为 auto；1.2.1 起脚本 URL 带 `?v=` 缓存破坏参数（浏览器缓存旧 JS 时仍会看到裁剪）
- GPU 占用说明：msm/freedreno 内核无 kgsl `gpu_busy_percentage`、`qcom_stats/gpu` 为空，
  因此用 devfreq `trans_stat` 的频点时间分布估算“非最低频点时间占比”，空闲时为 0%。

## 7. Windows 11 ARM64 虚拟机（未完成安装）

环境：VM 103（`win11-arm64`），8 GB RAM、4 核、`bios=ovmf` + `efidisk0`、
`tpmstate0 local-lvm:1,version=v2.0`（TPM 2.0）、`sata0` 64G 系统盘（AHCI，Windows 11 ARM64 自带
storahci 驱动）、`scsi1` = Windows 11 ARM64 ISO、`scsi2` = autounattend.xml ISO、`vga=virtio`、`net0 virtio`。

| 步骤 | 结果 |
|---|---|
| ISO | 微软官方 **Windows 11 25H2 ARM64**（26200.6584，en-us，7,299,147,776 B）：`software-static.download.prss.microsoft.com/dbazure/.../26200.6584.250915-1905.25h2_ge_release_svc_refresh_CLIENT_CONSUMER_A64FRE_en-us.iso`（Q8B 直连仅 ~23 KB/s，经本机 4.8 MB/s 流式转存） |
| 固件 | OVMF（`pve-edk2-firmware 4.2026.08-1`，AAVMF_CODE.fd）能识别并加载 CD 的 `BOOTAA64.EFI`：`BdsDxe: loading/starting Boot0002 "UEFI QEMU QEMU CD-ROM"` |
| 坑 1 | `vga=std`（bochs VGA）下 AAVMF 不初始化 GOP，画面一直 “Guest has not initialized the display” → 必须 `vga=virtio` |
| 坑 2 | **AHCI 上的 CD-ROM（sata1）无法被 AAVMF 作为启动项加载**（会直接走 PXE）；ISO 必须放 `scsi1`（virtio-scsi-pci） |
| 卡死 | Windows Boot Manager 接管后立即卡死：单核 96–98% 空转、无 ISO 读取、画面停在 TianoCore 文本界面；QMP `info registers` 显示 PC 固定在单条指令（`PC=0x45334200`，`PSTATE=...03c5 EL1h`，IRQ/FIQ masked），发按键无效 |
| 隔离实验 | 去 TPM、Secure Boot 开/关（pre-enrolled-keys 0/1）、1 核/4 核、`cpu=host`/`max`、KVM/TCG —— **全部同样卡死**（与 TPM / Secure Boot / 多核 / KVM 无关） |
| 同类问题 | UTM 5.0.5（QEMU 10/11 + edk2 2026.08 AAVMF）报告相同症状（[UTM #7850](https://github.com/utmapp/UTM/issues/7850)：PC 固定、EL1h、无异常、按键无效），评论指出换旧版 edk2 AAVMF 或换媒体可绕过；PVE 9.3 的 pve-edk2-firmware 4.2026.08-1 正是 2026.08 |
| 结论 | **Windows 11 ARM64 安装未通过**，卡在 bootmgr 早期（疑为 edk2 2026.08 AAVMF 与 Windows ARM64 bootmgr 的 timer/中断唤醒不兼容）。后续可试：换旧版 AAVMF（edk2 ≤ 2025.02）、换 24H2 媒体 |

## 8. 未覆盖 / 限制

- 真机真实磁盘（nvme0n1 分区或新盘）上的完整安装（未动 Armbian 分区；nvme1 掉线无第二块盘）
- GPU/VPU 加速（`qcom-iris` -12 属预期）、NPU（CDSP 在 EL2 下 -22，见 §4）、PCIe 直通（无空闲设备）
- 无 `vhost-net` 加速（内核未开 CONFIG_VHOST_MENU，见 `docs/kernel-audit.md`）
- 本机测试时 PVE 镜像由 Armbian GRUB 的包装 initrd 以 EL2 启动（cmdline 来自该包装项），
  真实安装后由 ESP 的 GRUB 用 `zz-q8b.cfg` 的 cmdline（含 `lsm=...apparmor`）启动
