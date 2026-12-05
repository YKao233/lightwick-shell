import 'package:flutter_test/flutter_test.dart';
import 'package:lightwick_shell/agent/cards_view.dart';

void main() {
  test('卡片高度：短卡照实、长卡收着、展开后放开', () {
    expect(cardShownHeight(0, false), 220);
    expect(cardShownHeight(260, false), 260);
    expect(cardShownHeight(1200, false), collapsedCardHeight);
    expect(cardShownHeight(1200, true), 1200);
    expect(cardShownHeight(9000, true), maxCardHeight);
    expect(cardShownHeight(120, true), 220);
  });
}
