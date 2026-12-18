# ST7701 480×480 动态输出与刷新率测试

测试日期：2026-12-18

## 平台与显示配置

- 板子：Luckfox Lyra Zero W（RK3506G，3 个 ARMv7 核，约 463 MiB 内存）
- 内核：`6.1.99 #2 SMP PREEMPT armv7l`
- 系统镜像：社区 Ubuntu 镜像
  [onepiecettt/luckfox-ubuntu-images](https://github.com/onepiecettt/luckfox-ubuntu-images)
  （非 Luckfox 官方发布）
- 面板：DE040_ST7701 480×480，2-lane MIPI DSI，RGB888
- DSI：`flags=0xc03`，`rockchip,lane-rate=500`（驱动日志 504×2 Mbps），`dsi,format=0`
- 初始化序列：SWRESET `0x01`（20 ms）+ 35 条厂商命令，MADCTL `0x36=0x00`
- 像素格式与方向在所有模式中保持不变；只修改 `clock-frequency` / 消隐参数

## 测量方法

- `tools/vblank_test.c`：对 `/dev/dri/card0` 连续调用 `drmWaitVBlank()` 600 次，用
  `CLOCK_MONOTONIC` 记录相邻 vblank 的时间间隔，输出平均周期、平均 fps、标准差和最小/最大间隔。
- `tools/fb_anim_test.c`：对 `/dev/fb0`（480×480×32bpp，921600 字节/帧）做三种每帧全屏更新：
  - memset：整屏灰度填充；
  - per-pixel：逐像素 32 位彩色动画；
  - source+memcpy：先填充源缓冲再整帧 memcpy。
  分别测量不限帧率的 free-run 速率，以及用 DRM vblank 同步的帧率。
- 测试在板端用 gcc + libdrm 原生编译运行；vblank 测量与动画测试均以 root 运行。
- 免费运行（free-run）数据是 CPU/内存写入能力的上限，不代表面板实际刷新率；实际显示率由 vblank 决定。

## vblank 实测结果

| 模式 | DCLK | 消隐（H/V） | 理论刷新率 | 实测平均 fps | 平均周期 | 抖动（标准差） | 结论 |
|---|---:|---|---:|---:|---:|---:|---|
| 起始基线 | 20 MHz | VFP=50, VBP=50, HBP/HFP=50/50 | ~59.05 Hz | 59.06 | 16.93 ms | 0.007–0.012 ms | 稳定，厂商验证时序 |
| 高速 1 | 25 MHz | 同上 | ~73.81 Hz | 73.858 | 13.5395 ms | 0.0104 ms | 稳定 |
| 最高（已验证） | 30 MHz | 同上 | ~88.57 Hz | **88.563** | 11.2914 ms | 0.0113 ms | 稳定；面板 DCLK 规格上限 |
| 精确 60 目标 | 20.32344 MHz | 同上 | 60.00 Hz | 59.843 | 16.7103 ms | 0.0784 ms（min/max 15.37/18.08 ms） | PLL/时序不稳定，不采用 |
| 视频优化 | 20 MHz | **VFP=41**，VBP=50，HBP/HFP=50/50 | 59.9725 Hz | **59.973** | 16.6742 ms | 0.0116 ms（min/max 16.627/16.743 ms） | 推荐，当前版本 |

注：测量值相对理论值的小差异来自时钟分频/测量误差；精确 60 Hz 方案的抖动明显高于其他模式，且应用层 vblank 同步测试出现了更多丢帧。

## 动态写入能力（free-run / vblank 同步）

以下为代表性单次运行（free-run 每个 3 s，vblank 同步每个 5 s）。绝对 fps 会随系统负载和调度波动，但量级明确。

| 模式 | memset free-run | per-pixel free-run | source+memcpy free-run | vsync memset | vsync per-pixel |
|---|---:|---:|---:|---:|---:|
| 20 MHz, VFP=50 | 2514.5 fps | 883.3 fps | 667.5 fps | 59.09 fps | 59.13 fps |
| 25 MHz | 2401.5 fps | 820.5 fps | 578.8 fps | 73.89 fps | 73.94 fps |
| 30 MHz | 2485.8 fps | 821.4 fps | 661.9 fps | 88.56 fps | 88.69 fps |
| 20.32344 MHz | 2387.8 fps | 796.9 fps | 657.7 fps | 59.30 fps | 59.57 fps |
| 20 MHz, VFP=41 | 2340.3 fps | 882.2 fps | 671.1 fps | 60.10 fps | 58.72 fps |

结论：

- 即使每帧逐像素重绘，CPU/framebuffer 写入能力也远高于 60–88 Hz；对合成动态内容，瓶颈是面板刷新率，不是 CPU 写入。
- 应用层 vblank 同步在个别低刷新模式下有少量丢帧，属于调度/测量条件影响；vblank 本身抖动只有约 0.01 ms。
- 当前镜像中没有 `/dev/video*`，也没有 ffmpeg/gstreamer；没有可用的硬件视频解码器节点。以上是合成动态输出测试，不包含 H.264/H.265 软件解码性能；真实视频播放还取决于软件解码器/渲染链路。

## 刷新率上限分析

1. 面板规格书（`参考材料/屏幕/DE040_ST7701/DE040_ST7701_FT6336U_REV3.0.pdf`）的 TCON 推荐时序表给出 DCLK 范围 **10–30 MHz**（典型 17 MHz）。
2. 在保持厂商验证的 20 MHz/消隐时序（HBP/HFP 50/50，VBP/VFP 50/50，HSW/VSW 2/2）从 20 MHz 提高到 30 MHz 时，实测刷新率线性上升：
   59.06 → 73.86 → **88.56 Hz**，画面和 vblank 均稳定。因此 **30 MHz/88.56 Hz 是本次按面板 DCLK 规格上限得到的已验证上限**。
3. 如果要超过 88.56 Hz，只能在 DCLK 不超过 30 MHz 的前提下进一步压缩消隐。按规格表的最小消隐（各 2）理论上可到约
   `30e6 / ((480+2+2+2)*(480+2+2+2)) ≈ 127 Hz`，但这需要重新设计/验证面板内部 TCON/GIP 时序，
   已经超出厂商验证配置；本次没有把它作为可用版本，也不建议在没有 ST7701 时序表支持的情况下使用。
4. DSI 链路每 lane 500 Mbps（实测 504 Mbps）在 2-lane RGB888 下足以支持到 30 MHz DCLK（30 MHz 时理论需求约 400 Mbps），因此 DSI 带宽不是本次上限的瓶颈。

## 最优值建议

| 使用场景 | 推荐 | 理由 |
|---|---|---|
| 视频 / 60 fps 内容 | **20 MHz，VFP=41：59.973 Hz** | 整数 DCLK 时钟、低抖动，接近精确 60 Hz；比 20 MHz/VFP=50 的 59.06 Hz 更接近 60 fps 节奏。精确 20.32344 MHz 方案抖动大，不推荐。 |
| UI / 高刷新 / 动画 | **30 MHz，VFP=50：88.563 Hz** | 已验证的最高稳定刷新率，DCLK 达面板规格上限；但 88.56 Hz 不是 60 fps 的整数倍，视频可能有节奏重复/抖动。 |
| 中间档 | 25 MHz，73.858 Hz | 本次测试稳定，但未保留为发布版本（两个版本限制）；可由生成器重新生成。 |

最终保留的两个版本：

- **current**：20 MHz、VFP=41、59.973 Hz，视频约 60 Hz 最优；
- **previous**：30 MHz、VFP=50、88.563 Hz，已验证高刷新上限。

旧的 59.03 Hz 基线不再保留；如需回退到它，可在生成器中设置 `--pclk-hz 20000000` 且保持 VFP=50。

## 说明

本报告来自开发阶段的板端测试。测试用的 C 程序、DTS 生成器、测试 p2 镜像和临时文件不属于这个以部署为目的的仓库；
仓库只保留 `current`/`previous` 两个版本的配置和部署镜像，作为已验证结果的参考。
