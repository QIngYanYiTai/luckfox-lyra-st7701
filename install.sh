#!/bin/bash
# Luckfox Lyra Zero W + DE040_ST7701 480x480: one-shot boot image deployment.
# It replaces only the boot partition (p2), verifies the result, and reboots.
# The tested system and the original p2 backup come from the community Ubuntu image
# https://github.com/onepiecettt/luckfox-ubuntu-images (not a Luckfox official release).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TEMP_IMAGE=""
TEMP_GZ=""
cleanup() {
    if [ -n "${TEMP_IMAGE:-}" ] && [ -f "$TEMP_IMAGE" ]; then
        rm -f "$TEMP_IMAGE"
    fi
    if [ -n "${TEMP_GZ:-}" ] && [ -f "$TEMP_GZ" ]; then
        rm -f "$TEMP_GZ"
    fi
}
trap cleanup EXIT

FACTORY_P2_SHA256="4f162edec6a91d12b48e6c83e33780d9605cc7995e75a4fc0b991f444a73e1e4"
LEGACY_P2_SHA256="bd88d20d33e74430cd4f6d638c59f2df37b461066e8f7c5c30c83962d6c834dc"
BACKUP_DIR="${BACKUP_DIR:-/home/lyra/p2_backups}"
VERSION="current"
DO_REBOOT=1
CHECK_ONLY=0
FORCE=0

manifest_sha() {
    local dir="$1" name="$2"
    tr -d '\r' < "$dir/SHA256SUMS" | awk -v n="$name" '$2 == n {print $1; exit}'
}

version_target_sha() {
    local dir="$1"
    if [ -f "$dir/p2.img.sha256" ]; then
        tr -d '\r' < "$dir/p2.img.sha256" | awk 'NF {print $1; exit}'
    elif [ -f "$dir/SHA256SUMS" ]; then
        manifest_sha "$dir" p2.img
    fi
}

expand_p2_gz() {
    local src="$1" dst="$2"
    if command -v gzip >/dev/null 2>&1; then
        gzip -dc "$src" > "$dst"
    elif command -v python3 >/dev/null 2>&1; then
        python3 - "$src" "$dst" <<'PY'
import gzip
import shutil
import sys
with gzip.open(sys.argv[1], "rb") as src, open(sys.argv[2], "wb") as dst:
    shutil.copyfileobj(src, dst)
PY
    else
        echo "需要 gzip 或 python3 来解压 p2.img.gz" >&2
        return 1
    fi
}

set_target_from_gz_image() {
    local gz_path="$1" gz_expected="$2" version_dir="$3"
    if [ "$(sha256sum "$gz_path" | awk '{print $1}')" != "$gz_expected" ]; then
        echo "压缩镜像哈希不匹配: $gz_path" >&2
        return 1
    fi
    if [ ! -f "$version_dir/p2.img.sha256" ]; then
        echo "缺少 $version_dir/p2.img.sha256" >&2
        return 1
    fi
    EXPECTED_TARGET_SHA="$(tr -d '\r' < "$version_dir/p2.img.sha256" | awk 'NF {print $1; exit}')"
    if [ -z "$EXPECTED_TARGET_SHA" ]; then
        echo "$version_dir/p2.img.sha256 为空或格式不正确" >&2
        return 1
    fi
    TEMP_IMAGE="$(mktemp "${TMPDIR:-/tmp}/p2.img.XXXXXX")"
    expand_p2_gz "$gz_path" "$TEMP_IMAGE"
    TARGET_IMAGE="$TEMP_IMAGE"
}

usage() {
    cat <<EOF
用法:
  sudo bash "$0" [--version current|previous|factory] [--rollback]
                 [--check] [--no-reboot] [--force]

  current   (默认) 60 Hz 视频优化版: 20 MHz, VFP=41, 实测 59.973 Hz
  previous  高刷新版: 30 MHz, 实测 88.563 Hz
  factory   恢复镜像原始 p2 (使用 ${BACKUP_DIR}/factory_p2.img 或 ./factory/p2.img)
  --rollback    等同于 --version previous
  --check       只检查设备和镜像，不写入
  --no-reboot   写入并校验成功后不自动重启
  --force       允许覆盖未知的当前 p2 (有风险，默认拒绝)

刷写前会自动备份当前 p2 到 ${BACKUP_DIR}/last_before_flash.img；
如果首次在未修改的镜像系统上运行，还会保留 ${BACKUP_DIR}/factory_p2.img。
current/previous 支持 p2.img、p2.img.gz 或 p2.img.gz.part* 分段；压缩镜像会先拼接/解压到临时文件并校验未压缩哈希。
EOF
}

while [ "$#" -gt 0 ]; do
    case "$1" in
        --version)
            if [ "$#" -lt 2 ]; then usage >&2; exit 2; fi
            VERSION="$2"
            shift 2
            ;;
        --rollback)
            VERSION="previous"
            shift
            ;;
        --no-reboot)
            DO_REBOOT=0
            shift
            ;;
        --check)
            CHECK_ONLY=1
            shift
            ;;
        --force)
            FORCE=1
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "未知参数: $1" >&2
            usage >&2
            exit 2
            ;;
    esac
done

case "$VERSION" in
    current|previous|factory) ;;
    *) echo "--version 只能是 current、previous 或 factory" >&2; exit 2 ;;
esac

if [ "$(id -u)" -ne 0 ]; then
    echo "需要 root 权限，请执行: sudo bash \"$0\"" >&2
    exit 1
fi

TARGET_IMAGE=""
EXPECTED_TARGET_SHA=""
VERSION_NAME=""
VER_DIR=""

if [ "$VERSION" = "factory" ]; then
    if [ -f "$BACKUP_DIR/factory_p2.img" ]; then
        TARGET_IMAGE="$BACKUP_DIR/factory_p2.img"
    elif [ -f "$SCRIPT_DIR/factory/p2.img" ]; then
        TARGET_IMAGE="$SCRIPT_DIR/factory/p2.img"
    else
        echo "找不到镜像原始 p2 备份。请先把镜像原始 p2 放到 $BACKUP_DIR/factory_p2.img" >&2
        exit 1
    fi
    VERSION_NAME="factory"
    EXPECTED_TARGET_SHA="$(sha256sum "$TARGET_IMAGE" | awk '{print $1}')"
else
    VER_DIR="$SCRIPT_DIR/$VERSION"
    if [ ! -d "$VER_DIR" ] || [ ! -f "$VER_DIR/SHA256SUMS" ]; then
        echo "安装包不完整，缺少 $VER_DIR 或 SHA256SUMS" >&2
        exit 1
    fi
    if [ -f "$VER_DIR/p2.img" ]; then
        EXPECTED_TARGET_SHA="$(manifest_sha "$VER_DIR" p2.img)"
        if [ -z "$EXPECTED_TARGET_SHA" ]; then
            echo "无法在 $VER_DIR/SHA256SUMS 中找到 p2.img 的哈希" >&2
            exit 1
        fi
        TARGET_IMAGE="$VER_DIR/p2.img"
    elif [ -f "$VER_DIR/p2.img.gz" ]; then
        GZ_EXPECTED_SHA="$(manifest_sha "$VER_DIR" p2.img.gz)"
        if [ -z "$GZ_EXPECTED_SHA" ]; then
            echo "无法在 $VER_DIR/SHA256SUMS 中找到 p2.img.gz 的哈希" >&2
            exit 1
        fi
        echo "解压 $VER_DIR/p2.img.gz ..."
        set_target_from_gz_image "$VER_DIR/p2.img.gz" "$GZ_EXPECTED_SHA" "$VER_DIR"
    elif compgen -G "$VER_DIR/p2.img.gz.part*" >/dev/null; then
        if [ ! -f "$VER_DIR/p2.img.gz.sha256" ]; then
            echo "缺少 $VER_DIR/p2.img.gz.sha256" >&2
            exit 1
        fi
        GZ_EXPECTED_SHA="$(tr -d '\r' < "$VER_DIR/p2.img.gz.sha256" | awk 'NF {print $1; exit}')"
        if [ -z "$GZ_EXPECTED_SHA" ]; then
            echo "$VER_DIR/p2.img.gz.sha256 为空或格式不正确" >&2
            exit 1
        fi
        TEMP_GZ="$(mktemp "${TMPDIR:-/tmp}/p2.img.gz.XXXXXX")"
        : > "$TEMP_GZ"
        FOUND_PART=0
        for part in "$VER_DIR"/p2.img.gz.part*; do
            [ -f "$part" ] || continue
            FOUND_PART=1
            part_name="${part##*/}"
            PART_SHA="$(manifest_sha "$VER_DIR" "$part_name")"
            if [ -z "$PART_SHA" ]; then
                echo "无法在 $VER_DIR/SHA256SUMS 中找到 $part_name 的哈希" >&2
                exit 1
            fi
            if [ "$(sha256sum "$part" | awk '{print $1}')" != "$PART_SHA" ]; then
                echo "分段哈希不匹配: $part" >&2
                exit 1
            fi
            cat "$part" >> "$TEMP_GZ"
        done
        if [ "$FOUND_PART" -ne 1 ]; then
            echo "未找到 p2.img.gz.part* 分段" >&2
            exit 1
        fi
        echo "拼接并解压 $VER_DIR/p2.img.gz.part* ..."
        set_target_from_gz_image "$TEMP_GZ" "$GZ_EXPECTED_SHA" "$VER_DIR"
    else
        echo "安装包不完整，缺少 $VER_DIR/p2.img、p2.img.gz 或 p2.img.gz.part*" >&2
        exit 1
    fi
    VERSION_NAME="$(tr -d '\r' < "$VER_DIR/VERSION" | awk -F': ' '/^name:/ {print $2}' 2>/dev/null || echo "$VERSION")"
fi

TARGET_SIZE="$(stat -c%s "$TARGET_IMAGE")"
if [ "$TARGET_SIZE" != "12582912" ]; then
    echo "目标镜像大小不是 12 MiB: $TARGET_SIZE" >&2
    exit 1
fi
ACTUAL_TARGET_SHA="$(sha256sum "$TARGET_IMAGE" | awk '{print $1}')"
if [ "$ACTUAL_TARGET_SHA" != "$EXPECTED_TARGET_SHA" ]; then
    echo "目标镜像哈希不匹配: $ACTUAL_TARGET_SHA != $EXPECTED_TARGET_SHA" >&2
    exit 1
fi

ROOT_SRC="$(findmnt -n -o SOURCE /)"
ROOT_REAL="$(readlink -f "$ROOT_SRC")"
case "$ROOT_REAL" in
    /dev/mmcblk*p[0-9]*) BOOT_DEV="${ROOT_REAL%p[0-9]*}p2" ;;
    /dev/sd*[0-9]*) BOOT_DEV="${ROOT_REAL%[0-9]*}2" ;;
    *)
        echo "无法从根设备 $ROOT_REAL 推导 boot p2，已中止" >&2
        exit 1
        ;;
esac
if [ ! -b "$BOOT_DEV" ]; then
    echo "boot 分区不存在: $BOOT_DEV" >&2
    exit 1
fi
if grep -q "^${BOOT_DEV}[[:space:]]" /proc/mounts; then
    echo "$BOOT_DEV 当前已挂载，请先卸载再运行" >&2
    exit 1
fi

BLOCKDEV="$(command -v blockdev || true)"
if [ -z "$BLOCKDEV" ]; then BLOCKDEV="/usr/sbin/blockdev"; fi
BOOT_SIZE="$("$BLOCKDEV" --getsize64 "$BOOT_DEV" 2>/dev/null || echo 0)"
if [ "$BOOT_SIZE" != "12582912" ]; then
    echo "boot 分区大小不是 12 MiB: $BOOT_SIZE；该 Ubuntu 镜像布局不受支持" >&2
    exit 1
fi

CURRENT_SHA="$(sha256sum "$BOOT_DEV" | awk '{print $1}')"
ALLOWED_HASHES=("$FACTORY_P2_SHA256" "$LEGACY_P2_SHA256")
for v in current previous; do
    if [ -f "$SCRIPT_DIR/$v/SHA256SUMS" ]; then
        h="$(version_target_sha "$SCRIPT_DIR/$v")"
        if [ -n "$h" ]; then ALLOWED_HASHES+=("$h"); fi
    fi
done
KNOWN=0
for h in "${ALLOWED_HASHES[@]}"; do
    if [ "$CURRENT_SHA" = "$h" ]; then KNOWN=1; fi
done
if [ "$KNOWN" -ne 1 ] && [ "$FORCE" -ne 1 ]; then
    echo "当前 p2 不是已知版本，已拒绝写入。" >&2
    echo "  当前 SHA-256: $CURRENT_SHA" >&2
    echo "  已知 SHA-256: ${ALLOWED_HASHES[*]}" >&2
    echo "如果确认要用本包覆盖，请加 --force（风险自负）。" >&2
    exit 1
fi

echo "版本:       $VERSION_NAME"
echo "根设备:     $ROOT_REAL"
echo "启动分区:   $BOOT_DEV"
echo "当前 p2:    $CURRENT_SHA"
echo "目标 p2:    $ACTUAL_TARGET_SHA"
echo "备份目录:   $BACKUP_DIR"
echo "是否重启:   $DO_REBOOT"

if [ "$CHECK_ONLY" -eq 1 ]; then
    echo "检查完成，未写入任何数据。"
    exit 0
fi

mkdir -p "$BACKUP_DIR"
if [ "$CURRENT_SHA" = "$FACTORY_P2_SHA256" ] && [ ! -f "$BACKUP_DIR/factory_p2.img" ]; then
    echo "保存镜像原始 p2 备份..."
    dd if="$BOOT_DEV" of="$BACKUP_DIR/factory_p2.img" bs=1M
    sync
    if [ "$(sha256sum "$BACKUP_DIR/factory_p2.img" | awk '{print $1}')" != "$CURRENT_SHA" ]; then
        echo "镜像原始备份校验失败" >&2
        exit 1
    fi
fi

echo "备份当前 p2 到 $BACKUP_DIR/last_before_flash.img ..."
dd if="$BOOT_DEV" of="$BACKUP_DIR/last_before_flash.img" bs=1M
sync
if [ "$(sha256sum "$BACKUP_DIR/last_before_flash.img" | awk '{print $1}')" != "$CURRENT_SHA" ]; then
    echo "当前 p2 备份校验失败" >&2
    exit 1
fi

echo "写入 $TARGET_IMAGE 到 $BOOT_DEV ..."
dd if="$TARGET_IMAGE" of="$BOOT_DEV" bs=1M conv=fsync
sync
NEW_SHA="$(sha256sum "$BOOT_DEV" | awk '{print $1}')"
if [ "$NEW_SHA" != "$EXPECTED_TARGET_SHA" ]; then
    echo "写入后校验失败: $NEW_SHA != $EXPECTED_TARGET_SHA" >&2
    echo "原 p2 备份: $BACKUP_DIR/last_before_flash.img" >&2
    exit 1
fi
echo "写入并校验成功。"

if [ "$DO_REBOOT" -eq 1 ]; then
    echo "即将重启。"
    sync
    reboot
else
    echo "未重启。请手动执行 sync && reboot 使新 boot 镜像生效。"
fi
