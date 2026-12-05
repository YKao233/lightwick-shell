import 'package:flutter_test/flutter_test.dart';
import 'package:lightwick_shell/agent/agent_page.dart';

void main() {
  test('结尾重复的整段只留一份', () {
    const text = '改了探路者 11,100 股。\n\n11,100 股、鼎龙股份 100 股。\n\n11,100 股、鼎龙股份 100 股。';
    expect(dedupeTail(text).split('11,100 股、鼎龙股份 100 股。').length - 1, 1);
  });

  test('相邻两行重复也只留一份', () {
    expect(dedupeTail('台账改成 11,100 了。\n台账改成 11,100 了。'), '台账改成 11,100 了。');
  });

  test('正常结尾不动它', () {
    const text = '改了探路者。\n\n要不要顺手把鼎龙也改成 100 股？';
    expect(dedupeTail(text), text);
  });
}
