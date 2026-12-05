#!/usr/bin/env bash
# 小花手帐 Flutter 壳 —— 唯一打包入口
# 用法：./build.sh            打完自动拷进手帐下载目录
#       ./build.sh --no-copy  只打包
# 说明：这个脚本钉死了三件事，缺一样就会打出坏包：
#   1) 源码树就是本目录（别再拿 临时输出/build-v08 里的旧副本）
#   2) 工具链在 ~/toolchains（flutter / jdk / android-sdk / gradle 缓存）
#   3) PANEL_KEY 由 ~/灯芯/日常/.harness-token 注入
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$HERE"

export JAVA_HOME=/home/yao/toolchains/jdk
export PATH="$JAVA_HOME/bin:/home/yao/toolchains/flutter/bin:/home/yao/toolchains/git-env/bin:$PATH"
export ANDROID_HOME=/home/yao/toolchains/android-sdk
export ANDROID_SDK_ROOT="$ANDROID_HOME"
export GRADLE_USER_HOME=/home/yao/toolchains/gradle-home

TOKEN_FILE="$HOME/灯芯/日常/.harness-token"
[ -f "$TOKEN_FILE" ] || { echo "缺少 $TOKEN_FILE，PANEL_KEY 无从注入" >&2; exit 1; }
PANEL_KEY="$(tr -d '[:space:]' < "$TOKEN_FILE")"

VERSION="$(grep -m1 '^version:' pubspec.yaml | sed 's/^version: *//')"
NAME="${VERSION%%+*}"

echo "==> 打包 $NAME（$VERSION）"
flutter build apk --release --target-platform android-arm64 \
  --dart-define=PANEL_KEY="$PANEL_KEY"

APK="build/app/outputs/flutter-apk/app-release.apk"
[ -f "$APK" ] || { echo "没找到构建产物 $APK" >&2; exit 1; }

# 三样必须齐：Dart 快照、Java 侧、原生库
BT="$ANDROID_HOME/build-tools/37.0.0"
[ -x "$BT/apksigner" ] && "$BT/apksigner" verify --print-certs "$APK" | head -2
LIST="$(unzip -Z1 "$APK")"
case "$LIST" in *"lib/arm64-v8a/libapp.so"*) ;; *) echo "缺 libapp.so" >&2; exit 1;; esac
case "$LIST" in *"classes.dex"*) ;; *) echo "缺 classes.dex" >&2; exit 1;; esac

if [ "${1:-}" != "--no-copy" ]; then
  DEST_DIR="$HOME/灯芯/日常/web/downloads"
  mkdir -p "$DEST_DIR"
  DEST="$DEST_DIR/xiaohua-$NAME.apk"
  cp "$APK" "$DEST"
  echo "==> 已发布：$DEST"
  echo "    手机 https://yao-brn-gxxx.tail7577a5.ts.net:8443/downloads/xiaohua-$NAME.apk"
  echo "    电脑 http://127.0.0.1:8765/downloads/xiaohua-$NAME.apk"
else
  echo "==> 产物：$HERE/$APK"
fi
