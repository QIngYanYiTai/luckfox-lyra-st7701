# 树莓派部署状态与需要确认的信息

更新时间：2026-12-18

## 当前结论

树莓派尚不能像 Luckfox 那样只通过修改 boot DTB 完成，原因：

1. Raspberry Pi 内核的 `panel-simple` 不支持 Rockchip 扩展的 `panel-init-sequence` 属性；带自定义初始化序列的面板需要专用驱动或修改现有 ST7701 驱动。
2. RPi 内核已有 `panel-sitronix-st7701` 驱动，但其支持的 panel descriptor/初始化序列是编译进驱动的固定面板（部分 RPi 分支支持自定义 `init_sequence` 回调）；本项目 DE040_ST7701 的 35 条厂商初始化命令和 SWRESET 需要通过**自定义驱动模块或内核 patch**加入。
3. 树莓派 DSI 连接器/通道与 RPi 型号有关：
   - RPi 4B / 3B+ / CM4 等使用 15-pin DSI（2-lane）；当前 30P→15P 转接板是否能直接接入取决于 15-pin 线序和电源/复位/背光连接。
   - RPi 5 / CM5 使用 22-pin（4-lane）MIPI 连接器；当前 30P→15P 转接板不适用，需要 30P→22P 转接板及对应 overlay。
4. 即使连接器相同，面板的 RESET、背光控制目前由转接板上的上拉/升压电路默认处理；触摸 FT6336U 还需要 I2C/INT/RST 接线，当前未接入。

## 建议的 RPi 实现方式（等待型号确认后实施）

- 采用 **out-of-tree ST7701 驱动模块**，匹配自定义 compatible（例如 `de040,st7701`）：
  - `MIPI_DSI_MODE_VIDEO | VIDEO_BURST | LPM | CLOCK_NON_CONTINUOUS`
  - 2 lanes、RGB888、20 MHz/30 MHz 模式（可沿用 current/previous 两档时序）
  - `prepare` 时发送 SWRESET(20 ms) + 厂商 35 条命令 + display on；不需要背光/复位 GPIO 即可显示（若硬件接入 GPIO，可选配置）
- 通过 **DT overlay** 把 panel 节点挂到 RPi 的 DSI host 并启用 DSI；RPi 4 的 DSI 端口结构、RPi 5 的两路 MIPI 结构不同，overlay 需按型号生成。
- 一键脚本（目标机器上执行）：
  1. 检测 RPi 型号/OS/内核版本；
  2. `apt-get install` 匹配的 kernel headers、build-essential、dkms、device-tree-compiler（需要新系统有网络）；
  3. 编译并安装驱动模块（DKMS 或直接 `make`）；
  4. 安装 overlay 并在 `/boot/firmware/config.txt` 添加 `dtoverlay=...`，确保 `vc4-kms-v3d`/DSI 配置正确；
  5. 重启后加载驱动，输出 480×480。
- 由于 RPi 硬件不在当前开发环境中，这一步需要用户在目标 RPi 上测试；请提供以下信息以生成可实际工作的包。

## 需要用户确认

1. **树莓派型号**：RPi 4B / RPi 5 / CM4 / Zero 2 W 或其他？是否同一块 30P→15P 转接板，还是计划改 30P→22P？
2. **DSI 连接方式**：接到哪个 DSI 端口（RPi 5 有两个 MIPI 接口），是直接插 15-pin 还是使用排线/转接板？当前转接板的 15-pin 线序是否与 RPi 匹配？
3. **系统**：Raspberry Pi OS 版本（Bookworm / Trixie / 其他）以及 32-bit / 64-bit，内核版本（`uname -a`）。新系统首次运行时是否有网络可安装 kernel headers 和编译工具？
4. **功能范围**：先只做显示，还是同时需要触摸 FT6336U 和背光控制？是否已把 TP_INT/TP_RST/SDA/SCL 和 LCD_BL 接到 RPi 的 GPIO/I2C？
5. 是否可以在 RPi 上采集 `dmesg`、`/proc/device-tree` 和 `config.txt`，以便首次联调时定位？

> 目前没有 RPi 硬件可供验证，因此 RPi 一键脚本暂未生成；以上信息确认后可直接按同一 package 结构（current/previous + install.sh + overlay/driver 源码）实现。

## 参考

- Raspberry Pi 论坛中针对 480×480 ST7701 面板适配 ST7701 驱动的讨论：
  <https://forums.raspberrypi.com/viewtopic.php?t=383016>
- RPi 内核 ST7701 驱动添加 `init_sequence` 回调的提交（说明自定义面板需要驱动侧支持）：
  <https://github.com/raspberrypi/linux/commit/b3782d3f0fd8f8fd110caf69bd1bf3f946f55baf>
- 第三方 RPi DSI 面板驱动/overlay 参考项目：
  <https://github.com/HYJEF/RPI_DSI_Displays>
- 其他下游内核对 panel-simple 的 `panel-init-sequence` 支持补丁（说明该属性不是通用主线 panel-simple 能力）：
  <https://github.com/rpardini/linux/commit/ef722249d5a1ad8865f840ab5e24b6603366d5a8>
