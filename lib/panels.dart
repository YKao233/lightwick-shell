import 'api.dart';

/// 首页那张「插画卡片墙」的一张卡。
///
/// 2026-11-28 的格局：项目面板永远是第一张，点开是项目视图；其余固定面板跟上，
/// 中间补一张摄影笔记，最后是服务端给的其他面板。
///
/// 不在墙上的：便笺（底栏常驻）、Token 面板（收进工具页）、收藏夹（和底栏「收藏」
/// 重复，用户要求撤掉）；小说下载和体检也收进了工具页。
class PanelCard {
  /// 卡片角上的序号：01、02……
  final String no;

  /// 卡顶那行小字：面板 / 工具。
  final String kicker;

  /// 名字，同时也是分组名。
  final String name;

  /// 一句话说明。
  final String desc;

  /// 插画资源路径。
  final String art;

  /// 点开去哪：一份报告（item），或者手帐首页里的某个视图（view）。
  /// 两者只会有一个非空。
  final HandItem? item;
  final String? view;

  const PanelCard({
    required this.no,
    required this.kicker,
    required this.name,
    required this.desc,
    required this.art,
    this.item,
    this.view,
  });
}

/// 分组 → 插画（web/art 下同名 png，构建时拷进 assets）。
const _art = <String, String>{
  '项目面板': 'assets/art/board.png',
  '股票面板': 'assets/art/chart.png',
  'Token面板': 'assets/art/token.png',
  '照片墙': 'assets/art/photo.png',
  '小说下载': 'assets/art/book.png',
  '摄影笔记': 'assets/art/camera.png',
  '收藏夹': 'assets/art/photo.png',
  '便笺面板': 'assets/art/note.png',
  '工程师面板': 'assets/art/engineer-report.png',
  '体检': 'assets/art/health.png',
};

/// 说明文案，和网页版 ENTRY_DESC 一字不差。
const _desc = <String, String>{
  '项目面板': '把做过的事，一件件摆好。',
  '股票面板': '每天的一点点起伏。',
  'Token面板': '今天写了多少字。',
  '照片墙': '那些被光留下的日子。',
  '小说下载': '想读的故事，慢慢存起来。',
  '摄影笔记': '先把喜欢的光记下来。',
  '便笺面板': '想到什么，先记下来。',
  '工程师面板': '把事实、判断和下一步说清楚。',
  '体检': '该紧的地方，它自己会说。',
};

/// 项目之后的固定卡，顺序固定（工程师面板排股票面板后面，2026-11-27 调）。
///
/// 不在墙上出现的面板：便笺（底栏常驻）、项目（第一张单独画）、Token（工具页）。
const _offWall = {'便笺面板', '项目面板', 'Token面板'};
const _fixed = ['股票面板', '工程师面板', '照片墙'];

bool _isCheckup(String s) => s.contains('体检');
bool _isPanel(String s) => s.contains('面板') || s.contains('照片墙');

bool _isPanelGroup(String group) => !_isCheckup(group) && _isPanel(group);

/// 从服务端那份列表拼出卡片墙。
///
/// [photoDesc] 允许传实时摘要（照片数），没传就用静态文案——
/// 和网页版先渲染静态、拿到数据再替换是同一个做法。
List<PanelCard> buildPanelCards(HandData data, {String? photoDesc}) {
  HandItem? firstOf(String group) {
    for (final g in data.groups) {
      if (g.name == group && g.items.isNotEmpty) return g.items.first;
    }
    return null;
  }

  /// 同组里文件名以某个名字结尾的那一份。
  HandItem? itemByFile(String group, String fileName) {
    for (final g in data.groups) {
      if (g.name != group) continue;
      for (final it in g.items) {
        if (it.path.endsWith(fileName)) return it;
      }
    }
    return null;
  }

  HandItem? itemTitled(String group, String keyword) {
    for (final g in data.groups) {
      if (g.name != group) continue;
      for (final it in g.items) {
        if (it.title.contains(keyword) || it.title == group) return it;
      }
      if (g.items.isNotEmpty) return g.items.first;
    }
    return null;
  }

  final cards = <PanelCard>[];
  var n = 0;
  void push(String group, HandItem item, {String? kicker, String? desc}) {
    final art = _art[group] ?? 'assets/art/board.png';
    n++;
    cards.add(
      PanelCard(
        no: n.toString().padLeft(2, '0'),
        kicker: kicker ?? '面板',
        name: group,
        desc: desc ?? _desc[group] ?? '轻轻点开，看看里面。',
        art: art,
        item: item,
      ),
    );
  }

  // 项目面板永远是第一张：点开是项目视图，不是某一份报告。
  n++;
  cards.add(
    PanelCard(
      no: n.toString().padLeft(2, '0'),
      kicker: '项目',
      name: '项目面板',
      desc: _desc['项目面板']!,
      art: _art['项目面板']!,
      view: 'projects',
    ),
  );

  // 固定的几张，按 _fixed 的顺序
  for (final name in _fixed) {
    // 股票面板点开要进「股票面板.html」这份主面板（持仓/关注那页），
    // 不是组里那份复盘。按文件名认，不跟服务端顺序走。
    final it = name == '股票面板'
        ? (itemByFile(name, '股票面板.html') ?? firstOf(name))
        : firstOf(name);
    if (it != null) push(name, it);
  }

  // 其余面板（不分顺序，服务端给什么就什么），项目面板不上墙
  final fresh = [
    for (final g in data.groups)
      if (!_offWall.contains(g.name) &&
          !_fixed.contains(g.name) &&
          _isPanelGroup(g.name) &&
          g.items.isNotEmpty)
        g,
  ];

  // 摄影笔记不是面板，但一直摆在这里；小说下载和体检已经收进工具页了。
  final photo = itemTitled('摄影笔记', '摄影笔记');
  if (photo != null) {
    push('摄影笔记', photo, kicker: '影像', desc: photoDesc ?? _desc['摄影笔记']);
  }

  for (final g in fresh) {
    push(g.name, g.items.first);
  }

  return cards;
}
