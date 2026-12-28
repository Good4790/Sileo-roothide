#!/bin/bash
# 构建 RootHide / ElleKit 用的 Sileo（只出 iphoneos-arm64e 包）
# 运行环境：macOS + Xcode（本机没装 Theos 也能跑，但 PATH 里要有 ldid 与 dpkg-deb）
# 用法：./build_roothide.sh            产物在 packages/
#       SILEO_VERSION=2.5.1-20 ./build_roothide.sh

set -euo pipefail
cd "$(dirname "$0")"

# RootHide 用 arm64e；PREFIX 为空（不写 /var/jb），Makefile 里已按平台处理好
PLATFORM="${SILEO_PLATFORM:-iphoneos-arm64e}"

# 你的环境是 ElleKit 1.2-3，所以依赖写 ellekit 而不是 mobilesubstrate
DEPS="${DEB_DEPENDS:-firmware (>= 11.0), firmware(>=12.2) | org.swift.libswift (>=5.0), ellekit (>= 1.2-3), coreutils (>= 8.32-4), dpkg (>= 1.20.0), apt (>= 2.3.0), libzstd1}"

# 你机器上装的是 2.5.1-19，这里默认出 -20，装的时候才算“升级”而不是降级
VERSION="${SILEO_VERSION:-2.5.1-20}"

echo "平台     : $PLATFORM"
echo "版本     : $VERSION"
echo "依赖     : $DEPS"

for bin in ldid dpkg-deb; do
    command -v "$bin" >/dev/null 2>&1 || { echo "缺少 $bin，请先安装（brew install ldid dpkg 或 Procursus bootstrap）"; exit 1; }
done

make clean || true
make package \
    DEBUG=0 \
    ALL_BOOTSTRAPS=0 \
    SILEO_PLATFORM="$PLATFORM" \
    SILEO_VERSION="$VERSION" \
    DEB_DEPENDS="$DEPS"

echo
echo "==== 产物 ===="
ls -lh packages/
echo
echo "安装：把 packages/*.deb 传到手机，用 Sileo 打开安装，或"
echo "      ssh 后执行 dpkg -i /var/mobile/…/org.coolstar.sileo_${VERSION}_${PLATFORM}.deb && uicache -a"
