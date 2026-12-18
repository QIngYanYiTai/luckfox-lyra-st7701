# Luckfox Lyra Zero W + DE040_ST7701 480×480 一键部署

为 **Luckfox Lyra Zero W（RK3506G）** 增加 **DE040_ST7701 3.95 英寸 480×480、2-lane MIPI DSI** 屏幕支持的一键部署项目。

当前版本已经在该硬件和社区 Ubuntu 镜像（内核 `6.1.99 #2`）上实际验证。
该镜像来自 [onepiecettt/luckfox-ubuntu-images](https://github.com/onepiecettt/luckfox-ubuntu-images)，
**不是 Luckfox 官方发布**。

- 屏幕显示正常，控制台可读；
- 默认 `current` 版本约 **60 Hz**，适合视频输出；
- `previous` 版本为已验证的 **88.56 Hz** 高刷新配置；
- 底层安装脚本和 p2 镜像已在“当前系统”和“该 Ubuntu 镜像的未修改系统”两种路径下完整实测；
  GitHub 发布版的 gzip 解压/哈希校验路径也已在板端验证。

> **树莓派支持尚未验证、也未实现。** 树莓派平台需要自定义 ST7701 驱动模块和 DSI overlay，
> 不能直接复用这里的 Luckfox 平台 boot 镜像；详见 [docs/RASPBERRY_PI.md](docs/RASPBERRY_PI.md)。
> 触摸 FT6336U 和内核背光控制当前也未实现。

## 快速开始

把整个仓库（或至少 `install.sh`、`current/`、`previous/`）复制到 Luckfox 板子的根文件系统中，例如
`/home/lyra/luckfox-lyra-st7701`，然后：

```bash
cd /home/lyra/luckfox-lyra-st7701

sudo bash install.sh --check        # 只检查，不写数据
sudo bash install.sh                # 默认 current（约 60 Hz），校验后自动重启
sudo bash install.sh --version previous   # 切换到高刷新 88.56 Hz
sudo bash install.sh --version factory    # 恢复镜像原始 boot（factory 为沿用选项名，需要 factory_p2.img）
```

其他选项：

- `--rollback`：等同于 `--version previous`；
- `--no-reboot`：写入并校验成功，但手动重启；
- `--force`：当前 p2 不在已知哈希列表中时强制写入（有风险，默认拒绝）；
- `--check`：只打印检测结果，不写 SD 卡。

发布包中的 `current/p2.img.gz.part00..02` 和 `previous/p2.img.gz.part00..02` 是 gzip 压缩镜像的分段
（合计各约 6 MB）。`install.sh` 会自动校验分段、拼接为完整 gzip、校验压缩镜像哈希，再解压到临时文件
并校验未压缩 p2 的 SHA-256 后才写入；不需要手动拼接或解压。

安装脚本会：

1. 校验各 `p2.img.gz.part*` 分段，拼接后校验完整 `p2.img.gz`，再解压到临时文件并校验未压缩 `p2.img` 的 SHA-256；
2. 从根设备自动推导 boot 分区（本机为 `/dev/mmcblk0p2`），确认大小 12 MiB 且未挂载；
3. 确认当前 p2 是已知的镜像原始/current/previous（或历史 59 Hz）版本，否则拒绝；
4. 备份当前 p2 到 `/home/lyra/p2_backups/last_before_flash.img`；
5. 首次在该镜像的未修改系统上运行时保存原始备份 `/home/lyra/p2_backups/factory_p2.img`；
6. 写入目标 p2、`sync`，重新读取整分区校验哈希；
7. 默认自动重启。

脚本只修改 boot 分区 p2，**不碰 U-Boot（p1）和根文件系统（p3）**。

## 当前版本

| 目录 | 模式 | 实测刷新率 | 用途 | 未压缩 p2 SHA-256 |
|---|---|---:|---|---|
| `current/` | 20 MHz，VFP=41 | **59.973 Hz** | 视频 / 60 fps 内容，默认 | `bf5cdfcb…` |
| `previous/` | 30 MHz，VFP=50 | **88.563 Hz** | 高刷新 / UI，已验证的规格上限内配置 | `b1628368…` |

两个版本共同配置：

- 2 data lanes，RGB888（`0x3A=0x77`）
- `dsi,flags = 0xc03`（video burst、LPM、非连续时钟）
- `rockchip,lane-rate = <500>`（驱动实测 504×2 Mbps）
- 初始化序列：**DCS SWRESET `0x01`（20 ms）+ 35 条厂商命令**
- `MADCTL 0x36 = 0x00`（当前方向正确，不要翻转）

该镜像未修改时的 boot 分区 p2 SHA-256：
`4f162edec6a91d12b48e6c83e33780d9605cc7995e75a4fc0b991f444a73e1e4`。

## 验证记录

- 2026-12-18：在 Luckfox Lyra Zero W + DE040_ST7701 上验证显示、刷新率和 vblank；
- 当前系统写入 current 并校验、以及从该镜像未修改的系统启动后自动保存 factory 备份并刷入 current
  两条路径均已实测；
- GitHub 发布版改用分段 gzip 镜像后，current/previous 的 `--check` 及 current 的
  `--no-reboot` 实际写入与整分区校验已通过。

## 包含的内容

```text
.
├── install.sh                 一键安装/回退脚本
├── current/                   当前版本：60 Hz 视频优化
│   ├── p2.img.gz.part00..02   12 MiB boot 镜像的 gzip 压缩分段（各约 2 MB）
│   ├── p2.img.gz.sha256       拼接后的 p2.img.gz SHA-256
│   ├── p2.img.sha256          解压后 p2.img 的 SHA-256
│   ├── VERSION
│   ├── SHA256SUMS
│   ├── *.dts / *.dtb          面板和 resource DTB
│   └── st7701-panel-init-*.bin 309 字节初始化序列
├── previous/                  上一版本：88.56 Hz 高刷新
├── docs/
│   ├── SCRIPT_PRINCIPLES.md   脚本原理、检测流程、备份与回退
│   ├── DRIVER.md              屏幕驱动与设备树说明
│   ├── REFRESH_TEST.md        刷新率/动态输出测试数据
│   └── RASPBERRY_PI.md        树莓派限制与待确认事项
├── LICENSE                    MIT License（脚本和文档）
├── NOTICE.md                  第三方/固件来源声明
└── README.md
```

## 工作原理（摘要）

- 内核真正使用的设备树是 `resource.img` 内的 `rk-kernel.dtb`，不是 FIT 的 fdt 节点；
- 部署包保持该镜像原始 FIT 布局，只替换 resource 内的 DTB 数据，并同步更新 DTB SHA-1 和 FIT 的 resource SHA-256；
- 之前只替换 FIT fdt 的做法对运行中内核无效；
- 面板初始化缺少 DCS SWRESET 是白屏根因；补上后显示正常。

详细步骤、检查和威胁模型见 [docs/SCRIPT_PRINCIPLES.md](docs/SCRIPT_PRINCIPLES.md)。

## 屏幕驱动（摘要）

该 Ubuntu 镜像的内核现有的 `panel-simple-dsi` 驱动即可工作，不需要新增或重编内核驱动。
显示参数写在设备树中：`dsi,flags`、`dsi,format`、`dsi,lanes`、`panel-init-sequence`、
`display-timings`，以及 DSI 控制器的 `rockchip,lane-rate`。完整说明见
[docs/DRIVER.md](docs/DRIVER.md)。

刷新率测试与方法见 [docs/REFRESH_TEST.md](docs/REFRESH_TEST.md)：面板规格 DCLK 最高 30 MHz，
在保留厂商消隐时序下已验证 `30 MHz → 88.563 Hz` 稳定；视频 60 Hz 则使用 20 MHz + VFP=41（59.973 Hz）。
精确 20.32344 MHz 的 60.00 Hz 目标因 vblank 抖动变大而未采用。

## 树莓派平台：尚未验证

- Raspberry Pi 内核的通用 `panel-simple` 不支持本项目使用的自定义 `panel-init-sequence`；
  自定义 480×480 ST7701 面板需要专用 ST7701 驱动模块（或内核 patch）和 DSI overlay；
- RPi 4B/3B+/CM4 使用 15-pin 2-lane DSI；RPi 5/CM5 使用 22-pin 4-lane MIPI；
  当前 30P→15P 转接板不能直接用于 RPi 5；
- 触摸、背光、复位在当前转接板上未完整接入；
- 本仓库**不包含**可直接使用的树莓派安装脚本或驱动。

限制细节与后续需要确认的硬件/系统信息见 [docs/RASPBERRY_PI.md](docs/RASPBERRY_PI.md)。

## 支持范围与已知限制

- 仅适用于与测试环境匹配的该社区 Ubuntu 镜像（内核 `6.1.99 #2`，p2 为 12 MiB；
  镜像来源：[onepiecettt/luckfox-ubuntu-images](https://github.com/onepiecettt/luckfox-ubuntu-images)）；
  不同版本的镜像会被脚本拒绝，避免写入不匹配的 kernel/DTB。
- `factory` 是脚本沿用的选项名，对应上述镜像未修改时的 p2 备份，不代表 Luckfox 官方固件。
- 触摸 FT6336U 未接线/未验证；没有 touch 设备树或驱动。
- 背光由转接板默认常亮，没有内核背光控制。
- 仓库中的 `p2.img.gz.part*` 拼接解压后基于上述 Ubuntu 镜像的 boot 分区构建，内含该镜像的 kernel/resource；
  来源与使用限制见 [NOTICE.md](NOTICE.md)。
- 不修改 U-Boot p1；不包含 rootfs 镜像。

## 回退

- 显示配置回退：`sudo bash install.sh --version previous`；
- 镜像原始启动恢复：`sudo bash install.sh --version factory`，需要
  `/home/lyra/p2_backups/factory_p2.img`（首次在该镜像未修改的系统运行脚本时自动保存）；
- 每次写入前的备份在 `/home/lyra/p2_backups/last_before_flash.img`。

## 版本维护

本仓库只保留两个可部署版本：`current`（最新）和 `previous`（回退版）。
添加新版本时，把旧 `current` 移到 `previous`，删除更早的 `previous`，新版本放入 `current`，
并同步更新 `VERSION`、`SHA256SUMS`、`install.sh` 中的已知哈希列表和本 README。

## 参考与致谢

- Luckfox Lyra Zero W / Rockchip RK3506G 硬件；
- 社区 Ubuntu 镜像：[onepiecettt/luckfox-ubuntu-images](https://github.com/onepiecettt/luckfox-ubuntu-images)；
- Linux 6.1 主线 ST7701 驱动（CSI/DSI、SWRESET、模式 flags）；
- Espressif ESP-IDF DPI/ST7701 组件及其面板初始化序列（供应商提供的 DE040_ST7701 测试工程）；
- 所有第三方组件和固件来源见 [NOTICE.md](NOTICE.md)。

## 许可

本仓库中的原创脚本、文档和配置以 **MIT License** 发布，版权归 QIngYanYiTai，见 [LICENSE](LICENSE)。

仓库中的 `p2.img.gz.part*` 是从 [onepiecettt/luckfox-ubuntu-images](https://github.com/onepiecettt/luckfox-ubuntu-images)
的 boot 分区修改而来，内含该镜像的 kernel/resource 等第三方内容，不属于上述 MIT 授权的范围；
其使用和再分发受该镜像及第三方组件条款约束，详见 [NOTICE.md](NOTICE.md)。
