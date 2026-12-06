#!/usr/bin/env bash
# 出正式包：arm64 单 ABI + 注入服务地址与面板口令，并发布到网页 downloads。
#
# 为什么必须走这个脚本：kPanelKey 是编译期 String.fromEnvironment('PANEL_KEY')，
# 漏掉 --dart-define 时包能装、页面能开，但小助手发消息会 401「口令不对」，
# 面板数据也会读不到（v0.14.1 首包就是这么发出去的）。
#
# 2026-11-30 补的拦截（v0.26.0 发版时版本号是手改的，整条链没人拦）：
#   1. 口令文件必须在、非空；
#   2. 版本号必须比 downloads 里最新那版升：名字要变、versionCode 要变大，
#      不许倒退；第一版之前没有旧包时跳过比较；
#   3. 构建完用 aapt2 回读包里真实的 versionName/versionCode，和 pubspec 对不上
#      就失败（防 Gradle 缓存拿旧清单）；
#   4. libapp.so 里必须搜得到口令；发布后再回读一次版本。
#   5. HAND_BASE 必须注入并回读——0.36.2 漏过一次，装到手机上所有接口都报
#      "No host specified in URI api/reports"。
# --check 只跑 1、2 两步，不构建、不发布，用来先看会不会被拦。
set -euo pipefail
cd "$(dirname "$0")/.."

CHECK_ONLY=0
[ "${1:-}" = "--check" ] && CHECK_ONLY=1

fail() {
  echo "ERROR: $*" >&2
  exit 1
}

# shellcheck disable=SC1090
source ~/灯芯/日常/tools/flutter-env.sh

TOKEN_FILE="$HOME/灯芯/日常/.harness-token"
[ -f "$TOKEN_FILE" ] || fail "口令文件不存在：$TOKEN_FILE（先跑一次面板初始化，或从备份恢复）"
TOKEN=$(tr -d '[:space:]' < "$TOKEN_FILE")
[ -n "$TOKEN" ] || fail "$TOKEN_FILE 是空的"

# 服务地址：环境变量优先，否则读机器本地的 .hand-base（不进仓库）
BASE_FILE="$HOME/灯芯/日常/.hand-base"
BASE="${HAND_BASE:-}"
if [ -z "$BASE" ] && [ -f "$BASE_FILE" ]; then
  BASE=$(tr -d '[:space:]' < "$BASE_FILE")
fi
[ -n "$BASE" ] || fail "缺少手帐服务地址：export HAND_BASE=https://主机:8443/ 或写 $BASE_FILE"
[[ "$BASE" == */ ]] || BASE="$BASE/"
BASE_HOST=$(printf '%s' "$BASE" | sed -E 's#^[a-z]+://##; s#[:/].*$##')
[ -n "$BASE_HOST" ] || fail "HAND_BASE 不像一个网址：$BASE"

VERSION=$(awk '/^version:/{print $2}' pubspec.yaml)   # 例如 0.14.2+16
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+\+[0-9]+$ ]] \
  || fail "pubspec 里的 version 不是 0.0.0+0 的格式：$VERSION"
NAME=${VERSION%%+*}                                   # 例如 0.14.2
CODE=${VERSION#*+}

DOWNLOADS="${DOWNLOADS_DIR:-$HOME/灯芯/日常/web/downloads}"
AAPT2=$(ls -1 "$ANDROID_HOME"/build-tools/*/aapt2 2>/dev/null | sort -V | tail -1 || true)
[ -n "$AAPT2" ] && [ -x "$AAPT2" ] || fail "找不到 aapt2（看 \$ANDROID_HOME/build-tools/*/aapt2）"

# 读包里真实的 versionCode / versionName：输出「52 0.26.0」
apk_meta() {
  "$AAPT2" dump badging "$1" 2>/dev/null \
    | sed -n "s/.*versionCode='\([0-9]*\)'.*versionName='\([^']*\)'.*/\1 \2/p" \
    | head -1
}

# 和 downloads 里最新的一版比，必须名字变、code 变大、整体不倒退
check_version() {
  local new_name=$1 new_code=$2
  local latest old_meta old_code old_name
  # 现役命名是 xiaohua-<版本>.apk（build.sh 的产物名）；小花手帐-flutter-v* 是 0.36 时代的老名字
  latest=$(ls -1 "$DOWNLOADS"/xiaohua-*.apk 2>/dev/null | sort -V | tail -1 || true)
  [ -n "$latest" ] || latest=$(ls -1 "$DOWNLOADS"/小花手帐-flutter-v*.apk 2>/dev/null | sort -V | tail -1 || true)
  if [ -z "$latest" ]; then
    echo "没有已发布包，跳过版本比较"
    return 0
  fi
  old_meta=$(apk_meta "$latest")
  [ -n "$old_meta" ] || fail "读不出 $latest 的版本号，先确认这个包是完整的"
  read -r old_code old_name <<< "$old_meta"
  echo "上一版：v$old_name+$old_code    本次：v$new_name+$new_code"

  [ "$new_code" -gt "$old_code" ] \
    || fail "versionCode 没升（$old_code → $new_code）：pubspec 里 version 加 1，例如 ${new_name}+$((old_code + 1))"
  [ "$new_name" != "$old_name" ] \
    || fail "版本名没升（还是 v$new_name）：applicationId 不变时同名覆盖安装，用户看不出换了包"

  # 0.10.0 比 0.9.0 新，但 0.9.0 比 0.10.0 旧——用 sort -V 判，不按字典序
  local newest
  newest=$(printf '%s\n%s\n' "$old_name" "$new_name" | sort -V | tail -1)
  [ "$newest" = "$new_name" ] || fail "本次 v$new_name 比已发布的 v$old_name 还旧，不能往回发"
}

check_version "$NAME" "$CODE"

if [ "$CHECK_ONLY" = 1 ]; then
  echo "版本与口令检查通过（--check，不构建）"
  exit 0
fi

flutter build apk --release --target-platform android-arm64 \
  --dart-define=HAND_BASE="$BASE" \
  --dart-define=PANEL_KEY="$TOKEN"

APK=build/app/outputs/flutter-apk/app-release.apk
[ -f "$APK" ] || fail "没找到构建产物 $APK"

# 包里回读版本：构建缓存没吃新 pubspec 时，这里会先发现
BUILT_META=$(apk_meta "$APK")
[ -n "$BUILT_META" ] || fail "读不出 $APK 的版本号"
read -r BUILT_CODE BUILT_NAME <<< "$BUILT_META"
[ "$BUILT_NAME" = "$NAME" ] \
  || fail "包里的 versionName 是 $BUILT_NAME，pubspec 写的是 $NAME（Gradle 可能吃了旧清单，先 flutter clean）"
[ "$BUILT_CODE" = "$CODE" ] \
  || fail "包里的 versionCode 是 $BUILT_CODE，pubspec 写的是 $CODE（同上）"

# grep -aq 在 6MB 的 libapp.so 上会假阴性（把整个 so 当成一行，撞上 grep 的行长度上限），
# v0.20.2 就这么误报过一次。先过 strings 再按固定串匹配，才是可靠的校验。
# 注意别用 grep -q：它一命中就退出，strings 收到 SIGPIPE，
# 脚本开着 pipefail 时整条管道会被判失败——v0.22.0 又误报过一次。
# grep -c 会读完整个输入，不会提前断开。
HIT=$(unzip -p "$APK" lib/arm64-v8a/libapp.so | strings -a | grep -Fc "$TOKEN")
[ "${HIT:-0}" -gt 0 ] \
  || fail "口令没编进 libapp.so，别发这个包"

# 地址同样要回读：0.36.2 只验了口令，漏了地址，装上去所有接口都连不上
BASE_HIT=$(unzip -p "$APK" lib/arm64-v8a/libapp.so | strings -a | grep -Fc "$BASE_HOST" || true)
[ "${BASE_HIT:-0}" -gt 0 ] \
  || fail "服务地址（$BASE_HOST）没编进 libapp.so，别发这个包"

OUT="$DOWNLOADS/xiaohua-$NAME.apk"
cp "$APK" "$OUT"
cp "$APK" "$DOWNLOADS/flutter.apk"
chmod 644 "$OUT" "$DOWNLOADS/flutter.apk"

# 发布后按落盘文件再核一次，避免 cp 到一半或路径写错
OUT_META=$(apk_meta "$OUT")
[ "$OUT_META" = "$BUILT_META" ] || fail "发布出去的包版本对不上：$OUT"

sha256sum "$OUT"
echo "已发布：$OUT（versionName $BUILT_NAME，versionCode $BUILT_CODE）"
