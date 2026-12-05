part of 'agent_page.dart';

extension _SottoView on _AgentPageState {
  Widget _buildSotto(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final s = SottoSkin.of(context);
    final t = Tokens.of(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: (isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
          .copyWith(
            statusBarColor: Colors.transparent,
            systemNavigationBarColor: Colors.transparent,
            systemNavigationBarIconBrightness: isDark
                ? Brightness.light
                : Brightness.dark,
          ),
      child: Scaffold(
        key: _scaffoldKey,
        backgroundColor: s.canvas,
        // 左缘往右一带就拉出对话列表，左滑或点右边空白收回。
        drawer: _sessionDrawer(s),
        // 整屏宽：从任意位置往右划都能拉出抽屉，不必去够左边那一条。
        drawerEdgeDragWidth: MediaQuery.sizeOf(context).width,
        drawerScrimColor: Colors.black.withValues(alpha: .38),
        body: Stack(
          fit: StackFit.expand,
          children: [
            ExcludeSemantics(
              child: ClipRect(
                child: OverflowBox(
                  alignment: Alignment.topCenter,
                  minHeight: MediaQuery.sizeOf(context).height,
                  maxHeight: MediaQuery.sizeOf(context).height,
                  child: Image.asset(
                    s.wallpaper,
                    fit: BoxFit.cover,
                    filterQuality: FilterQuality.medium,
                  ),
                ),
              ),
            ),
            SafeArea(
              child: Column(
                children: [
                  _sottoHead(s, t),
                  if (_nudge != null) _nudgeBanner(s, t),
                  Expanded(child: _sottoBody(s, t)),
                  _sottoComposer(s, t),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 小圆头像：hanako 那种「头像 + 署名」的起点，尺寸压到 26。
  Widget _avatar({required bool mine, double size = 36}) {
    final s = SottoSkin.of(context);
    return ClipOval(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: s.quote, shape: BoxShape.circle),
        child: Image.asset(
          mine ? SottoSkin.user : SottoSkin.avatar,
          fit: BoxFit.cover,
          excludeFromSemantics: true,
        ),
      ),
    );
  }

  Widget _sottoButton({
    required String label,
    required IconData icon,
    required Color tint,
    required VoidCallback? onPressed,
    double size = 19,
  }) => IconButton(
    tooltip: label,
    onPressed: onPressed,
    icon: Icon(icon, size: size),
    style: IconButton.styleFrom(
      foregroundColor: tint,
      disabledForegroundColor: tint.withValues(alpha: .45),
      padding: EdgeInsets.zero,
      visualDensity: VisualDensity.standard,
      minimumSize: const Size.square(SottoSkin.target),
      fixedSize: const Size.square(SottoSkin.target),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    ),
  );

  Widget _sottoHead(SottoSkin s, Tokens t) {
    final named = (_session?.title ?? '').trim();
    final title = named.isEmpty || named == '新对话' ? '小助手' : named;
    final canPick = !_busy && !_booting && _bootError == null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 14),
      child: Row(
        children: [
          Expanded(
            child: SottoGlass(
              radius: SottoSkin.pill,
              child: Semantics(
                button: true,
                child: InkWell(
                  onTap: canPick ? _pickModel : null,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(4, 4, 9, 4),
                      child: Row(
                        children: [
                          _avatar(mine: false, size: 38),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: serifStyle(
                                          t,
                                          size: SottoSkin.titleSize,
                                          color: s.ink,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 5),
                                    ExcludeSemantics(
                                      child: Icon(
                                        Icons.favorite_border_rounded,
                                        size: 14,
                                        color: s.heart,
                                      ),
                                    ),
                                  ],
                                ),
                                Text(
                                  _booting ? '正在开机…' : '会翻手帐',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: sansStyle(
                                    t,
                                    size: SottoSkin.smallSize,
                                    color: s.muted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Icon(
                            Icons.keyboard_arrow_down_rounded,
                            size: 17,
                            color: s.muted,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          SottoGlass(
            radius: SottoSkin.pill,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 2),
              child: Row(
                children: [
                  _sottoButton(
                    label: '对话列表',
                    icon: Icons.menu_rounded,
                    tint: s.muted,
                    onPressed: _openSessions,
                  ),
                  if (_profile.runsOnDevice)
                    _sottoButton(
                      label: '记着的事',
                      icon: Icons.bookmark_border_rounded,
                      tint: s.muted,
                      onPressed: _memory == null
                          ? null
                          : () => showMemorySheet(context, client: _memory!),
                    ),
                  _sottoButton(
                    label: '回去',
                    icon: Icons.chevron_left_rounded,
                    tint: s.muted,
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 顶部那条「小花想跟你说一句」。点整条落进对话；右边小叉本次不再弹。
  Widget _nudgeBanner(SottoSkin s, Tokens t) {
    final nudge = _nudge;
    if (nudge == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
      child: SottoGlass(
        radius: 18,
        child: InkWell(
          onTap: _openNudge,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 9, 6, 9),
            child: Row(
              children: [
                Icon(Icons.auto_awesome_rounded, size: 18, color: s.pink),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '小花想跟你说一句',
                        style: sansStyle(
                          t,
                          size: SottoSkin.smallSize,
                          color: s.muted,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        nudge.text,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: sansStyle(
                          t,
                          size: SottoSkin.bodySize,
                          color: s.ink,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
                _sottoButton(
                  label: '先不看',
                  icon: Icons.close_rounded,
                  tint: s.muted,
                  onPressed: _dismissNudge,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _prologue(SottoSkin s, Tokens t) => Container(
    margin: const EdgeInsets.fromLTRB(14, 0, 14, 12),
    padding: const EdgeInsets.fromLTRB(14, 9, 14, 12),
    decoration: s.surface(s.quote, SottoSkin.panel, blur: 18),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 7,
          children: [
            Text(
              'sotto voce',
              style: TextStyle(
                fontFamily: 'serif',
                fontStyle: FontStyle.italic,
                fontSize: SottoSkin.titleSize,
                color: s.pink,
                height: 1.2,
              ),
            ),
            DecoratedBox(
              decoration: BoxDecoration(color: s.heart, shape: BoxShape.circle),
              child: const SizedBox.square(dimension: 5),
            ),
          ],
        ),
        const SizedBox(height: 3),
        Text(
          '今天想一起翻哪一页？',
          style: sansStyle(
            t,
            size: SottoSkin.bodySize,
            color: s.ink,
            height: 1.6,
          ),
        ),
      ],
    ),
  );

  Widget _sottoBody(SottoSkin s, Tokens t) {
    if (_booting) return Center(child: _progress(s.heart, 20));
    if (_bootError != null) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: s.surface(s.quote, SottoSkin.panel),
            child: Text(
              '没起来：$_bootError',
              style: sansStyle(
                t,
                size: SottoSkin.bodySize,
                color: s.ink,
                height: 1.6,
              ),
            ),
          ),
        ),
      );
    }
    if (_bubbles.isEmpty) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(10, 12, 10, 12),
        children: [
          _prologue(s, t),
          Align(
            alignment: Alignment.centerLeft,
            child: Container(
              margin: const EdgeInsets.only(left: 43, right: 14),
              padding: const EdgeInsets.fromLTRB(13, 8, 13, 10),
              decoration: s.surface(s.incoming, SottoSkin.bubble),
              child: Text(
                '「我这周都记了什么」\n「哪次提过照片排版」\n「我手帐里有哪些报告」',
                style: sansStyle(
                  t,
                  size: SottoSkin.bodySize,
                  color: s.ink,
                  height: 1.7,
                ),
              ),
            ),
          ),
        ],
      );
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        NotificationListener<ScrollMetricsNotification>(
          onNotification: (notification) {
            if (notification.depth == 0) _toBottom();
            return false;
          },
          child: NotificationListener<ScrollNotification>(
            onNotification: _trackReading,
            child: ListView.builder(
              key: ValueKey(_sessionId),
              controller: _scroll,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.manual,
              padding: const EdgeInsets.fromLTRB(
                10,
                0,
                10,
                SottoSkin.pageGutter,
              ),
              itemCount: _bubbles.length,
              itemBuilder: (_, i) =>
                  _sottoBubble(s, t, _bubbles[i], i == _bubbles.length - 1),
            ),
          ),
        ),
        PositionedDirectional(
          end: SottoSkin.pageGutter,
          bottom: SottoSkin.pageGutter,
          child: ListenableBuilder(
            listenable: _scroll,
            builder: (_, _) {
              if (!_scroll.hasClients ||
                  !_scroll.position.hasContentDimensions ||
                  _scroll.position.extentAfter <= SottoSkin.target) {
                return const SizedBox.shrink();
              }
              return SottoGlass(
                radius: SottoSkin.pill,
                child: _sottoButton(
                  label: '回到最新消息',
                  icon: Icons.arrow_downward_rounded,
                  tint: s.ink,
                  onPressed: () => _toBottom(force: true),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _progress(Color color, double size) => SizedBox.square(
    dimension: size,
    child: CircularProgressIndicator(strokeWidth: 1.5, color: color),
  );

  String _stamp(_Bubble b) {
    final at = b.at;
    if (at == null) return '';
    final hh = at.hour.toString().padLeft(2, '0');
    final mm = at.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  Widget _signature(SottoSkin s, Tokens t, _Bubble b) {
    // 时间放到消息底下那行脚注里，署名只剩名字，读起来更安静。
    return Text('小花', style: serifStyle(t, size: 13.5, color: s.ink));
  }

  /// 正文里连着的空行并成一行：气泡行高本来就开，再空一行整段就散了。
  static String _tight(String text) => text
      .replaceAll(RegExp(r'[ \t]+'), ' ')
      .replaceAll(RegExp(r'\n\s*\n+'), '\n');

  Widget _sottoBubble(SottoSkin s, Tokens t, _Bubble b, bool last) {
    final bodyText = b.me ? _tight(b.text) : b.text.trim();
    final hasText = bodyText.trim().isNotEmpty;
    final showCaret = !b.me && _busy && last && !hasText && b.steps.isEmpty;

    // 助手在纸面上直接读，不套气泡；用户那句还是浅气泡，右下角收一点。
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (b.steps.isNotEmpty)
          Padding(
            padding: EdgeInsets.only(bottom: b.me ? 4 : 6),
            child: HandProcessFold(
              steps: b.steps,
              busy: !b.me && _busy && last,
              skin: s,
              tokens: t,
            ),
          ),
        if (b.image != null)
          Padding(
            padding: const EdgeInsets.only(top: 2, bottom: 8),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.memory(
                b.image!,
                width: 196,
                fit: BoxFit.cover,
                // 她说的话在图下面，别让图自己撑出奇怪的长宽比。
                errorBuilder: (_, _, _) => Container(
                  width: 196,
                  height: 120,
                  alignment: Alignment.center,
                  color: s.quote,
                  child: Text(
                    '这张图打不开了',
                    style: sansStyle(t, size: 12, color: s.muted),
                  ),
                ),
              ),
            ),
          ),
        if (hasText)
          if (b.me)
            SelectableText(
              bodyText,
              contextMenuBuilder: (context, editable) =>
                  _bubbleMenu(editable, b.text),
              style: sansStyle(
                t,
                size: SottoSkin.bodySize,
                color: s.ink,
                height: 1.55,
              ),
            )
          else
            // 小花写回来的是 markdown：标题衬线、列表带缩进、代码块垫底。
            HandMarkdown(
              text: b.text.trim(),
              base: serifStyle(
                t,
                size: 15,
                color: s.ink,
                height: 1.78,
                weight: FontWeight.w400,
              ),
              serif: serifStyle(t, size: 15, color: s.ink, height: 1.35),
              accent: s.pink,
              muted: s.muted,
              codeBg: s.quote,
              rule: s.line,
              menuBuilder: (context, editable) => _bubbleMenu(editable, b.text),
            )
        else if (showCaret)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: _progress(s.heart, 14),
          ),
        // 已经在出字了，句末还跟一行点：一眼能看出这句没说完。
        if (_busy && last && hasText)
          Padding(
            padding: const EdgeInsets.only(top: 6, left: 1),
            child: _TypingDots(color: s.pink),
          ),
        for (final card in b.cards)
          HandCardView(
            card: card,
            baseUrl: kBaseUrl,
            token: kPanelKey,
            answered: !identical(b, _live),
            onPick: _pickCard,
            onMessage: _sendText,
          ),
        if (!b.me && b.at != null && !identical(b, _live))
          Padding(
            padding: const EdgeInsets.only(top: 7),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(_stamp(b), style: sansStyle(t, size: 11, color: s.muted)),
                const SizedBox(width: 2),
                _footAction(
                  t: t,
                  s: s,
                  icon: Icons.content_copy_rounded,
                  label: '复制',
                  message: '复制这条',
                  onTap: () => _copyBubble(b.text),
                ),
                _footAction(
                  t: t,
                  s: s,
                  icon: Icons.refresh_rounded,
                  label: '重答',
                  message: '重新答一次',
                  onTap: _busy ? null : () => _retryBubble(b),
                ),
              ],
            ),
          ),
      ],
    );

    if (b.me) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Semantics(
          label: '我',
          container: true,
          child: Row(
            textDirection: TextDirection.rtl,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              _avatar(mine: true, size: 26),
              const SizedBox(width: 7),
              Flexible(
                child: Container(
                  padding: const EdgeInsets.fromLTRB(13, 8, 13, 9),
                  decoration: BoxDecoration(
                    color: s.outgoing,
                    border: Border.all(color: s.line),
                    borderRadius: const BorderRadius.only(
                      topLeft: Radius.circular(14),
                      topRight: Radius.circular(14),
                      bottomLeft: Radius.circular(14),
                      bottomRight: Radius.circular(4),
                    ),
                  ),
                  child: body,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Semantics(
        label: '小助手',
        container: true,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: _avatar(mine: false, size: 26),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  _signature(s, t, b),
                  const SizedBox(height: 5),
                  body,
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 输入坞里 30 高的方按钮，外面留 44 的触区。
  Widget _dockButton({
    required SottoSkin s,
    required IconData icon,
    required Color tint,
    required VoidCallback? onPressed,
    String message = '',
  }) => Tooltip(
    message: message,
    child: SizedBox.square(
      dimension: SottoSkin.target,
      child: Center(
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(R.sm),
            onTap: onPressed,
            child: Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(R.sm),
                border: Border.all(color: s.line),
              ),
              child: Icon(
                icon,
                size: 17,
                color: onPressed == null
                    ? s.muted.withValues(alpha: .45)
                    : tint,
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _dockModel(SottoSkin s, Tokens t, {required bool canPick}) => SizedBox(
    height: SottoSkin.target,
    child: Center(
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(R.sm),
          onTap: canPick ? _pickModel : null,
          child: Container(
            height: 30,
            constraints: const BoxConstraints(maxWidth: 168),
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(R.sm),
              border: Border.all(color: s.line),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    shortModelName(_model),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: sansStyle(t, size: 11.5, color: s.muted),
                  ),
                ),
                const SizedBox(width: 2),
                Icon(Icons.expand_more_rounded, size: 14, color: s.muted),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget _dockSend(
    SottoSkin s, {
    required bool canSend,
    bool queued = false,
    VoidCallback? onTap,
  }) => Tooltip(
    message: queued ? '插一句' : '发送',
    child: SizedBox.square(
      dimension: SottoSkin.target,
      child: Center(
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(R.sm),
            onTap: canSend ? (onTap ?? _send) : null,
            child: Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                color: canSend ? s.pink : Colors.transparent,
                borderRadius: BorderRadius.circular(R.sm),
                border: Border.all(color: canSend ? s.pink : s.line),
              ),
              child: Icon(
                queued ? Icons.arrow_upward_rounded : Icons.favorite_rounded,
                size: 16,
                color: canSend ? Colors.white : s.muted.withValues(alpha: .45),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  /// 跑着的时候右下角那颗：按下去收住，半截话留着。
  Widget _dockStop(SottoSkin s) => Tooltip(
    message: '停下',
    child: SizedBox.square(
      dimension: SottoSkin.target,
      child: Center(
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(R.sm),
            onTap: _stopRun,
            child: Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(R.sm),
                border: Border.all(color: s.pink.withValues(alpha: .55)),
              ),
              child: Icon(Icons.stop_rounded, size: 16, color: s.pink),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _sottoComposer(SottoSkin s, Tokens t) {
    final canPick = !_busy && !_booting && _bootError == null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        SottoSkin.pageGutter,
        0,
        SottoSkin.pageGutter,
        SottoSkin.followSlop,
      ),
      child: Container(
        decoration: s.surface(s.quote, R.xl, blur: 12),
        padding: const EdgeInsets.fromLTRB(12, 4, 6, 2),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_fileBytes != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(2, 8, 2, 2),
                child: Row(
                  children: [
                    Container(
                      width: 52,
                      height: 52,
                      decoration: BoxDecoration(
                        color: s.pink.withValues(alpha: .10),
                        borderRadius: BorderRadius.circular(R.sm),
                      ),
                      child: Icon(
                        Icons.description_outlined,
                        size: 24,
                        color: s.pink,
                      ),
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            _fileName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: sansStyle(t, size: 13, color: s.ink),
                          ),
                          Text(
                            '会跟她这句话一起发过去，她读得懂正文',
                            style: sansStyle(t, size: 11.5, color: s.muted),
                          ),
                        ],
                      ),
                    ),
                    InkResponse(
                      onTap: _clearShot,
                      radius: 20,
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Icon(
                          Icons.close_rounded,
                          size: 16,
                          color: s.muted,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            if (_shot != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(2, 8, 2, 2),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(R.sm),
                      child: Image.memory(
                        _shot!,
                        width: 52,
                        height: 52,
                        fit: BoxFit.cover,
                      ),
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        '这张会跟她这句话一起发过去',
                        style: sansStyle(t, size: 11.5, color: s.muted),
                      ),
                    ),
                    InkResponse(
                      onTap: _clearShot,
                      radius: 20,
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Icon(
                          Icons.close_rounded,
                          size: 16,
                          color: s.muted,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            TextField(
              controller: _input,
              enabled: _bootError == null,
              minLines: 1,
              maxLines: 4,
              textInputAction: TextInputAction.newline,
              contextMenuBuilder: (context, editable) => sottoTextToolbar(
                context,
                anchors: editable.contextMenuAnchors,
                buttonItems: editable.contextMenuButtonItems,
              ),
              cursorColor: s.pink,
              style: sansStyle(t, size: 15, color: s.ink, height: 1.5),
              decoration: InputDecoration(
                hintText: '说点什么…',
                hintStyle: sansStyle(
                  t,
                  size: 15,
                  color: s.muted,
                  height: 1.5,
                ).copyWith(fontStyle: FontStyle.italic),
                isDense: true,
                filled: false,
                constraints: const BoxConstraints(minHeight: 40),
                contentPadding: const EdgeInsets.fromLTRB(2, 8, 6, 6),
                border: InputBorder.none,
              ),
            ),
            Row(
              children: [
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _input,
                  builder: (_, draft, _) => _dockButton(
                    message: '图片或文件',
                    s: s,
                    icon: Icons.add_rounded,
                    tint: s.muted,
                    onPressed: _busy || _booting || _store == null
                        ? null
                        : _attach,
                  ),
                ),
                const Spacer(),
                _dockModel(s, t, canPick: canPick),
                const SizedBox(width: 2),
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _input,
                  builder: (_, draft, _) {
                    final has = draft.text.trim().isNotEmpty;
                    // 跑着的时候：空着就是「停止」，有字就是「插一句」。
                    if (_busy && !has) {
                      return _dockStop(s);
                    }
                    return _dockSend(
                      s,
                      queued: _busy,
                      canSend:
                          !_booting &&
                          _bootError == null &&
                          has &&
                          (!_busy || !_stop.stopped),
                      onTap: _busy ? _steerOrStop : null,
                    );
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// 长按选词时那条工具条，正文各块共用一份。
  Widget _bubbleMenu(EditableTextState editable, String full) =>
      sottoTextToolbar(
        context,
        anchors: editable.contextMenuAnchors,
        buttonItems: [
          ...editable.contextMenuButtonItems,
          ContextMenuButtonItem(
            label: '复制整条',
            onPressed: () {
              editable.hideToolbar();
              _copyBubble(full);
            },
          ),
        ],
      );

  Future<void> _copyBubble(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) _toast('已复制');
  }

  /// 重答：把这一问一答从内核历史里也摘掉，不然下一句会变成「接着说」。
  Future<void> _retryBubble(_Bubble b) async {
    if (_busy || !mounted) return;
    final index = _bubbles.indexOf(b);
    if (index <= 0) return;
    String? asked;
    for (var j = index - 1; j >= 0; j--) {
      if (_bubbles[j].me) {
        asked = _bubbles[j].text;
        break;
      }
    }
    if (asked == null || asked.trim().isEmpty) return;
    final agent = _agent;
    if (agent != null) {
      final msgs = agent.state.history.messages;
      while (msgs.isNotEmpty && msgs.last is! UserMessage) {
        msgs.removeLast();
      }
      if (msgs.isNotEmpty) msgs.removeLast();
      agent.state.isRunning = false;
    }
    _bubbles.removeAt(index);
    _live = null;
    repaint();
    _sendText(asked);
  }

  Widget _footAction({
    required Tokens t,
    required SottoSkin s,
    required IconData icon,
    required String label,
    required String message,
    required Future<void> Function()? onTap,
  }) {
    final on = onTap != null;
    return Tooltip(
      message: message,
      child: InkResponse(
        onTap: onTap,
        radius: 18,
        child: SizedBox.square(
          dimension: 32,
          child: Center(
            child: Icon(
              icon,
              size: 14.5,
              color: on ? s.muted : s.muted.withValues(alpha: 0.35),
              semanticLabel: label,
            ),
          ),
        ),
      ),
    );
  }

  /// 对话列表：从左边滑出来的一列，搜索、按天分组、长按删。
  Widget _sessionDrawer(SottoSkin s) {
    final w = MediaQuery.sizeOf(context).width;
    final width = w > 400 ? 340.0 : w * .86;
    const edge = BorderRadius.horizontal(right: Radius.circular(26));
    return Drawer(
      width: width,
      backgroundColor: s.chrome,
      elevation: 0,
      shape: const RoundedRectangleBorder(borderRadius: edge),
      child: ClipRRect(
        borderRadius: edge,
        // 底下那层对话先糊掉再上色，不然 9% 的透光会把正文叠在列表上。
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
          child: StatefulBuilder(
            builder: (ctx, setSheet) {
              final t = Tokens.of(ctx);
              final q = _sessionQuery;
              final rows = q.trim().isEmpty
                  ? _sessions
                  : (_store?.search(_sessions, q) ?? _sessions);
              final groups = <String, List<ChatSession>>{};
              final now = DateTime.now();
              final today = DateTime(now.year, now.month, now.day);
              for (final session in rows) {
                final when = DateTime.fromMillisecondsSinceEpoch(
                  session.updated,
                );
                final days = today
                    .difference(DateTime(when.year, when.month, when.day))
                    .inDays;
                final label = days <= 0 ? '今天' : (days == 1 ? '昨天' : '更早');
                (groups[label] ??= <ChatSession>[]).add(session);
              }
              return SafeArea(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 6, 6, 0),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              '对话',
                              style: s.heading(ctx),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          TextButton.icon(
                            style: TextButton.styleFrom(
                              foregroundColor: s.pink,
                            ),
                            onPressed: () async {
                              Navigator.of(ctx).pop();
                              await _newSession();
                            },
                            icon: const Icon(Icons.add, size: 17),
                            label: const Text('新对话'),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 2, 18, 8),
                      child: TextField(
                        controller: _sessionSearch,
                        style: sansStyle(t, size: 14),
                        decoration: InputDecoration(
                          isDense: true,
                          hintText: '找一句说过的话…',
                          filled: true,
                          fillColor: s.quote,
                          prefixIcon: Icon(
                            Icons.search,
                            size: 18,
                            color: s.muted,
                          ),
                          suffixIcon: q.isEmpty
                              ? null
                              : IconButton(
                                  icon: const Icon(Icons.close, size: 16),
                                  onPressed: () {
                                    _sessionSearch.clear();
                                    setSheet(() => _sessionQuery = '');
                                  },
                                ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide.none,
                          ),
                          contentPadding: const EdgeInsets.symmetric(
                            vertical: 10,
                          ),
                        ),
                        onChanged: (v) => setSheet(() => _sessionQuery = v),
                      ),
                    ),
                    Expanded(
                      child: ListView(
                        primary: false,
                        padding: const EdgeInsets.only(bottom: 8),
                        children: [
                          if (_sessions.isEmpty)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(18, 8, 18, 16),
                              child: Text('还没有别的对话。', style: s.detail(ctx)),
                            )
                          else if (rows.isEmpty)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(18, 8, 18, 16),
                              child: Text(
                                '没有哪条对话提过「$q」。',
                                style: s.detail(ctx),
                              ),
                            ),
                          for (final group in groups.entries) ...[
                            Padding(
                              padding: const EdgeInsets.fromLTRB(20, 10, 18, 4),
                              child: Text(group.key, style: s.detail(ctx)),
                            ),
                            for (final session in group.value)
                              SottoOption(
                                label: session.title.isEmpty
                                    ? '新对话'
                                    : session.title,
                                detail: _sessionMeta(session),
                                selected: session.id == _sessionId,
                                onTap: () async {
                                  Navigator.of(ctx).pop();
                                  await _openSession(session.id);
                                },
                                onLongPress: () async {
                                  Navigator.of(ctx).pop();
                                  await _deleteSession(session.id);
                                },
                              ),
                          ],
                          if (_sessions.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(18, 10, 18, 4),
                              child: Text('长按一条可以删掉它', style: s.detail(ctx)),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// 流式输出时句末的三个点，和 hanako 的 typingIndicator 一个意思：
/// 衬线、强调色、按 1.4 秒一步地轮着亮。
class _TypingDots extends StatefulWidget {
  const _TypingDots({required this.color});

  final Color color;

  @override
  State<_TypingDots> createState() => _TypingDotsState();
}

class _TypingDotsState extends State<_TypingDots>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < 3; i++)
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: Opacity(
                  opacity: _alpha(i),
                  child: Container(
                    width: 4.6,
                    height: 4.6,
                    decoration: BoxDecoration(
                      color: widget.color,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  /// 三步轮转：每段 1/3 周期，当前那颗亮，其余两颗淡。
  double _alpha(int index) {
    final step = (_c.value * 3).floor() % 3;
    return step == index ? 0.9 : 0.22;
  }
}
