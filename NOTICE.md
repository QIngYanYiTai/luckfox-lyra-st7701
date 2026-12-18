# Third-party and firmware notice

This project is not affiliated with or endorsed by Luckfox, Rockchip, Espressif, the
display/module vendor, or the maintainers of the Ubuntu image referenced below.

The MIT License in [LICENSE](LICENSE) applies only to the original scripts, documentation,
and configuration authored for this project. It does not grant rights to the boot image from
the Ubuntu image referenced below, the kernel, vendor initialization data, or other
third-party components described below; those remain subject to their own licenses.

## Testing image

The Ubuntu system used for testing is the community image at
[onepiecettt/luckfox-ubuntu-images](https://github.com/onepiecettt/luckfox-ubuntu-images).
It is not a Luckfox official release.

## Boot images

`current/p2.img.gz.part00..02` and `previous/p2.img.gz.part00..02` are gzip-compressed,
segmented modified copies of the boot partition of that Ubuntu image used for testing
(assembled p2.img.gz SHA-256 in `p2.img.gz.sha256`; uncompressed p2 SHA-256 in
`p2.img.sha256`). They contain the kernel, resource image, and device tree data from that
image. Only the resource DTB and its hashes differ from the original boot partition.
The Linux kernel is licensed under GPL-2.0; kernel source availability is governed by the
image and its upstream sources. Other components may be subject to vendor terms. Users are
responsible for complying with those terms before redistributing these images.

## Display initialization data

The ST7701 initialization sequence was obtained from the vendor-provided DE040_ST7701
ESP32-P4 test package and adapted for the Linux panel driver (RGB888, SWRESET). The original
vendor test code and specifications remain the property of their respective owners.

## Other references

- Linux kernel panel drivers and documentation
- Espressif ESP-IDF DPI / ESP LCD ST7701 component
- Raspberry Pi kernel and documentation

No third-party source trees are included in this repository; references are cited in the docs.
