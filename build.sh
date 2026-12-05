#!/usr/bin/env bash
# 小花手帐 Flutter 壳 —— 唯一打包入口
# 用法：./build.sh            打完自动拷进手帐下载目录
#       ./build.sh --no-copy  只打包
# 说明：这个脚本钉死了四件事，缺一样就会打出坏包：
#   1) 源码树就是本目录（别再拿 临时输出/build-v08 里的旧副本）
#   2) 工具链在 ~/toolchains（flutter / jdk / android-sdk / gradle 缓存）
#   3) HAND_BASE 由环境变量或 ~/灯芯/日常/.hand-base 注入（末尾自动补 /）
#   4) PANEL_KEY 由 ~/灯芯/日常/.harness-token 注入
#
# 2026-12-05：0.36.2 就是漏了 HAND_BASE，手机上一打开就报
#   Invalid argument(s): No host specified in URI api/reports
# 从此每次打完都回读 libapp.so：地址和口令必须都搜得到，否则不出包。
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$HERE"

fail() { echo "ERROR: $*" >&2; exit 1; }

export JAVA_HOME=/home/yao/toolchains/jdk
export PATH="$JAVA_HOME/bin:/home/yao/toolchains/flutter/bin:/home/yao/toolchains/git-env/bin:$PATH"
export ANDROID_HOME=/home/yao/toolchains/android-sdk
export ANDROID_SDK_ROOT="$ANDROID_HOME"
export GRADLE_USER_HOME=/home/yao/toolchains/gradle-home

# 手帐服务地址：机器本地文件优先，环境变量可覆盖。
BASE_FILE="$HOME/灯芯/日常/.hand-base"
BASE="${HAND_BASE:-}"
if [ -z "$BASE" ] && [ -f "$BASE_FILE" ]; then
  BASE="$(tr -d '[:space:]' < "$BASE_FILE")"
fi
[ -n "$BASE" ] || fail "缺少手帐服务地址：export HAND_BASE=https://主机:8443/ 或写 $BASE_FILE"
[[ "$BASE" == */ ]] || BASE="$BASE/"
BASE_HOST="$(printf '%s' "$BASE" | sed -E 's#^[a-z]+://##; s#[:/].*$##')"
[ -n "$BASE_HOST" ] || fail "HAND_BASE 不像一个网址：$BASE"

TOKEN_FILE="$HOME/灯芯/日常/.harness-token"
[ -f "$TOKEN_FILE" ] || fail "缺少 $TOKEN_FILE，PANEL_KEY 无从注入"
PANEL_KEY="$(tr -d '[:space:]' < "$TOKEN_FILE")"
[ -n "$PANEL_KEY" ] || fail "$TOKEN_FILE 是空的"

VERSION="$(grep -m1 '^version:' pubspec.yaml | sed 's/^version: *//')"
NAME="${VERSION%%+*}"

echo "==> 打包 $NAME（$VERSION）  服务地址 $BASE"
flutter build apk --release --target-platform android-arm64 \
  --dart-define=HAND_BASE="$BASE" \
  --dart-define=PANEL_KEY="$PANEL_KEY"

APK="build/app/outputs/flutter-apk/app-release.apk"
[ -f "$APK" ] || fail "没找到构建产物 $APK"

# 三样必须齐：Dart 快照、Java 侧、原生库
BT="$ANDROID_HOME/build-tools/37.0.0"
[ -x "$BT/apksigner" ] && "$BT/apksigner" verify --print-certs "$APK" | head -2
LIST="$(unzip -Z1 "$APK")"
case "$LIST" in *"lib/arm64-v8a/libapp.so"*) ;; *) fail "缺 libapp.so" ;; esac
case "$LIST" in *"classes.dex"*) ;; *) fail "缺 classes.dex" ;; esac

# 编译期参数回读：地址/口令不在 libapp.so 里就是坏包，宁可不出门
BASE_HIT=$(unzip -p "$APK" lib/arm64-v8a/libapp.so | strings -a | grep -Fc "$BASE_HOST" || true)
[ "${BASE_HIT:-0}" -gt 0 ] || fail "HAND_BASE（$BASE_HOST）没编进 libapp.so，这个包装上去连不上"
TOKEN_HIT=$(unzip -p "$APK" lib/arm64-v8a/libapp.so | strings -a | grep -Fc "$PANEL_KEY" || true)
[ "${TOKEN_HIT:-0}" -gt 0 ] || fail "PANEL_KEY 没编进 libapp.so，小助手会 401"

if [ "${1:-}" != "--no-copy" ]; then
  DEST_DIR="$HOME/灯芯/日常/web/downloads"
  mkdir -p "$DEST_DIR"
  DEST="$DEST_DIR/xiaohua-$NAME.apk"
  cp "$APK" "$DEST"
  chmod 644 "$DEST"
  echo "==> 已发布：$DEST"
  echo "    手机 ${BASE}downloads/xiaohua-$NAME.apk"
  echo "    电脑 http://127.0.0.1:8765/downloads/xiaohua-$NAME.apk"
else
  echo "==> 产物：$HERE/$APK"
fi
