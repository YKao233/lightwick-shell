# lightwick_shell —— 小花手帐的 Flutter 壳（v0.36.0，手机端主线）

一个**只做导航和容器**的壳：底栏六格是**面板 / 便笺 / 项目 / 收藏 / 报告 / 设置**（和网页版 dock 不同：便笺进底栏、体检上卡片墙），
「面板」是原生画的插画卡片墙，「便笺」是整份独立网页，其余四格是原来那份 `index.html` 里的视图；点卡片用 WebView 打开原页面。
网页本身一个字没改，页面还是 `~/灯芯/日常/web/` 里那些自包含 HTML。

包名 `com.lightwick.handbook`，**和 Java 壳 `com.lightwick.desk` 是两个 App**，可以并排装着互不影响。

> 2026-11-25 起这版是**手机端主线**（当前 v0.36.0+96），旧 Java 壳 1.30 退成回退存档。
> 本仓库是作者本机源码树 `~/OH-WorkSpace/xiaohua/lightwick_shell` 的**公开镜像**（本地那份不是 git，
> 改动前复制 `.bak-<日期>-<主题>`，再同步到这里）。服务地址、面板口令等机器相关的东西不在仓库里，见下面的构建说明。
>
> ⚠️ release 包用的是固定签名的 debug keystore `android/app/lightwick.keystore`（别名 `androiddebugkey`、密码 `android`，已入库），
> 换机器重建也能覆盖安装；它只用于自用安装包，正式发布前要换成自己的正式证书。

## 跑起来

```bash
git clone https://github.com/YKao233/lightwick-shell.git
cd lightwick-shell
source ~/灯芯/日常/tools/flutter-env.sh     # Flutter / JDK / Android SDK 都在这（作者本机的版本）
flutter run -d emulator-5554                 # 或接上真机
flutter build apk --release --target-platform android-arm64 \
  --dart-define=HAND_BASE=https://<主机>:8443/ \
  --dart-define=PANEL_KEY=$(tr -d '[:space:]' < ~/灯芯/日常/.harness-token)   # 两个都必填
```

`HAND_BASE` 是手帐服务地址，公开仓库里刻意留空；不传的话 App 里所有接口都会失败（模拟器访问宿主机用 `http://10.0.2.2:8765/`）。`PANEL_KEY` 是服务端 `.harness-token`，用于面板接口的 Cookie 握手；不传则项目/工程师面板读不到数据。两个都不写进代码。

产物 `build/app/outputs/flutter-apk/app-release.apk`（约 18 MB）。分发给手机上用的那份拷到
`~/灯芯/日常/web/downloads/小花手帐-flutter-v0.13.apk`（同时覆盖 `downloads/flutter.apk`），走你自己的服务地址 `https://<主机>:8443/downloads/...` 下载。

**`--target-platform android-arm64` 不能省。** 不带它会把 arm64 / armv7 / x86_64 三个 ABI 都塞进去，包从 18 MB 变成 51 MB。

调试时想让 App 连本机而不是 Tailscale 那条线：

```bash
flutter build apk --debug --target-platform android-x64 --dart-define=HAND_BASE=http://10.0.2.2:8765/
```

## 代码在哪儿、各管什么

| 文件 | 行数 | 职责 |
|---|---|---|
| `lib/main.dart` | 50 | 起 App：主题、深浅色、`HomePage` |
| `lib/home_page.dart` | 621 | 壳的首页：顶栏、插画卡片墙（横翻 + 圆点 + 下拉刷新）、六格底栏、四个网页页签的调度、返回键策略 |
| `lib/panels.dart` | 142 | 卡片墙要哪几张、每张的画与文案；顺序与编号照网页版首页对齐 |
| `lib/web_tab.dart` | 185 | 一个网页页签：无标题栏的 WebView、加载进度条、打不开时的错误卡 |
| `lib/viewer_page.dart` | 253 | 单个报告页容器：顶栏（返回 / 标题 / 刷新）+ WebView |
| `lib/pdf_page.dart` | — | PDF 阅读页（v0.21.0）：自己下文件、自己渲染，连续滚动 + 捏合缩放 + 页码跳页 |
| `lib/external_open.dart` | — | 把 office 文件交给 WPS/Office（v0.22.0）：下到 cache → FileProvider → 系统 Intent；带 noAppToOpen 等兜底提示 |
| `lib/web_kit.dart` | 50 | WebView 的公共活儿：站点根导航判定、`file://` 修补、文件选择接线、`?shell=1#view` 网址 |
| `lib/api.dart` | 131 | 取 `GET /api/reports`，解析成分组；相对路径 → 完整网址（中文逐段编码） |
| `lib/theme.dart` | 192 | 颜色、圆角、字体阶梯；`HomeSkin`（网页首页那套纸白/紫调）；跟随系统深浅色 |
| `lib/share_bridge.dart` | — | 系统分享接收（图片压 JPEG、视频/PDF/文档原样抄）、`DeskPage.share/save` 桥 |
| `lib/share_sheet.dart` | — | 分享落地那层：一律存进收藏夹，带文件清单与上传百分比 |
| `lib/agent/agent_page.dart` | — | 小助手页 = 一个页面两种模式：气泡、工具步骤、档位药丸、对话列表、记忆弹层 |
| `lib/agent/profiles.dart` | — | 拉服务端 `/api/chat/profiles` 的档位清单（标签、模型、够不够用、带不带工具）；拉不到只留「工作」一档，不挡开机 |
| `lib/agent/sessions.dart` | — | 对话索引 `sessions.json` + 纯聊天消息表 `plain/<id>.json`；老的单会话文件自动认领 |
| `lib/agent/chat_stream.dart` | — | 纯聊天档的 SSE 客户端：POST `/api/chat`，边收 `data:` 边画 |
| `lib/agent/hand_agent.dart` | — | 拼 system prompt（人设 + 折过的要点 + 记着的事）并造 `StatefulAgent` |
| `lib/agent/hand_tools.dart` | — | 六个工具：`list_notes` / `read_note` / `search` / `list_reports` / `remember` / `recall_memory` |
| `lib/agent/memory_client.dart` | — | 记忆的读写：`recall` / `list`（可带删掉的）/ `forget` / `restore` / `history` / `reportTurn`，全都不抛异常 |
| `lib/agent/memory_sheet.dart` | — | 「记着的事」弹层：列全部、逐条删、删掉的能放回来、点时钟看改动记录 |
| `lib/agent/history_fit.dart` | — | 历史超长时折成 `digest`，切点只落在她的话上（不拆工具调用对） |

数据只来自一个接口：`GET /api/reports`，返回 `{groups:[{name, items:[{title, path, mtime, size}]}], hidden:[]}`。
**注意 `mtime` 服务端给的是「秒」**，`HandItem._ms()` 统一换成毫秒，别再当毫秒直接用。

加一个面板不需要改 Dart 代码：把 HTML 放进 `~/灯芯/日常/web/reports/<分类>/`，首页下次加载就有。

## 小花助手 · 心声岛材质约定

- 小花助手的材质统一从 `lib/agent/agent_material.dart` 取。新增或修改页头、输入栏、下拉、选项列表、弹层、确认框和文字操作菜单时，复用 `SottoSkin`、`SottoGlass` 及对应的助手弹层入口；不要单独指定白底、遮罩、模糊或套用全局 `HomeSkin`。
- 要换材质，先改共用组件，再一起验收深浅色下的模型选择、对话、记忆和执行确认。消息气泡用同套令牌但不逐条做背景模糊；系统界面与手帐其它页面不受影响。

## 这个壳已经做到的

- 底栏六格：面板（原生卡片墙）/ 便笺（整份网页）/ 项目 / 收藏 / 报告 / 设置
- 面板卡片墙：8 张卡（股票面板、照片墙、Token面板、收藏夹、小说下载、摄影笔记、体检、工程师面板）、
  横翻带吸附、圆点跟随、点圆点跳页、下拉刷新、深色下插画自动反相
- 离开卡片墙去别的页签再回来，停在原来那张（`_wallIndex` 存在 `_HomePageState` 里）
- 点卡片用 WebView 打开原页面；返回键先回网页历史、到头才回「面板」，在「面板」上再按才退出 App
- 网页里的 `<input type=file>`：accept 全是图片（`image/*`）走 `image_picker` 相册；其余（`.mp4,.pdf,…` 这种扩展名列表）走 `file_picker` 系统文件选择器（v0.12）。收藏夹的「加图片 / 加文件」就是这两条
  选完的路径补成 `file://` 再交给 WebView（不补的话 WebView 读不到应用私有缓存里的文件）
- 系统分享接收（v0.11 起）：别的 App 分享文本/链接/图片/视频/PDF/文档进来，壳里弹「存进收藏夹」那一层，
  图片压 JPEG，其余原样抄字节进缓存再传收藏夹。入口在 `AndroidManifest.xml` 的 SEND / SEND_MULTIPLE，
  MIME 必须是 `*/*`——只写 `text/plain` + `image/*` 时系统分享 PDF 根本不会把「小花手帐」列出来（v0.14.4 修）
- 桌面名与图标：`AndroidManifest.xml` 里 `application` 与 `activity` 两处 label 都是「小花手帐」（两处不一致时桌面读 activity 那个）；图标是奶白底 + 淡紫圆 + 奶白五瓣花，带 adaptive icon（`mipmap-anydpi-v26`），圆角和圆形裁切都测过
  图标由 `tools/make_icon.py` 画：`python3 tools/make_icon.py bloom`（当前这套）或 `book`（粉本子版），自动生成各密度 legacy PNG + adaptive 前景 + 背景色
- **PDF 自己看（v0.21.0）**：收藏夹里点开 `.pdf` 不再塞进 WebView（Android 的 WebView 根本不渲染 PDF，
  点开只有一片白），改走 `lib/pdf_page.dart`：先带进度条把文件拉下来，再用 `pdfx` 渲染。
  连续滚动 + 捏合缩放，顶栏右侧「3 / 12」点一下能输页码跳过去。用的 `pdfx` 在 Android 上是系统自带的
  PdfRenderer，不额外带 native 库，包体只大了不到 1MB（19.7 → 19.8 MB）。
- **office 交给别人开（v0.22.0）**：收藏夹里点 `.doc/.docx/.xls/.xlsx/.ppt/.pptx/.odt/.ods/.odp/.rtf`，
  先把文件下到应用 cache，再交给系统里能打开它的应用（WPS / Office）。壳里不渲染——Flutter 没有免费的
  office 渲染组件，自己解析排版全走样，商业 SDK 又要按年付费。手机没装这类应用时会明说
  「装个 WPS 就行」，不会假装成功（`noAppToOpen` 得单独处理）。
  **`AndroidManifest.xml` 的 `<queries>` 里必须有 `VIEW` + `*/*`**：Android 11 起不声明这个，
  OpenFilex 会返回成功但屏幕什么都不发生。
- 深浅色跟随系统，配色与网页那套纸米白/苔绿对齐
- 连不上服务时有单独的提示卡 + 重试，不会白屏
- 小助手有记忆了（v0.15.0）：聊到值得留的事（怕冷、过敏、猫叫什么、周末不写作业）会记进电脑上的
  `~/灯芯/日常/.chat/memory.jsonl`，下次换新对话也还在；发话前按这句话捞几条相关的垫进系统提示，
  页头书签图标能摊开看她记着的全部并当场删掉。历史超过 46 条会自动把早先的折成要点存进
  `state.metadata['digest']`，不会再撞服务端 80 条上限
- 记忆会「听懂意思」（v0.16.0）：召回是字面 + `BAAI/bge-m3` 向量两路一起算（换了说法的「香水味」也能捞到
  「在车里放香薰」）；每条记忆带版本链，改过、删过、放回来都留痕，「记着的事」里能看改动记录、能把删掉的恢复
- **一个页面两种模式（v0.18.0）**：顶部药丸选档位，档位决定这一页是什么。  - 「工作」这类 `tools:true` 的档 → 手机上跑真 agent 循环，能翻便笺/搜报告/记事情，工具步骤一步步显示；
  - 「GPT」「Claude」这类 `tools:false` 的档 → 纯聊天，整段对话交给服务端 `/api/chat`（那边管着 OpenAI /
    Anthropic / ChatGPT 网页登录三种上游），手机只负责拆 SSE；
  - 档位清单来自服务端 `.chat/config.json`，**加模型、换供应商都不用重打包**；只管本地「工作档用哪个模型」那 8 个。
  - 档位清单是网络请求，失败只回退成「只有工作档」，页面照开。
  - **Claude 档已接（服务端配置，不关 App）**：`.chat/config.json` 的 claude 档 = `anthropic` 协议 + 
    `https://api.lingsuan.si/v1` + `claude-sonnet-5-5`，key 就在那份配置里，`proxy` 留空（境内直连，
    走代理反而绕远）。同一把 key 在 cenai 上会 401，是 lingsuan 专用的。换 `claude-opus-5-5` 只需改 model。
- **多对话（v0.18.0）**：页头气泡图标开对话列表，新开/切换/长按删。一句对话一个文件，
  工作档是 `agent/<id>.json`（agent 自己的状态），纯聊天档是 `agent/plain/<id>.json`（`{me,text}` 列表）。
  **档位是对话的属性**：在一段已经有话的对话里换档，会另开一个对话并提示——两种模式的历史结构不一样，
  混进同一份文件会互相破坏。升级时老的 `handnote` 会话会自动认领进列表，不会丢。
- 纯聊天档发出去的那句话先落盘再请求，断了也留半截回复，回头不会只看见自己问了一句没人应
- **底栏只剩一个聊天入口（v0.18.1）**：中间那格「聊天」拿掉了，底栏回到六格（面板/便笺/项目/收藏/报告/设置），
  对话只从首页悬浮球进。网页版 `chat/` 本身还在，只是壳里不再链它；`kDockEntries` 与 `_tabs` 必须同步删，
  因为 `viewer_page` 的底栏是按下标回首页切页签的，一边删一边不删会错位。

## 还没做的（和 Java 壳的差距，逐条列清）

| Java 壳里有 | Flutter 版 |
|---|---|
| 悬浮球 `OverlayService`（491 行原生） | 没有 |
| 通知栏额度 `QuotaService`（392 行） | 没有 |
| 开机自启 `BootReceiver` | 没有 |
| 首页六页签 + 插画卡片墙 | 已有；便笺进底栏、体检上墙（插画 `assets/art/health.png`） |
| 网页内下拉刷新 | WebView 自己滚，没有壳级下拉 |
| JS 桥 `DeskPage` | `share(title,text,url)` 与 `save(url,title,html)` 已有；`copyText` / `openExternal` 没接 |
| 摄像头/麦克风权限协商 | 没接（`onPermissionRequest`） |

真要继续做，优先级建议：**摄像头权限 → copyText/openExternal → 悬浮球/通知栏（这两个建议留在原生）**。

## 踩过的坑

1. **`ClassNotFoundException: com.lightwick.handbook.MainActivity`**：改了 `namespace` 没改 Kotlin 文件所在的包目录。
   `MainActivity.kt` 必须放在 `android/app/src/main/kotlin/com/lightwick/handbook/` 下，且 `package` 一行要跟着改。
2. **`/api/reports` 的 mtime 是秒**，直接当毫秒用会显示成 1970 年。
3. **文件选择**：`webview_flutter_android` 会用 `Uri.parse(path)` 包你返回的字符串，裸路径读不到应用私有目录，
   所以要返回 `file:///data/user/0/.../cache/xxx.jpg`。插件本身不会帮你加 scheme。
4. SDK 不能放中文路径（Gradle `includeBuild` 处理不了非 ASCII），所以工具链在 `/home/yao/toolchains/`。
5. **包体积突然翻倍**：`flutter build apk --release` 不带 `--target-platform android-arm64` 时三 ABI 全打，18 MB → 51 MB。
6. **`file_picker` 在 Android 走 SAF**：`allowedExtensions` 要映射成 MIME，`.md`、`.epub` 这类冷门扩展名可能映射不到、文件列表里筛不出来。要支持就用 `FileType.any` 兜底再在网页侧过滤。
7. **`file_picker` 的 `PlatformFile.path` 可能为空**（云盘、某些 SAF provider），现在的代码用 `whereType<String>()` 静默丢掉，表现是「选了文件但没反应」——真机遇到这种要改成读字节流。
8. **改了 activity 的 label 桌面没变**：`application` 和 `activity` 都写了 label 时，启动器读的是 activity 那个（分享菜单同理）。两处要一起改。
9. **adaptive icon 的前景别缩太小**：前景画布是 108dp，可见安全区只有中心 66dp。把整个图形缩到 62% 再放进 108dp，看起来会比别人的图标小一圈；正确做法是图形主体直接按 66dp 画（本仓库 `make_icon.py` 用 `scale=1.0`）。
10. **档位的 `ready` 会滞后**：`/api/chat/profiles` 里 `gpt` 那档靠 `codex login status` 现查，结果在服务进程里缓存 15 秒；
    刚登录完看不到变化就等一下，还不行 `systemctl --user restart lightwick-web`。`claude` 档 key 与 model 都空时
    `ready:false`，App 里点它会提示「还没配好」而不是默默失败——要开那档先在 `.chat/config.json` 里填上。
11. **换档会开新对话**：这是故意的。工作档的历史是 agent 的 `AgentState`（带工具往返），纯聊天档是一张
    `{me,text}` 表，两者形状不同；塞进同一份文件会互相踩坏。所以别在代码里把它们当同一种数据互转。

## 和正式手帐的关系

现在这就是手机端主线（v0.13）：Flutter 壳 + 网页。
Java 那套（`com.lightwick.desk` 1.30）退成回退存档，日常不再发新包；装坏了、删掉了也还有它兜底。

## 构建时带上面板口令（重要）

服务器把 `/panel`、项目面板数据、`/api/engineer/*` 放在一道 Cookie 后面。WebView 壳里没人会去输口令，
所以构建时注入，`seedPanelCookie()` 启动就写进 Cookie：

```bash
tools/release_apk.sh
```

脚本做四件事：读 `~/灯芯/日常/.harness-token`、arm64 单 ABI 构建、注入 `--dart-define=PANEL_KEY`、
解包 `libapp.so` 确认口令真的编进去了，然后把包复制到 `~/灯芯/日常/web/downloads/` 并同步 `flutter.apk`。

**不要手敲 `flutter build apk`**：漏掉 define 也能装、也能开页面，但小助手发消息会 401「口令不对」
（v0.14.1 首包就这么发出去的），工程师面板/项目面板也会一直读不到。口令换了以后要重打一次包。

## 「点页面里的返回，结果手帐首页套在手帐里」

报告页（`_工作台.html`、`工程师汇报.html` 等）里那个返回箭头，非 iframe 环境下是
`location.assign('/')`——也就是打开手帐首页。装在 `npm` 壳的 WebView 里就会变成
「顶栏还写着工程师面板，内容却是手帐首页」，看着像串页。

`viewer_page.dart` 里的 `onNavigationRequest` 拦掉了目标是站点根（`/`、`/index.html`、
`/__app_ui_v1.html`）的导航，改成退回壳首页。**不要在回调里直接 `Navigator.pop()`**：
外层 `PopScope(canPop:false)` 会把它接走又走一遍 `_back()`，可能绕死。
现在的写法是先把 `_allowPop` 置真、下一帧再 pop。

## 模拟器上点不动 WebView（排查用）

`adb shell input tap` 送到 WebView 里会被 Chromium 丢掉（连页签都点不亮），
Flutter 自己的控件却正常。要驱动页面就用调试包的 WebView 远程调试：

```bash
adb install -r build/app/outputs/flutter-apk/app-debug.apk   # 调试包才开 setWebContentsDebuggingEnabled
adb shell "cat /proc/net/unix | grep devtools"               # 拿 webview_devtools_remote_<pid>
adb forward tcp:9222 localabstract:webview_devtools_remote_<pid>
# 然后 CDP：Runtime.evaluate 里 document.getElementById('back').click() 之类
```

## 网页里那套「壳模式」

`index.html?shell=1#projects` 这样打开，网页会给自己加一个 `in-shell` 类，
把底栏、页签、桌面窄栏全藏掉，只留内容（见 `index.html` 里 `html.in-shell ...` 那几条规则）。
壳的四个网页页签就是这么进去的——**同一个页面，一份代码，两种壳都能用**：

- 浏览器 / 正式 Java 壳：不带 `shell=1`，网页自己的 dock 和页签照旧
- Flutter 壳：带 `shell=1`，导航交给 Flutter 底栏

改网页样式时记得两边都看一眼，别把 `in-shell` 那几条规则里的选择器改坏了。

## debug 包单独的明文 HTTP

`android/app/src/debug/AndroidManifest.xml` 里给 debug 包开了 `usesCleartextTraffic`：
模拟器上要连 `10.0.2.2:8765` 这台本机服务，WebView 默认会以 `ERR_CLEARTEXT_NOT_PERMITTED` 拦掉
（Dart 那边的 http 不受影响，所以只在「网页打不开」时才暴露）。正式包仍然只走 https。

## 卡片插画怎么加

`assets/art/*.png` 是从 `~/灯芯/日常/web/art/` 拷来的（网页版首页用同一批）。
新画一张的流程：画一只同款小狗（实心黑短袖、白身黑轮廓、垂耳点眼），
`python3 ~/灯芯/日常/web/art/art_make.py 原图 health` → 生成透明线条 PNG（宽 660、墨占比 13–55%），
再拷进 `assets/art/`，在 `lib/panels.dart` 的 `_art` / `_desc` 里加一行。

10. **分享菜单里看不到「小花手帐」≠ 接收代码坏了**：v0.11 只放开了 `MainActivity.prepareFiles`，manifest 的 SEND / SEND_MULTIPLE 还写着 `text/plain` + `image/*`，
    系统分享 PDF（`application/pdf`）时按 MIME 匹配不上，App 压根不会被拉起。要接所有类型就写 `*/*`。
    当时模拟器测试用 app 缓存里的 `file://` 显式启动，绕过了 intent 过滤，所以没测出这个入口问题。

11. **流式上传后别再 `http.Response(text, code)`**：这个构造函数按 charset 重编码字符串，没 charset 时是 latin1，
    中文路径（`/home/yao/灯芯/日常/收藏夹/…`）编不了，会抛 `Invalid argument (string): Contains invalid characters`，
    而且是在判断 `ok` 之前——文件其实已经上传成功，界面却报错（v0.14.4 的视频/PDF 分享就是这样）。
    直接把响应文本 `jsonDecode`，见 `ShareSaver.decodeJsonText`。
