#!/bin/bash
# 67Disk 构建脚本。
# 所有产物固定写入项目内的 build/（可以是指向其他磁盘的符号链接），没有配置项。
#
#   ./build.sh          编译并打包 build/67Disk.app
#   ./build.sh run      编译后启动
#   ./build.sh test     编译并运行核心逻辑测试
#   ./build.sh clean    只删除 build/67Disk.app 和 build/67disk-cache
set -euo pipefail
cd "$(dirname "$0")"

BUILD="$PWD/build"
APP="$BUILD/67Disk.app"
# 中间文件全部放进一个专用名字的子目录，build/ 指向别处时不会碰到已有的同名内容。
CACHE="$BUILD/67disk-cache"

# 链接目标不存在（例如 HDD 没挂载）时直接报错，绝不悄悄写回系统盘。
if [[ -L "$BUILD" && ! -d "$BUILD" ]]; then
    echo "错误：build 是指向 $(readlink "$BUILD") 的符号链接，但目标不可用。请检查磁盘是否已挂载。" >&2
    exit 1
fi

SWIFTC=(xcrun -sdk macosx swiftc
    -target "$(uname -m)-apple-macos14.0"
    -swift-version 5
    -module-cache-path "$CACHE/module-cache")

build_app() {
    mkdir -p "$BUILD"

    # 图标只在缺失或脚本更新时重新生成。
    local icns="$CACHE/icon/AppIcon.icns"
    if [[ ! -f "$icns" || Tools/MakeIcon.swift -nt "$icns" ]]; then
        echo "==> 生成图标"
        rm -rf "$CACHE/icon"
        mkdir -p "$CACHE/icon/AppIcon.iconset"
        "${SWIFTC[@]}" Tools/MakeIcon.swift -o "$CACHE/icon/make-icon"
        "$CACHE/icon/make-icon" "$CACHE/icon/AppIcon.iconset"
        iconutil -c icns "$CACHE/icon/AppIcon.iconset" -o "$icns"
    fi

    echo "==> 编译"
    rm -rf "$APP"
    mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
    "${SWIFTC[@]}" -O -whole-module-optimization -parse-as-library \
        -module-name SixtySevenDisk \
        Sources/Core/*.swift Sources/App/*.swift \
        -o "$APP/Contents/MacOS/67Disk"

    cp Resources/Info.plist "$APP/Contents/Info.plist"
    cp "$icns" "$APP/Contents/Resources/AppIcon.icns"
    codesign --force --sign - "$APP"
    echo "==> 完成：build/67Disk.app"
}

run_tests() {
    mkdir -p "$CACHE/tests"
    "${SWIFTC[@]}" -O -module-name CoreTests \
        Sources/Core/*.swift Tests/main.swift \
        -o "$CACHE/tests/core-tests"
    "$CACHE/tests/core-tests" "$CACHE/tests"
}

case "${1:-build}" in
    build) build_app ;;
    run)   build_app; open "$APP" ;;
    test)  run_tests ;;
    clean) rm -rf "$APP" "$CACHE" ;;
    *)     echo "用法：$0 [build|run|test|clean]" >&2; exit 2 ;;
esac
