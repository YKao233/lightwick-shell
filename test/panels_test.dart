import 'package:flutter_test/flutter_test.dart';
import 'package:lightwick_shell/api.dart';
import 'package:lightwick_shell/panels.dart';

void main() {
  HandItem item(String group) =>
      HandItem(title: group, path: 'reports/$group/x.html', mtime: 0, size: 0);

  test('项目面板打头，股票/工程师的顺序不变', () {
    final data = HandData(
      groups: [
        HandGroup(name: '工程师面板', items: [item('工程师面板')]),
        HandGroup(name: '股票面板', items: [item('股票面板')]),
        HandGroup(name: '照片墙', items: [item('照片墙')]),
        HandGroup(name: 'Token面板', items: [item('Token面板')]),
        HandGroup(name: '收藏夹', items: [item('收藏夹')]),
        HandGroup(name: '小说', items: [item('小说下载')]),
        HandGroup(name: '摄影笔记', items: [item('摄影笔记')]),
      ],
      hiddenCount: 0,
    );

    final cards = buildPanelCards(data);
    expect(cards.take(4).map((c) => c.name).toList(), [
      '项目面板',
      '股票面板',
      '工程师面板',
      '照片墙',
    ]);
    expect(cards.first.view, 'projects');
    // 已经收进工具页或撤掉的面板，不能再出现在墙上
    expect(cards.map((c) => c.name), isNot(contains('Token面板')));
    expect(cards.map((c) => c.name), isNot(contains('收藏夹')));
    expect(cards.map((c) => c.name), isNot(contains('体检')));
    expect(cards.map((c) => c.name), isNot(contains('小说下载')));
    // 编号跟着走，不会跳号
    expect(cards.take(2).map((c) => c.no).toList(), ['01', '02']);
  });
}
