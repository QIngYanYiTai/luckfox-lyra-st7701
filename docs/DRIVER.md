# 屏幕驱动介绍

## 硬件

- 面板：DE040_ST7701（ST7701S），3.95 英寸，480×480
- 接口：MIPI DSI，2 data lanes
- 触控：FT6336U（当前未接入/未验证）
- 背光：由转接板升压电路供电，当前默认常亮
- 开发板：Luckfox Lyra Zero W（RK3506G）
- 内核：Linux 6.1.99 #2（来自社区 Ubuntu 镜像
  [onepiecettt/luckfox-ubuntu-images](https://github.com/onepiecettt/luckfox-ubuntu-images)，
  不是 Luckfox 官方发布）

## Luckfox 上使用的驱动方案

不需要编写新的内核驱动，也不需要在设备上编译内核：

- 内核自带 `panel-simple-dsi`（`drivers/gpu/drm/panel/panel-simple.c`）驱动；
- 该内核的 `panel-simple` 支持 Rockchip 扩展的 `panel-init-sequence` 属性；
- 设备树中使用 `compatible = "simple-panel-dsi"`，通过 `panel-init-sequence` 发送 ST7701 初始化命令；
- DSI 控制器节点上设置 `rockchip,lane-rate = <500>`。

设备树中的关键节点：

```dts
dsi@ff640000 {
    rockchip,lane-rate = <500>;
    ...
    panel@0 {
        compatible = "simple-panel-dsi";
        reg = <0>;
        dsi,flags = <0xc03>;
        dsi,format = <0>;      /* RGB888 */
        dsi,lanes = <2>;
        panel-init-sequence = [ ... 309 bytes ... ];
        display-timings {
            timing0 {
                clock-frequency = <20000000>;  /* current: 20 MHz */
                hactive = <480>;
                vactive = <480>;
                hsync-len = <2>;
                hback-porch = <50>;
                hfront-porch = <50>;
                vsync-len = <2>;
                vback-porch = <50>;
                vfront-porch = <41>;           /* current: 41; previous: 50 */
                hsync-active = <0>;
                vsync-active = <0>;
                de-active = <0>;
                pixelclk-active = <0>;
            };
        };
    };
};
```

## 初始化的关键：SWRESET

供应商 ESP-IDF 的 `esp_lcd_st7701` 在 `reset_gpio_num = -1` 时会发送 DCS SWRESET `0x01` 并等待 20 ms；
Linux 的 `panel-simple-dsi` 不会自动发送这条命令。厂商提供的 35 条初始化命令本身也不包含 SWRESET。
缺少它时，面板停留在上电/之前的状态，表现为白屏但背光亮。

最终 309 字节的 `panel-init-sequence` 开头为：

```text
05 14 01 01
```

含义：

- `05`：DCS short write（无数据）
- `14`：命令后延时 20 ms
- `01`：1 字节 payload
- `01`：DCS SWRESET

之后是供应商提供的 35 条初始化命令（`0xFF` page 选择、gamma、GIP 时序、电源、`0x3A=0x77`、`0x11`、`0x29` 等）。
`0x3A=0x77` 表示 RGB888，与 DTS 的 `dsi,format = <0>` 对应；`0x36=0x00` 是当前正确的方向。

## 为什么只改 FIT 的 fdt 没有效果

1. U-Boot 加载 FIT 时会打印 fdt 的 hash，但内核实际运行的设备树来自
   `resource.img` 内的 `rk-kernel.dtb`。
2. 只替换 FIT 的 `fdt` 节点，运行中的 `/sys/firmware/devicetree` 仍是该镜像原始的 800×1280 配置。
3. 最终方案保持库存 FIT 布局，只替换 resource 内的 DTB（偏移 0x800，大小 68801），
   更新其 SHA-1（resource 偏移 0x2e0）和 FIT 的 resource SHA-256（FIT 头偏移 0x2e8）。

## 显示时序与刷新率

两个保留配置：

| 版本 | DCLK | VFP | 实测刷新率 | 说明 |
|---|---:|---:|---:|---|
| current | 20 MHz | 41 | 59.973 Hz | 视频约 60 Hz 最优 |
| previous | 30 MHz | 50 | 88.563 Hz | 面板 DCLK 规格上限内的高刷 |

- `dsi,flags=0xc03` = `VIDEO | VIDEO_BURST | LPM | CLOCK_NON_CONTINUOUS`；
- DSI lane rate 500 Mbps（驱动实测 504 Mbps），2-lane RGB888 在 30 MHz 下仍有足够带宽；
- 完整测试数据和上限分析见 `docs/REFRESH_TEST.md`。

## 未实现部分

- **触摸 FT6336U**：当前转接板触摸信号（TP_RST/TP_INT/SDA/SCL）未接到开发板；
  项目没有包含 touch 设备树节点或触摸驱动。
- **背光控制**：没有 PWM/GPIO 背光节点，当前由转接板硬设为默认亮度。
- **硬件复位 GPIO**：当前用 DCS SWRESET 代替；若后续接到 LCD_IO/GPIO，可增加 `reset-gpios`，并保留 SWRESET。
- **树莓派**：RPi 内核的通用 panel-simple 不支持上述自定义 `panel-init-sequence`，需要专用 ST7701 驱动模块
  和 DSI overlay；当前未验证，见 `docs/RASPBERRY_PI.md`。

## 参考

- Linux 主线 ST7701 驱动（flags、RGB888、SWRESET）：
  <https://raw.githubusercontent.com/torvalds/linux/v6.1/drivers/gpu/drm/panel/panel-sitronix-st7701.c>
- ESP-IDF DPI 面板：
  <https://raw.githubusercontent.com/espressif/esp-idf/v5.5.2/components/esp_lcd/dsi/esp_lcd_panel_dpi.c>
- ESP LCD ST7701 组件（无复位 GPIO 时使用 SWRESET）：
  <https://components.espressif.com/components/espressif/esp_lcd_st7701/versions/2.0.2~2/readme>
