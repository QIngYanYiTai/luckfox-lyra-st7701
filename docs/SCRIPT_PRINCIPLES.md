# 一键部署脚本原理

## 目标

在 **Luckfox Lyra Zero W（RK3506G）+ DE040_ST7701 480×480 2-lane MIPI DSI** 上，把屏幕点亮所需的
boot 配置一步写入 SD 卡，并在校验成功后自动重启，使新系统重启后即可显示控制台。

脚本设计为**离线、自包含**：不依赖网络、不编译内核、不修改根文件系统，只替换 boot 分区 p2。

测试环境使用社区 Ubuntu 镜像
[onepiecettt/luckfox-ubuntu-images](https://github.com/onepiecettt/luckfox-ubuntu-images)
（非 Luckfox 官方发布）。本文中的“镜像原始 p2 / 原始 FIT”指该镜像未修改时的状态；
`factory` 是脚本沿用的选项和备份文件名，对该镜像最初的 p2，不代表 Luckfox 官方固件。

## 包结构

```text
luckfox-lyra-st7701/
  install.sh            一键安装/回退脚本
  current/              当前默认版本（视频 60 Hz）
    p2.img.gz.part*     boot 分区镜像 gzip 压缩包的分段
    p2.img.gz.sha256    拼接后的 p2.img.gz SHA-256
    p2.img.sha256       解压后 p2.img 的 SHA-256
    VERSION             版本与刷新率说明
    SHA256SUMS          包内文件哈希
    *.dts / *.dtb      面板/时序参考和 resource DTB
  previous/             上一个版本（高刷新 88.56 Hz）
  docs/                 原理、驱动、刷新率与树莓派说明
```

`current` 和 `previous` 都基于同一份该镜像的原始 p2 生成，只修改了 resource 里的内核 DTB 及其哈希；
kernel、resource 的大小和 FIT 布局保持该镜像原始布局不变。发布包为了减小仓库体积使用 gzip 压缩，
并按约 2 MB 分段存储；`install.sh` 同时支持未压缩的 `p2.img`、完整的 `p2.img.gz` 和分段
`p2.img.gz.part*`。

## install.sh 执行流程

1. **权限检查**：必须以 root 运行（`sudo bash install.sh`）。
2. **选择版本**：
   - 默认 `current`；
   - `--version previous` 或 `--rollback` 选择上一版本；
   - `--version factory` 使用 `factory_p2.img` 恢复镜像原始 p2；
   - `--check` 只检查设备和镜像，不写入；
   - `--no-reboot` 写入并校验但不自动重启；
   - `--force` 允许当前 p2 不在已知哈希列表时强行写入。
3. **镜像校验与解压**：如果目标是分段镜像，先按 `SHA256SUMS` 校验每个 `p2.img.gz.part*`，
   拼接为完整 p2.img.gz；再按 `p2.img.gz.sha256` 核对拼接结果，解压到临时文件。
   最后按 `p2.img.sha256` 核对未压缩 p2.img 的 SHA-256，并要求目标镜像正好是 12 MiB。
   脚本退出时会删除临时文件。若目录中是完整的 `p2.img` 或 `p2.img.gz`，则按对应清单校验。
4. **定位 boot 分区**：从 `findmnt -n -o SOURCE /` 得到根设备（本机是 `/dev/mmcblk0p3`），
   推导同一设备的 p2（`/dev/mmcblk0p2`）；确认它是 block device、未挂载、大小正好 12 MiB（12,582,912 字节）。
5. **当前版本安全检查**：对当前 p2 整分区计算 SHA-256，只有识别为已知的镜像原始 / current / previous
   （以及历史 59 Hz 基线）时才继续；未知版本默认拒绝，避免写错内核或布局。
6. **备份**：
   - 当前 p2 保存到 `/home/lyra/p2_backups/last_before_flash.img`；
   - 如果当前是镜像原始 p2 且尚无 factory 备份，首次保存 `/home/lyra/p2_backups/factory_p2.img`，之后不覆盖。
7. **写入**：`dd if=<校验后的 p2.img> of=<boot p2> bs=1M conv=fsync`，随后 `sync`。
8. **写后校验**：重新读取整个 p2 分区计算 SHA-256，必须与目标镜像完全一致，否则报错并保留备份。
9. **重启**：默认 `sync; reboot`；若使用 `--no-reboot` 则提示手动重启。

脚本不修改 p1（U-Boot）或 p3（rootfs）。

## 为什么替换整个 p2，而不是只改根文件系统里的 DTB

- 内核实际使用的设备树不是 FIT 的 `fdt` 节点，而是 `resource.img` 内的 `rk-kernel.dtb`。
- 只改 FIT 的 `fdt`（或只改 rootfs 中某个文件）不会改变运行内核实际采用的设备树。
- 之前尝试重打包 FIT 并改变内部布局时，系统曾卡在等待 root；因此当前方案**保持该镜像原始 FIT 布局不变**，
  只替换 resource 内的 DTB 数据并同步更新 DTB SHA-1 和 FIT 的 resource SHA-256。
- 部署包中的 `p2.img.gz.part*` 拼接解压后已经过上述处理，所以脚本不需要在设备上运行 `dtc` 或 Python 生成 DTB。

## 回退与恢复

- 需要回退到上一版显示配置：`sudo bash install.sh --version previous`。
- 恢复到镜像原始启动：`sudo bash install.sh --version factory`（需要
  `/home/lyra/p2_backups/factory_p2.img`；第一次在未修改的镜像系统上运行脚本时会自动生成）。
- 该镜像的原始 p2 未被修改前由脚本自动备份；若板子已被改过，需要自行把未修改的 p2 放到上述路径。
- `last_before_flash.img` 是每次写入前的最近一次备份，供写入失败或异常时手工恢复。

## 适用范围与限制

- 当前只适用于与测试环境相同的该 Ubuntu 镜像（内核 6.1.99 #2、boot 分区 p2 为 12 MiB、
  镜像原始 p2 SHA-256 `4f162ede…`）。不同的镜像/分区布局会被脚本拒绝。
- 屏幕驱动使用内核自带的 `panel-simple-dsi`；脚本不安装内核模块，也不安装触摸驱动。
- 触摸 FT6336U 和背光控制尚未包含；当前背光由转接板默认常亮。
- 脚本不处理树莓派；树莓派需要自定义内核驱动和 overlay，见 `docs/RASPBERRY_PI.md`。

## 版本维护约定

仓库只保留两个可部署版本：

- `current`：当前推荐版本；
- `previous`：上一版，用于回退。

发布新版本时：把 `current` 移到 `previous`（覆盖删除更早的 previous），新版本放入 `current`，
更新 `VERSION`、`SHA256SUMS` 和 `install.sh` 里的允许哈希列表。
这样包内始终只有两个可启动版本 + 一个镜像原始恢复备份。
