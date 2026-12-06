part of 'agent_page.dart';

extension _ConduitView on _AgentPageState {
  Widget _buildConduit(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final s = ConduitSkin.of(context);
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
        drawerEdgeDragWidth: MediaQuery.sizeOf(context).width,
        drawerScrimColor: Colors.black.withValues(alpha: .32),
        body: SafeArea(
          child: Column(
            children: [
              _conduitHead(s, t),
              if (_nudge != null) _nudgeBanner(s, t),
              Expanded(child: _conduitBody(s, t)),
            ],
          ),
        ),
      ),
    );
  }

  /// 聊天里的确认卡：不弹层，就放在这句回复里，切出去再回来还在。
  Widget _askCard(AskPrompt ask, ConduitSkin s, Tokens t) {
    final pending = ask.pending;
    final label = ask.label.isEmpty
        ? (ask.tool.isEmpty ? '动一下' : ask.tool)
        : ask.label;
    final verdict = switch (ask.status) {
      'allowed' => '已同意',
      'denied' => '先不动',
      'expired' => '已撤回',
      _ => '',
    };
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.fromLTRB(16, 13, 16, 13),
      decoration: BoxDecoration(
        color: s.incoming,
        borderRadius: BorderRadius.circular(R.lg),
        border: Border.all(color: s.line),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.shield_moon_outlined, size: 16, color: s.heart),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '让我$label？',
                  style: serifStyle(t, size: 16.5, color: s.ink),
                ),
              ),
            ],
          ),
          if (ask.preview.isNotEmpty) ...[
            const SizedBox(height: 8),
            AskPreview(
              text: ask.preview,
              style: sansStyle(t, size: 13.5, color: s.muted, height: 1.5),
              maxHeight: 200,
            ),
          ],
          const SizedBox(height: 12),
          if (pending)
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => _answerAsk(ask, false),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: s.ink,
                      side: BorderSide(color: s.line),
                      minimumSize: const Size(0, 42),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(R.md),
                      ),
                    ),
                    child: const Text('先不'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    onPressed: () => _answerAsk(ask, true),
                    style: FilledButton.styleFrom(
                      backgroundColor: s.pink,
                      minimumSize: const Size(0, 42),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(R.md),
                      ),
                    ),
                    child: const Text('可以'),
                  ),
                ),
              ],
            )
          else
            Row(
              children: [
                Text(verdict, style: sansStyle(t, size: 13, color: s.muted)),
                if (ask.status == 'expired') ...[
                  const SizedBox(width: 8),
                  Text(
                    '等太久，已经不作数了；要动就再说一次',
                    style: sansStyle(t, size: 12, color: s.muted),
                  ),
                ],
              ],
            ),
        ],
      ),
    );
  }

  /// 小花的标记：Q 版头像压在浅色小方块上，空对话与署名各用一次。
  Widget _mark(ConduitSkin s, double size) => ClipRRect(
    borderRadius: BorderRadius.circular(size * .3),
    child: Container(
      width: size,
      height: size,
      color: s.incoming,
      child: Image.asset(
        ConduitSkin.mark,
        fit: BoxFit.cover,
        excludeFromSemantics: true,
      ),
    ),
  );

  Widget _round({
    required String label,
    required IconData icon,
    required ConduitSkin s,
    required VoidCallback? onPressed,
  }) => Tooltip(
    message: label,
    child: SizedBox.square(
      dimension: 42,
      child: Material(
        color: s.incoming,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: Icon(
            icon,
            size: 21,
            color: onPressed == null ? s.muted.withValues(alpha: .4) : s.ink,
          ),
        ),
      ),
    ),
  );

  Widget _conduitHead(ConduitSkin s, Tokens t) {
    final named = (_session?.title ?? '').trim();
    final title = named.isEmpty || named == '新对话' ? '小助手' : named;
    final canPick = !_busy && !_booting && _bootError == null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 6, 6, 6),
      child: Row(
        children: [
          _round(
            label: '回去',
            icon: Icons.chevron_left_rounded,
            s: s,
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: AnimatedBuilder(
              animation: _scroll,
              builder: (context, _) {
                // Conduit 的胶囊静止时只露模型名，往上滚才把会话标题带出来。
                final scrolled = _scroll.hasClients && _scroll.offset > 6;
                return Align(
                  alignment: Alignment.center,
                  child: InkWell(
                    key: const Key('model-pill'),
                    borderRadius: BorderRadius.circular(999),
                    onTap: canPick ? _pickModel : null,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: MediaQuery.sizeOf(context).width * .66,
                      ),
                      child: Material(
                        color: s.incoming,
                        shape: const StadiumBorder(),
                        clipBehavior: Clip.antiAlias,
                        child: SizedBox(
                          height: 46,
                          child: Center(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                              ),
                              child: AnimatedSwitcher(
                                duration: const Duration(milliseconds: 160),
                                child: scrolled
                                    ? _pillTitled(s, t, title)
                                    : _pillResting(s, t, canPick),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(width: 4),
          _round(
            label: '新对话',
            icon: Icons.edit_square,
            s: s,
            onPressed: _busy || _booting || _store == null
                ? null
                : () => _newSession(),
          ),
          const SizedBox(width: 2),
          _round(
            label: '更多',
            icon: Icons.more_horiz_rounded,
            s: s,
            onPressed: _chatMenu,
          ),
        ],
      ),
    );
  }

  Widget _pillResting(ConduitSkin s, Tokens t, bool canPick) => Row(
    key: const ValueKey('resting'),
    mainAxisSize: MainAxisSize.min,
    children: [
      Flexible(
        child: Text(
          _modelChipLabel,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: sansStyle(t, size: 17, color: s.ink, height: 1.1),
        ),
      ),
      if (canPick) ...[
        const SizedBox(width: 3),
        Icon(Icons.keyboard_arrow_down_rounded, size: 13, color: s.muted),
      ],
    ],
  );

  Widget _pillTitled(ConduitSkin s, Tokens t, String title) => Column(
    key: const ValueKey('titled'),
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: sansStyle(
          t,
          size: 15,
          weight: FontWeight.w600,
          color: s.ink,
          height: 1.15,
        ),
      ),
      const SizedBox(height: 2),
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              _modelChipLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: sansStyle(t, size: 12, color: s.muted, height: 1.2),
            ),
          ),
          const SizedBox(width: 2),
          Icon(Icons.keyboard_arrow_down_rounded, size: 9, color: s.muted),
        ],
      ),
    ],
  );

  /// 页头右边那颗「…」：把原来散在页头的入口收进一张弹层。
  Future<void> _chatMenu() async {
    final picked = await showConduitSheet<String>(
      context,
      builder: (ctx) {
        final s = ConduitSkin.of(ctx);
        final t = Tokens.of(ctx);
        return ListView(
          primary: false,
          shrinkWrap: true,
          padding: const EdgeInsets.only(bottom: 8),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 8),
              child: Text('这条对话', style: s.heading(ctx)),
            ),
            ConduitOption(
              label: '对话列表',
              detail: '换一条继续，或者看看之前聊过什么',
              onTap: () => Navigator.of(ctx).pop('sessions'),
            ),
            if (_profile.runsOnDevice)
              ConduitOption(
                label: '记着的事',
                detail: '小花替你收着的偏好和线索',
                onTap: () => Navigator.of(ctx).pop('memory'),
              ),
            ConduitOption(
              label: '新对话',
              detail: '换一串干净的，这条会留在列表里',
              onTap: () => Navigator.of(ctx).pop('new'),
            ),
            ConduitOption(
              label: '分享这条对话',
              detail: '复制文字，或者交给手机上的其他 App',
              onTap: () => Navigator.of(ctx).pop('share'),
            ),
            ConduitOption(
              label: '删掉这条对话',
              detail: '只删这台手机上的这一串聊天',
              onTap: () => Navigator.of(ctx).pop('delete'),
            ),
            const SizedBox(height: 6),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
              child: Text(
                '删掉这条对话只清这台手机上的记录',
                style: sansStyle(t, size: 12, color: s.muted),
              ),
            ),
          ],
        );
      },
    );
    if (!mounted || picked == null) return;
    switch (picked) {
      case 'sessions':
        await _openSessions();
        break;
      case 'memory':
        final memory = _memory;
        if (memory != null) {
          await showMemorySheet(context, client: memory);
        }
        break;
      case 'new':
        await _newSession();
        break;
      case 'share':
        await _shareSheet();
        break;
      case 'delete':
        await _deleteSession(_sessionId);
        break;
    }
  }

  /// 顶部那条「小花想跟你说一句」。点整条落进对话；右边小叉本次不再弹。
  Widget _nudgeBanner(ConduitSkin s, Tokens t) {
    final nudge = _nudge;
    if (nudge == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
      child: Material(
        color: s.quote,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: _openNudge,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
            child: Row(
              children: [
                Icon(Icons.auto_awesome_rounded, size: 16, color: s.heart),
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
                          size: 11,
                          weight: FontWeight.w600,
                          color: s.muted,
                          height: 1.3,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        nudge.text,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: sansStyle(
                          t,
                          size: 14,
                          color: s.ink,
                          height: 1.45,
                        ),
                      ),
                    ],
                  ),
                ),
                Tooltip(
                  message: '先不看',
                  child: InkResponse(
                    onTap: _dismissNudge,
                    radius: 22,
                    child: SizedBox.square(
                      dimension: 40,
                      child: Icon(
                        Icons.close_rounded,
                        size: 18,
                        color: s.muted,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// 空对话：一句招呼 + 三句可以直接点的话。不做插画，留白就够了。
  Widget _welcome(ConduitSkin s, Tokens t) {
    const lines = [
      (Icons.history_rounded, '我这周都记了什么'),
      (Icons.photo_library_outlined, '哪次提过照片排版'),
      (Icons.summarize_outlined, '我手帐里有哪些报告'),
    ];
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 24, 24, 120),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _mark(s, 46),
              const SizedBox(height: 22),
              Text(
                '今天想一起翻哪一页？',
                textAlign: TextAlign.center,
                style: sansStyle(
                  t,
                  size: 28,
                  weight: FontWeight.w700,
                  color: s.ink,
                  height: 1.22,
                  letterSpacing: -0.3,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                '我在。手帐、股票、路书，想到哪句就说哪句。',
                textAlign: TextAlign.center,
                style: sansStyle(t, size: 14.5, color: s.muted, height: 1.6),
              ),
              const SizedBox(height: 30),
              for (final line in lines) ...[
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Material(
                    color: Colors.transparent,
                    borderRadius: BorderRadius.circular(18),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => _sendText(line.$2),
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: s.line),
                        ),
                        child: Row(
                          children: [
                            Icon(line.$1, size: 18, color: s.muted),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                line.$2,
                                style: sansStyle(
                                  t,
                                  size: 15,
                                  weight: FontWeight.w500,
                                  color: s.ink,
                                  height: 1.4,
                                ),
                              ),
                            ),
                            Icon(
                              Icons.arrow_upward_rounded,
                              size: 15,
                              color: s.muted.withValues(alpha: .6),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _conduitBody(ConduitSkin s, Tokens t) {
    if (_booting) return const Center(child: _WritingDots(big: true));
    if (_bootError != null) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
          child: Container(
            padding: const EdgeInsets.all(18),
            decoration: s.surface(s.quote, 20),
            child: Text(
              '没起来：$_bootError',
              style: sansStyle(t, size: 14, color: s.ink, height: 1.6),
            ),
          ),
        ),
      );
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        if (_bubbles.isEmpty)
          _welcome(s, t)
        else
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
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.manual,
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 154),
                itemCount: _bubbles.length,
                itemBuilder: (_, i) =>
                    _conduitBubble(s, t, _bubbles[i], i == _bubbles.length - 1),
              ),
            ),
          ),
        PositionedDirectional(
          end: 18,
          bottom: 122,
          child: ListenableBuilder(
            listenable: _scroll,
            builder: (_, _) {
              if (_bubbles.isEmpty ||
                  !_scroll.hasClients ||
                  !_scroll.position.hasContentDimensions ||
                  _scroll.position.extentAfter <= ConduitSkin.target) {
                return const SizedBox.shrink();
              }
              return Tooltip(
                message: '回到最新消息',
                child: Material(
                  color: s.incoming,
                  shape: const CircleBorder(),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => _toBottom(force: true),
                    child: SizedBox.square(
                      dimension: 40,
                      child: Icon(
                        Icons.arrow_downward_rounded,
                        size: 18,
                        color: s.ink,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        Positioned(
          left: ConduitSkin.pageGutter,
          right: ConduitSkin.pageGutter,
          bottom: 10,
          child: _conduitComposer(s, t),
        ),
      ],
    );
  }

  String _stamp(_Bubble b) {
    final at = b.at;
    if (at == null) return '';
    final hh = at.hour.toString().padLeft(2, '0');
    final mm = at.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  /// 正文里连着的空行并成一行：气泡行高本来就开，再空一行整段就散了。
  static String _tight(String text) => text
      .replaceAll(RegExp(r'[ \t]+'), ' ')
      .replaceAll(RegExp(r'\n\s*\n+'), '\n');

  /// 一条回复按空行切成几段，各自成块——像聊天时一句一句说，
  /// 而不是一整段砸过来。切分规则在 chat_segments.dart。
  Widget _chatText(Tokens t, ConduitSkin s, String body, String full) {
    final parts = chatSegments(body);
    Widget block(String text) => HandMarkdown(
      text: text,
      // 照 Hanako agent 的字：正文宋体 15 / 行高 1.75（.messageAssistant
      // 是 --chat-message-font-size + 1.75，.md-content 用 --font-serif）。
      base: serifStyle(
        t,
        size: 15,
        color: s.ink,
        height: 1.75,
      ).copyWith(letterSpacing: 0),
      serif: serifStyle(
        t,
        size: 18,
        weight: FontWeight.w600,
        color: s.ink,
        height: 1.35,
      ),
      accent: s.ink,
      muted: s.muted,
      codeBg: s.quote,
      rule: s.line,
      menuBuilder: (context, editable) => _bubbleMenu(editable, full),
    );
    if (parts.length <= 1) return block(body);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < parts.length; i++) ...[
          if (i > 0) const SizedBox(height: 10),
          block(parts[i]),
        ],
      ],
    );
  }

  Widget _conduitBubble(ConduitSkin s, Tokens t, _Bubble b, bool last) {
    // 正在平滑出字的那条只画到 _revealShown；其余一律画全文。
    final shown = _shownFor(b);
    final raw = shown >= b.text.length ? b.text : b.text.substring(0, shown);
    final bodyText = b.me ? _tight(raw) : raw.trimRight();
    final hasText = bodyText.trim().isNotEmpty;
    // 空白助手行才用三点占位；已经有工具步骤卡时，卡片自己的转圈就是
    // 「还在跑」的信号，底下再跟一排点会变成两个加载指示器。
    final showCaret = !b.me && _busy && last && !hasText && b.steps.isEmpty;

    // 助手在纸面上直接读，不套气泡；用户那句是浅灰圆角块，靠右。
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (b.steps.isNotEmpty)
          Padding(
            padding: EdgeInsets.only(bottom: b.me ? 4 : 8),
            child: HandProcessFold(
              steps: b.steps,
              busy: !b.me && _busy && last,
              skin: s,
              tokens: t,
              defaultOpen: _showProcess,
            ),
          ),
        if (b.image != null)
          Padding(
            padding: const EdgeInsets.only(top: 2, bottom: 10),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: Image.memory(
                b.image!,
                width: 224,
                fit: BoxFit.cover,
                // 她说的话在图下面，别让图自己撑出奇怪的长宽比。
                errorBuilder: (_, _, _) => Container(
                  width: 224,
                  height: 140,
                  alignment: Alignment.center,
                  color: s.quote,
                  child: Text(
                    '这张图打不开了',
                    style: sansStyle(t, size: 12.5, color: s.muted),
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
              // 用户自己那句留在系统无衬线（Hanako 的 .messageUser 也不换字体），
              // 字号跟助手同一档 15，行高取 body 的 1.7。
              style: sansStyle(t, size: 15, color: s.ink, height: 1.7),
            )
          else
            // 小花写回来的是 markdown，标题和正文同一族无衬线，靠字号分层。
            // 出字时套一层 260ms 的 AnimatedSize，块不再一格一格地跳（Kelivo 同款）。
            _streamingMotion(
              on: _busy && last,
              child: _chatText(t, s, bodyText, b.text),
            )
        else if (showCaret)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: _WritingDots(),
          ),
        // 已经在出字了，句末还跟一小格动画：一眼能看出这句没写完。
        if (_busy && last && hasText)
          const Padding(
            padding: EdgeInsets.only(left: 4, top: 6),
            child: _WritingDots(),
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
        for (final ask in b.asks) _askCard(ask, s, t),
        if (!b.me &&
            last &&
            b.at != null &&
            !identical(b, _live) &&
            !identical(b, _revealing))
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _stamp(b),
                  style: sansStyle(t, size: 11, color: s.muted, height: 1.2),
                ),
                const SizedBox(width: 4),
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
                  icon: Icons.ios_share_rounded,
                  label: '分享',
                  message: '分享这条对话',
                  onTap: _shareSheet,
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
      // Conduit 的用户气泡：四角同圆、没有尾巴，浅灰底浮在白纸上。
      return Padding(
        padding: const EdgeInsets.only(bottom: 24),
        child: Semantics(
          label: '我',
          container: true,
          child: Align(
            alignment: Alignment.centerRight,
            child: Container(
              constraints: BoxConstraints(
                maxWidth: MediaQuery.sizeOf(context).width * .78,
              ),
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
              decoration: BoxDecoration(
                color: s.incoming,
                // Conduit 的 AppBorderRadius.chatBubble = 20
                borderRadius: BorderRadius.circular(20),
              ),
              child: body,
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 26),
      child: Semantics(
        label: '小助手',
        container: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _mark(s, 18),
                const SizedBox(width: 7),
                Text(
                  '小花',
                  style: sansStyle(
                    t,
                    size: 13,
                    weight: FontWeight.w600,
                    color: s.muted,
                    height: 1.2,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 9),
            body,
          ],
        ),
      ),
    );
  }

  /// 输入框上方的快捷开关：模型、深度思考。样式照 Kelivo 的小胶囊，
  /// 但只放真能切换的：联网/工作区要内核给参数，先不摆假开关。
  Widget _composerChips(ConduitSkin s, Tokens t) {
    Widget chip({
      required IconData icon,
      required String label,
      required bool active,
      required VoidCallback? onTap,
      String message = '',
    }) {
      final fg = active ? s.canvas : s.muted;
      return Tooltip(
        message: message,
        child: Material(
          color: active ? s.ink : s.incoming.withValues(alpha: 0.62),
          shape: StadiumBorder(
            side: BorderSide(
              color: active ? s.ink : s.line.withValues(alpha: 0.85),
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 13, color: fg),
                  const SizedBox(width: 5),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 160),
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: sansStyle(
                        t,
                        size: 12,
                        weight: FontWeight.w500,
                        color: fg,
                        height: 1.2,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return SizedBox(
      width: double.infinity,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            chip(
              icon: Icons.memory_rounded,
              label: _modelChipLabel,
              active: false,
              message: '换模型',
              onTap: _busy || _booting ? null : _pickModel,
            ),
            const SizedBox(width: 6),
            chip(
              icon: Icons.auto_awesome_rounded,
              label: '深度思考',
              active: _showProcess,
              message: _showProcess ? '想得更久一点（已开）' : '打开后想得更久，也更慢',
              onTap: _toggleShowProcess,
            ),
          ],
        ),
      ),
    );
  }

  /// 药丸上只显示模型名最后一段：`work/gpt-6.2-sol` → `gpt-6.2-sol`。
  String get _modelChipLabel {
    for (final m in _models) {
      if (m.id == _model && m.label.trim().isNotEmpty) return m.label.trim();
    }
    final cut = _model.lastIndexOf('/');
    final name = cut >= 0 ? _model.substring(cut + 1) : _model;
    return name.trim().isEmpty ? '选模型' : name;
  }

  /// 输入坞里的圆钮，外面留 44 的触区。
  Widget _dockButton({
    required ConduitSkin s,
    required IconData icon,
    required Color tint,
    required VoidCallback? onPressed,
    String message = '',
    double size = 38,
  }) => Tooltip(
    message: message,
    child: SizedBox.square(
      dimension: ConduitSkin.target,
      child: Center(
        child: Material(
          color: Colors.transparent,
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onPressed,
            child: SizedBox.square(
              dimension: size,
              child: Icon(
                icon,
                size: 21,
                color: onPressed == null ? tint.withValues(alpha: .4) : tint,
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _dockSend(
    ConduitSkin s, {
    required bool canSend,
    bool queued = false,
    VoidCallback? onTap,
  }) => Tooltip(
    message: queued ? '插一句' : '发送',
    child: SizedBox.square(
      dimension: ConduitSkin.target,
      child: Center(
        child: Material(
          color: canSend ? s.accent : s.quote,
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: canSend ? (onTap ?? _send) : null,
            child: SizedBox.square(
              dimension: 38,
              child: Icon(
                Icons.arrow_upward_rounded,
                size: 20,
                color: canSend ? s.canvas : s.muted.withValues(alpha: .5),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  /// 跑着的时候右下角那颗：按下去收住，半截话留着。
  Widget _dockStop(ConduitSkin s) => Tooltip(
    message: '停下',
    child: SizedBox.square(
      dimension: ConduitSkin.target,
      child: Center(
        child: Material(
          color: s.quote,
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: _stopRun,
            child: SizedBox.square(
              dimension: 38,
              child: Icon(Icons.stop_rounded, size: 18, color: s.ink),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _attachment(ConduitSkin s, Tokens t) {
    final shot = _shot;
    final file = _fileBytes;
    if (shot == null && file == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: s.incoming,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: shot != null
                  ? Image.memory(shot, width: 44, height: 44, fit: BoxFit.cover)
                  : Container(
                      width: 44,
                      height: 44,
                      color: s.quote,
                      child: Icon(
                        Icons.description_outlined,
                        size: 21,
                        color: s.muted,
                      ),
                    ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    shot != null ? '这张照片' : _fileName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: sansStyle(
                      t,
                      size: 13.5,
                      weight: FontWeight.w500,
                      color: s.ink,
                      height: 1.3,
                    ),
                  ),
                  Text(
                    '会跟她这句话一起发过去',
                    style: sansStyle(
                      t,
                      size: 11.5,
                      color: s.muted,
                      height: 1.3,
                    ),
                  ),
                ],
              ),
            ),
            InkResponse(
              onTap: _clearShot,
              radius: 20,
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Icon(Icons.close_rounded, size: 17, color: s.muted),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _conduitComposer(ConduitSkin s, Tokens t) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _attachment(s, t),
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: _composerChips(s, t),
        ),
        Container(
          decoration: BoxDecoration(
            // Conduit 的输入坞是实心 surfaceContainerHighest，不是毛玻璃。
            color: s.incoming,
            border: Border.all(color: s.line),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(5, 5, 5, 5),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                _dockButton(
                  message: '图片或文件',
                  s: s,
                  icon: Icons.add_rounded,
                  tint: s.ink,
                  onPressed: _busy || _booting || _store == null
                      ? null
                      : _attach,
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: AnimatedSize(
                      duration: const Duration(milliseconds: 180),
                      curve: Curves.easeOutCubic,
                      alignment: Alignment.topCenter,
                      child: TextField(
                        controller: _input,
                        enabled: _bootError == null,
                        minLines: 1,
                        maxLines: 3,
                        textInputAction: TextInputAction.newline,
                        contextMenuBuilder: (context, editable) =>
                            conduitTextToolbar(
                              context,
                              anchors: editable.contextMenuAnchors,
                              buttonItems: editable.contextMenuButtonItems,
                            ),
                        cursorColor: s.ink,
                        style: sansStyle(
                          t,
                          size: 16,
                          color: s.ink,
                          height: 1.5,
                        ),
                        decoration: InputDecoration(
                          hintText: '说点什么…',
                          hintStyle: sansStyle(
                            t,
                            size: 16,
                            color: s.muted,
                            height: 1.5,
                          ),
                          isDense: true,
                          filled: false,
                          constraints: const BoxConstraints(minHeight: 44),
                          contentPadding: const EdgeInsets.fromLTRB(
                            6,
                            11,
                            6,
                            11,
                          ),
                          border: InputBorder.none,
                        ),
                      ),
                    ),
                  ),
                ),
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _input,
                  builder: (_, draft, _) {
                    final has = draft.text.trim().isNotEmpty;
                    // 跑着的时候：空着就是「停止」，有字就是「插一句」。
                    if (_busy && !has) return _dockStop(s);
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
          ),
        ),
      ],
    );
  }

  /// 长按选词时那条工具条，正文各块共用一份。
  Widget _bubbleMenu(EditableTextState editable, String full) =>
      conduitTextToolbar(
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

  /// 会话列表右侧那行时间：今天写时:分，昨天写「昨天」，一周内写星期，
  /// 再早就是月/日——和 Conduit 的侧栏时间戳一个读法。
  String _sessionStamp(ChatSession session) {
    final when = DateTime.fromMillisecondsSinceEpoch(session.updated);
    final now = DateTime.now();
    final days = DateTime(
      now.year,
      now.month,
      now.day,
    ).difference(DateTime(when.year, when.month, when.day)).inDays;
    if (days <= 0) {
      final hh = when.hour.toString().padLeft(2, '0');
      final mm = when.minute.toString().padLeft(2, '0');
      return '$hh:$mm';
    }
    if (days == 1) return '昨天';
    if (days < 7) {
      const week = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
      return week[when.weekday - 1];
    }
    return '${when.month}/${when.day}';
  }

  /// 把整段对话摊成文字，Markdown 版给笔记、纯文字版给聊天框。
  String _transcript({required bool markdown}) {
    final title = (_session?.title ?? '').trim();
    final named = title.isNotEmpty && title != '新对话';
    final b = StringBuffer();
    if (named) b.writeln(markdown ? '# $title\n' : '$title\n');
    for (final m in _bubbles) {
      final text = m.text.trim();
      if (text.isEmpty) continue;
      final who = m.me ? '我' : '小花';
      b.writeln(markdown ? '**$who**：$text\n' : '$who：$text\n');
    }
    return b.toString().trim();
  }

  /// Conduit 的分享面板：复制纯文字 / 复制 Markdown / 交给系统分享。
  Future<void> _shareSheet() async {
    if (_bubbles.isEmpty) {
      _toast('还没聊什么，先聊两句再分享');
      return;
    }
    final picked = await showConduitSheet<String>(
      context,
      builder: (ctx) {
        final s = ConduitSkin.of(ctx);
        final t = Tokens.of(ctx);
        return ListView(
          primary: false,
          shrinkWrap: true,
          padding: const EdgeInsets.only(bottom: 8),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 4),
              child: Text('分享这条对话', style: s.heading(ctx)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
              child: Text(
                '整段带走，或者只复制成一篇能读的笔记。',
                style: sansStyle(t, size: 13, color: s.muted, height: 1.5),
              ),
            ),
            ConduitOption(
              label: '复制对话',
              detail: '纯文字，粘到聊天框里也整齐',
              onTap: () => Navigator.of(ctx).pop('text'),
            ),
            ConduitOption(
              label: '复制为 Markdown',
              detail: '带标题和加粗，存进笔记更好读',
              onTap: () => Navigator.of(ctx).pop('md'),
            ),
            ConduitOption(
              label: '系统分享',
              detail: '交给手机上的其他 App',
              onTap: () => Navigator.of(ctx).pop('system'),
            ),
          ],
        );
      },
    );
    if (!mounted || picked == null) return;
    final title = (_session?.title ?? '').trim();
    if (picked == 'text') {
      await Clipboard.setData(
        ClipboardData(text: _transcript(markdown: false)),
      );
      if (mounted) _toast('对话已复制');
      return;
    }
    final md = _transcript(markdown: true);
    if (picked == 'md') {
      await Clipboard.setData(ClipboardData(text: md));
      if (mounted) _toast('Markdown 已复制');
      return;
    }
    final ok = await ShareInbox.shareText(
      title: title.isEmpty || title == '新对话' ? '小花助手' : title,
      text: md,
    );
    if (!mounted) return;
    if (ok) return;
    await Clipboard.setData(ClipboardData(text: md));
    if (mounted) _toast('系统分享没起来，已经复制为 Markdown');
  }

  Widget _footAction({
    required Tokens t,
    required ConduitSkin s,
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
        radius: 16,
        child: SizedBox.square(
          dimension: 28,
          child: Center(
            child: Icon(
              icon,
              size: 14,
              color: on ? s.muted : s.muted.withValues(alpha: 0.35),
              semanticLabel: label,
            ),
          ),
        ),
      ),
    );
  }

  /// 对话列表：从左边滑出来的一列，搜索、按天分组、长按删。
  Widget _sessionDrawer(ConduitSkin s) {
    final w = MediaQuery.sizeOf(context).width;
    final width = w > 400 ? 340.0 : w * .88;
    const edge = BorderRadius.horizontal(right: Radius.circular(24));
    return Drawer(
      width: width,
      backgroundColor: s.canvas,
      elevation: 18,
      shape: RoundedRectangleBorder(
        borderRadius: edge,
        side: BorderSide(color: s.line),
      ),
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
            final when = DateTime.fromMillisecondsSinceEpoch(session.updated);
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
                  padding: const EdgeInsets.fromLTRB(20, 10, 12, 2),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '对话',
                          style: sansStyle(
                            t,
                            size: 28,
                            weight: FontWeight.w700,
                            color: s.ink,
                            height: 1.2,
                            letterSpacing: -0.4,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: () async {
                          Navigator.of(ctx).pop();
                          await _newSession();
                        },
                        style: TextButton.styleFrom(
                          backgroundColor: s.accent,
                          foregroundColor: s.canvas,
                          minimumSize: const Size(84, 40),
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          shape: const StadiumBorder(),
                          textStyle: sansStyle(
                            t,
                            size: 13.5,
                            weight: FontWeight.w600,
                          ),
                        ),
                        child: const Text('新对话'),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
                  child: TextField(
                    controller: _sessionSearch,
                    style: sansStyle(t, size: 15),
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: '找一句说过的话…',
                      hintStyle: sansStyle(t, size: 15, color: s.muted),
                      filled: true,
                      fillColor: s.quote,
                      prefixIcon: Icon(Icons.search, size: 19, color: s.muted),
                      suffixIcon: q.isEmpty
                          ? null
                          : IconButton(
                              icon: const Icon(Icons.close, size: 17),
                              onPressed: () {
                                _sessionSearch.clear();
                                setSheet(() => _sessionQuery = '');
                              },
                            ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide.none,
                      ),
                      contentPadding: const EdgeInsets.symmetric(vertical: 12),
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
                          padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                          child: Text('还没有别的对话。', style: s.detail(ctx)),
                        )
                      else if (rows.isEmpty)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                          child: Text('没有哪条对话提过「$q」。', style: s.detail(ctx)),
                        ),
                      for (final group in groups.entries) ...[
                        Padding(
                          padding: const EdgeInsets.fromLTRB(20, 12, 20, 2),
                          child: Text(
                            group.key,
                            style: sansStyle(
                              t,
                              size: 11.5,
                              weight: FontWeight.w600,
                              color: s.muted,
                              height: 1.2,
                              letterSpacing: .4,
                            ),
                          ),
                        ),
                        for (final session in group.value)
                          ConduitOption(
                            label: session.title.isEmpty
                                ? '新对话'
                                : session.title,
                            trailing: _sessionStamp(session),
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
                          padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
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
    );
  }
}

/// 流式和开页等待用的三点动画（Kelivo 那套），按位置分成两个号。
class _WritingDots extends StatelessWidget {
  const _WritingDots({this.big = false});

  final bool big;

  @override
  Widget build(BuildContext context) {
    final s = ConduitSkin.of(context);
    return LoadingDots(
      color: s.muted,
      dotSize: big ? 10 : 7,
      spacing: big ? 7 : 5,
      height: big ? 18 : 14,
    );
  }
}

/// 出字时给内容块套一层尺寸补间，难点是停止时要换回普通子树，
/// 否则完成态会一直挂着 AnimatedSize。
Widget _streamingMotion({required bool on, required Widget child}) {
  if (!on) return child;
  return AnimatedSize(
    key: const ValueKey('streaming-motion'),
    duration: const Duration(milliseconds: 260),
    curve: Curves.easeOutCubic,
    alignment: Alignment.topLeft,
    clipBehavior: Clip.hardEdge,
    child: child,
  );
}
