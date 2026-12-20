import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown/flutter_markdown.dart';

import '../core/cards.dart';
import '../core/gateway.dart';
import '../core/library.dart';
import '../core/tavern.dart';
import 'connect.dart';
import 'files.dart';
import 'kit.dart';
import 'roles.dart';
import 'studio.dart';

class Room extends StatefulWidget {
  const Room(this.app, this.story, {super.key});
  final Tavern app;
  final Story story;
  @override
  State<Room> createState() => _RoomState();
}

class _RoomState extends State<Room> with WidgetsBindingObserver {
  Tavern get app => widget.app;
  Story get story => widget.story;
  late final input = TextEditingController(text: story.draft);
  final scroll = ScrollController();
  double drag = 0;
  bool away = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    scroll.addListener(() {
      final value = scroll.offset > 300;
      if (away != value) setState(() => away = value);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) app.flushDraft(story);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    app.flushDraft(story);
    input.dispose();
    scroll.dispose();
    super.dispose();
  }

  void bottom() {
    if (!scroll.hasClients) return;
    if (context.reduced || scroll.offset > 1500) {
      scroll.jumpTo(0);
    } else {
      scroll.animateTo(
        0,
        duration: const Duration(milliseconds: 170),
        curve: Curves.easeOut,
      );
    }
  }

  Future<void> generate(ActionType action, {String? speaker}) async {
    if (!app.ready) {
      final saved = await open<bool>(context, Connect(app));
      if (saved != true || !mounted) return;
    }
    bottom();
    try {
      await app.run(
        story,
        action,
        input: action == ActionType.send ? input.text : '',
        speaker: speaker,
        accepted: input.clear,
      );
    } catch (e) {
      if (mounted) toast(context, explain(e));
    }
  }

  Future<void> move(Turn turn, int step) async {
    final index = story.turns.indexOf(turn);
    if (index < 0 || app.active.containsKey(story.id)) return;
    final next = turn.selected + step;
    if (next >= turn.choices.length && index == story.turns.length - 1) {
      await generate(ActionType.swipe);
    } else if (next >= 0 && next < turn.choices.length) {
      await app.edit(story, index, select: next);
    }
  }

  void monitor() => sheet<void>(context, '请求监控面板', (ctx) {
    return ListenableBuilder(
      listenable: app,
      builder: (_, __) {
        final items = app.traces;
        if (items.isEmpty) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 20),
            child: Caption(
              '还没有发送过请求。发送一条消息或点击预填重生成后，这里会显示实际报文、首字延迟、Token 消耗与降级状态。',
            ),
          );
        }
        return ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(ctx).height * .68,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Caption('最近 ${items.length} 次请求'),
                  Touch(
                    label: '清空监控记录',
                    tap: app.clearTraces,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      child: Text(
                        '清空',
                        style: TextStyle(color: ctx.quiet, fontSize: 13),
                      ),
                    ),
                  ),
                ],
              ),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: items.length,
                  separatorBuilder: (_, __) => const Divider(),
                  itemBuilder: (_, i) => _TraceCard(items[i]),
                ),
              ),
            ],
          ),
        );
      },
    );
  });

  void options() {
    final person = app.prefs.persona(story.personaId);
    sheet<void>(context, story.title, (ctx) {
      void go(VoidCallback action) {
        Navigator.pop(ctx);
        action();
      }

      return Column(
        children: [
          if (story.group)
            RowLink(
              FIcons.usersRound,
              '群聊成员',
              () => go(() => open(context, GroupEditor(app, story: story))),
            )
          else
            RowLink(
              FIcons.userRound,
              '角色卡',
              () => go(() => open(context, RolePage(app, story.members.first))),
            ),
          RowLink(
            FIcons.contact,
            '切换身份',
            () => go(() => open(context, Identities(app, story: story))),
            detail: person.name,
          ),
          RowLink(
            FIcons.bookOpen,
            '记忆与作者注记',
            () => go(() => open(context, Snippets(app, story: story))),
          ),
          RowLink(
            FIcons.cable,
            '连接模型',
            () => go(() => open<bool>(context, Connect(app))),
            detail: app.ready ? app.prefs.connection.model : '尚未连接',
          ),
          RowLink(
            FIcons.share,
            '导出聊天记录',
            () => go(
              () => exportFile(
                context,
                story.title,
                Cards.chat(
                  story,
                  story.group
                      ? story.title
                      : app.roles[story.members.first]!.name,
                  person.name,
                ),
                'jsonl',
              ),
            ),
          ),
          RowLink(
            FIcons.messageSquarePlus,
            '新建会话',
            () => go(() async {
              final fresh = await app.start(
                story.members,
                personaId: story.personaId,
              );
              if (mounted) {
                Navigator.pushReplacement(
                  context,
                  MaterialPageRoute(builder: (_) => Room(app, fresh)),
                );
              }
            }),
            detail: '保留这段聊天，另开一个新故事',
          ),
          RowLink(
            FIcons.trash2,
            '清空本次聊天',
            () => go(() async {
              if (await confirm(
                context,
                '确定清空这段聊天？',
                '删除消息、草稿、摘要、固定记忆与作者注记。角色卡和其他会话都会保留。',
              )) {
                await app.restart(story);
                if (mounted) input.clear();
              }
            }),
            danger: true,
          ),
        ],
      );
    });
  }

  void tools() => sheet<void>(context, '聊天工具', (ctx) {
    void go(VoidCallback action) {
      Navigator.pop(ctx);
      action();
    }

    return Column(
      children: [
        if (story.group)
          for (final id in story.members.where(
            (id) => !story.muted.contains(id),
          ))
            RowLink(
              FIcons.messageCircle,
              '让 ${app.roles[id]!.name} 发言',
              () => go(() => generate(ActionType.speak, speaker: id)),
              start: Face(app, app.roles[id], size: 36),
            )
        else
          RowLink(
            FIcons.messagesSquare,
            '让角色发言',
            () => go(() => generate(ActionType.speak)),
          ),
        if (story.turns.lastOrNull?.user == false) ...[
          RowLink(
            FIcons.forward,
            '续写最后一条',
            () => go(() => generate(ActionType.resume)),
          ),
          RowLink(
            FIcons.refreshCw,
            '重新生成',
            () => go(() => generate(ActionType.swipe)),
          ),
          RowLink(
            FIcons.zap,
            '预填重生成',
            () => go(() => generate(ActionType.prefill)),
            detail: '使用开头引导续写',
          ),
        ],
        RowLink(
          FIcons.zap,
          '管理快捷回复',
          () => go(() => open(context, Snippets(app))),
        ),
        for (final line in app.prefs.shortcuts)
          RowLink(
            FIcons.textAlignStart,
            line,
            () => go(() {
              final text = input.text + line;
              input.value = TextEditingValue(
                text: text,
                selection: TextSelection.collapsed(offset: text.length),
              );
              app.draft(story, text);
            }),
          ),
      ],
    );
  });

  void actions(Turn t) => sheet<void>(context, t.current.name, (ctx) {
    final last = t == story.turns.lastOrNull;
    void go(VoidCallback action) {
      Navigator.pop(ctx);
      action();
    }

    return Column(
      children: [
        RowLink(
          FIcons.copy,
          '复制',
          () => go(() async {
            await Clipboard.setData(ClipboardData(text: t.current.text));
            if (mounted) toast(context, '已复制');
          }),
        ),
        RowLink(
          FIcons.squarePen,
          '编辑消息',
          () => go(() async {
            final value = await ask(
              context,
              '编辑消息',
              value: t.current.text,
              lines: 9,
            );
            if (value != null && story.turns.contains(t)) {
              await app.edit(story, story.turns.indexOf(t), text: value);
            }
          }),
        ),
        if (last && t.user)
          RowLink(
            FIcons.refreshCw,
            '重试',
            () => go(() => generate(ActionType.retry)),
          ),
        if (last && !t.user) ...[
          RowLink(
            FIcons.refreshCw,
            '重新生成',
            () => go(() => generate(ActionType.swipe)),
          ),
          RowLink(
            FIcons.zap,
            '预填重生成',
            () => go(() => generate(ActionType.prefill)),
            detail: '使用开头引导续写',
          ),
          RowLink(
            FIcons.forward,
            '续写',
            () => go(() => generate(ActionType.resume)),
          ),
        ],
        RowLink(
          FIcons.gitBranch,
          '从这里创建分支',
          () => go(() async {
            final fork = await app.branch(story, story.turns.indexOf(t));
            if (mounted) open(context, Room(app, fork));
          }),
        ),
        RowLink(
          FIcons.bookmarkPlus,
          '加入固定记忆',
          () => go(() async {
            final text = await ask(
              context,
              '加入固定记忆',
              value: t.current.text,
              lines: 6,
            );
            if (text == null) return;
            if (!story.facts.contains(text)) story.facts.add(text);
            await app.save(story, changed: false);
          }),
        ),
        if (t.choices.length > 1)
          RowLink(
            FIcons.circleMinus,
            '删除当前候选',
            () => go(() async {
              if (await confirm(context, '删除当前候选？', '同一条消息中的其他回复将保留。') &&
                  story.turns.contains(t)) {
                await app.edit(
                  story,
                  story.turns.indexOf(t),
                  removeChoice: true,
                );
              }
            }),
            danger: true,
          ),
        RowLink(
          FIcons.trash2,
          '删除消息',
          () => go(() async {
            if (await confirm(context, '删除整条消息？', '该消息的所有候选都会删除。') &&
                story.turns.contains(t)) {
              await app.edit(story, story.turns.indexOf(t));
            }
          }),
          danger: true,
        ),
      ],
    );
  });

  Widget message(Turn t, bool last, bool busy) {
    final choice = t.current;
    final controls = !busy && !t.user && (last || t.choices.length > 1);
    return GestureDetector(
      key: ValueKey(t.key),
      behavior: HitTestBehavior.opaque,
      onLongPress: () {
        HapticFeedback.selectionClick();
        actions(t);
      },
      onHorizontalDragStart: controls ? (_) => drag = 0 : null,
      onHorizontalDragUpdate: controls
          ? (event) => drag += event.primaryDelta ?? 0
          : null,
      onHorizontalDragEnd: controls
          ? (_) {
              if (drag.abs() > 54) move(t, drag < 0 ? 1 : -1);
            }
          : null,
      child: Padding(
        padding: const EdgeInsets.only(top: 16, bottom: 2),
        child: Column(
          crossAxisAlignment: t.user
              ? CrossAxisAlignment.end
              : CrossAxisAlignment.start,
          children: [
            if (t.user)
              Padding(
                padding: const EdgeInsets.only(left: 44),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 15,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: context.soft,
                    borderRadius: const BorderRadius.only(
                      topLeft: Radius.circular(20),
                      topRight: Radius.circular(20),
                      bottomLeft: Radius.circular(20),
                      bottomRight: Radius.circular(6),
                    ),
                  ),
                  child: Text(
                    choice.text,
                    style: const TextStyle(fontSize: 16.5, height: 1.5),
                  ),
                ),
              )
            else ...[
              if (story.group)
                _Author(
                  app,
                  app.roles[choice.speaker],
                  choice.name,
                  shortTime(t.time),
                ),
              if (story.group) const SizedBox(height: 9),
              _Prose(choice.text),
            ],
            if (controls)
              Row(
                mainAxisAlignment: MainAxisAlignment.start,
                children: [
                  if (t.choices.length > 1) ...[
                    Glyph(
                      FIcons.chevronLeft,
                      '上一条候选',
                      t.selected > 0 ? () => move(t, -1) : null,
                    ),
                    Text(
                      '${t.selected + 1} / ${t.choices.length}',
                      style: TextStyle(color: context.quiet, fontSize: 13),
                    ),
                    Glyph(
                      FIcons.chevronRight,
                      '下一条候选',
                      last || t.selected < t.choices.length - 1
                          ? () => move(t, 1)
                          : null,
                    ),
                  ],
                  if (last)
                    Glyph(
                      FIcons.zap,
                      '预填重生成',
                      () => generate(ActionType.prefill),
                      size: 19,
                    ),
                  Glyph(FIcons.ellipsis, '消息操作', () => actions(t), size: 20),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget composer(Run? run) => Padding(
    padding: const EdgeInsets.fromLTRB(14, 6, 14, 12),
    child: DecoratedBox(
      decoration: context.panel(radius: 26, shadow: true),
      child: Padding(
        padding: const EdgeInsets.all(5),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Glyph(FIcons.plus, '聊天工具', tools, size: 23),
            Expanded(
              child: Field(
                input,
                '写点什么…',
                lines: 5,
                compact: true,
                changed: (value) => app.draft(story, value),
              ),
            ),
            const SizedBox(width: 4),
            ValueListenableBuilder(
              valueListenable: input,
              builder: (_, value, __) {
                final send = value.text.trim().isNotEmpty;
                final stop = run != null && !send;
                return Glyph(
                  stop ? FIcons.square : FIcons.arrowUp,
                  stop ? '停止生成' : '发送',
                  stop
                      ? () => app.cancel(story)
                      : send
                      ? () => generate(ActionType.send)
                      : null,
                  solid: true,
                );
              },
            ),
          ],
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: app,
    builder: (context, _) {
      final run = app.active[story.id];
      final error = app.errors[story.id] ?? app.storageError;
      final turns = story.turns;
      final count = turns.length + (run == null ? 0 : 1);
      final actor = story.group ? null : app.roles[story.members.first];
      return Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
                child: Row(
                  children: [
                    Glyph(
                      FIcons.chevronLeft,
                      '返回',
                      () => Navigator.maybePop(context),
                      size: 21,
                      raised: true,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Touch(
                        label: story.title,
                        tap: () => open(
                          context,
                          story.group
                              ? GroupEditor(app, story: story)
                              : RolePage(app, actor!.id),
                        ),
                        child: Row(
                          children: [
                            Face(app, actor, size: 36),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    story.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 17,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  if (run != null || story.group || !app.ready)
                                    Text(
                                      run != null
                                          ? '${run.role.name} 正在输入…'
                                          : story.group
                                          ? '${story.members.length} 位角色'
                                          : '发送时连接模型',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: context.quiet,
                                        fontSize: 12,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    Glyph(
                      FIcons.activity,
                      '监控面板',
                      monitor,
                      size: 20,
                      raised: true,
                    ),
                    Glyph(
                      FIcons.ellipsis,
                      '聊天设置',
                      options,
                      size: 22,
                      raised: true,
                    ),
                  ],
                ),
              ),
              const Divider(),
              Expanded(
                child: Stack(
                  children: [
                    if (count == 0)
                      Center(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 32,
                            vertical: 20,
                          ),
                          child: Column(
                            children: [
                              Face(app, actor, size: 74),
                              const SizedBox(height: 16),
                              Text(
                                story.title,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 22,
                                ),
                              ),
                              Caption(
                                story.group
                                    ? '输入角色的名字，或用加号指定谁先发言。'
                                    : '说句话，或让角色先开口。',
                              ),
                              if (!story.group)
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Touch(
                                      label: '让角色先开口',
                                      tap: () => generate(ActionType.speak),
                                      child: const Padding(
                                        padding: EdgeInsets.all(12),
                                        child: Text(
                                          '让角色先开口',
                                          style: TextStyle(
                                            fontSize: 15,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                            ],
                          ),
                        ),
                      )
                    else
                      ListView.builder(
                        reverse: true,
                        shrinkWrap: count <= 12,
                        controller: scroll,
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        itemCount: count,
                        padding: const EdgeInsets.fromLTRB(18, 6, 18, 12),
                        itemBuilder: (context, i) {
                          final index = count - i - 1;
                          if (run != null && i == 0) {
                            return ValueListenableBuilder(
                              valueListenable: run.preview,
                              builder: (context, text, _) => Padding(
                                padding: const EdgeInsets.only(top: 20),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    _Author(app, run.role, run.role.name, ''),
                                    const SizedBox(height: 10),
                                    if (text.isEmpty)
                                      const Caption('正在输入…')
                                    else
                                      Text(
                                        text,
                                        style: const TextStyle(
                                          fontSize: 17,
                                          height: 1.65,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            );
                          }
                          if (index >= turns.length) {
                            return const SizedBox.shrink();
                          }
                          final t = turns[index];
                          final spaced =
                              index == 0 ||
                              t.time - turns[index - 1].time >
                                  const Duration(minutes: 15).inMilliseconds;
                          return Column(
                            children: [
                              if (spaced)
                                Padding(
                                  padding: const EdgeInsets.only(top: 14),
                                  child: Text(
                                    shortTime(t.time),
                                    style: TextStyle(
                                      color: context.quiet,
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                              SizedBox(
                                width: double.infinity,
                                child: message(
                                  t,
                                  index == turns.length - 1,
                                  run != null,
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    if (away)
                      Positioned(
                        right: 14,
                        bottom: 10,
                        child: Glyph(
                          FIcons.arrowDown,
                          '回到最新',
                          bottom,
                          solid: true,
                        ),
                      ),
                  ],
                ),
              ),
              if (error != null)
                Container(
                  color: context.soft,
                  padding: const EdgeInsets.only(left: 14),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          error,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            color: context.colors.error,
                          ),
                        ),
                      ),
                      if (app.failed[story.id] case final a?)
                        Glyph(FIcons.refreshCw, '重试', () => generate(a)),
                      Glyph(
                        FIcons.settings2,
                        '模型设置',
                        () => open<bool>(context, Connect(app)),
                      ),
                      if (app.errors.containsKey(story.id))
                        Glyph(FIcons.x, '关闭提示', () => app.cancel(story)),
                    ],
                  ),
                ),
              composer(run),
            ],
          ),
        ),
      );
    },
  );
}

class _Author extends StatelessWidget {
  const _Author(this.app, this.role, this.name, this.time);
  final Tavern app;
  final Role? role;
  final String name, time;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      if (role != null) ...[
        Face(app, role, size: 28),
        const SizedBox(width: 9),
      ],
      Flexible(
        child: Text(
          name,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600),
        ),
      ),
      const SizedBox(width: 10),
      Text(time, style: TextStyle(color: context.quiet, fontSize: 12)),
    ],
  );
}

class _Prose extends StatelessWidget {
  const _Prose(this.text);
  final String text;
  @override
  Widget build(BuildContext context) {
    final prose = TextStyle(fontSize: 17, height: 1.65, color: context.ink);
    final segments = narration(text);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final part in segments.where((p) => p.trim().isNotEmpty))
          if (part.startsWith('（') && part.endsWith('）') ||
              part.startsWith('(') && part.endsWith(')'))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Text(
                part.substring(1, part.length - 1),
                style: TextStyle(
                  fontSize: 15,
                  height: 1.6,
                  color: context.quiet,
                  fontStyle: FontStyle.italic,
                ),
              ),
            )
          else
            MarkdownBody(
              data: part.trim(),
              softLineBreak: true,
              shrinkWrap: true,
              sizedImageBuilder: (_) => const SizedBox.shrink(),
              styleSheet: MarkdownStyleSheet.fromTheme(Theme.of(context))
                  .copyWith(
                    p: prose,
                    em: prose.copyWith(
                      fontStyle: FontStyle.italic,
                      color: context.quiet,
                    ),
                    blockSpacing: 8,
                  ),
            ),
      ],
    );
  }
}

Iterable<String> narration(String text) sync* {
  // Avoid breaking markdown links and code spans.
  final actions = RegExp(
    r'```[\s\S]*?```|`[^`\n]*`|\]\([^\n)]*\)|（[^（）\n]+）|\([^()\n]+\)',
  );
  var offset = 0;
  for (final m in actions.allMatches(text)) {
    final part = m.group(0)!;
    if (!part.startsWith('（') && !part.startsWith('(')) continue;
    if (m.start > offset) yield text.substring(offset, m.start);
    yield part;
    offset = m.end;
  }
  if (offset < text.length) yield text.substring(offset);
}

class _TraceCard extends StatefulWidget {
  const _TraceCard(this.trace);
  final RequestTrace trace;
  @override
  State<_TraceCard> createState() => _TraceCardState();
}

class _TraceCardState extends State<_TraceCard> {
  bool expanded = false;

  @override
  Widget build(BuildContext context) {
    final t = widget.trace;
    final ok =
        t.statusCode != null && t.statusCode! >= 200 && t.statusCode! < 300;
    final clock =
        '${t.time.hour.toString().padLeft(2, '0')}:${t.time.minute.toString().padLeft(2, '0')}:${t.time.second.toString().padLeft(2, '0')}';
    final tags = <String>[
      t.mode,
      if (t.statusCode != null) 'HTTP ${t.statusCode}' else '未收到响应',
      if (t.usedPrefix) '已带prefix',
      if (t.fallbackTriggered) '已降级',
      if (t.refusalTriggered) '触发自动重试',
    ];
    final usageText = t.promptTokens != null || t.completionTokens != null
        ? 'Token ${t.promptTokens ?? '-'} in / ${t.completionTokens ?? '-'} out'
        : 'Token 未知';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '$clock · ${tags.join(' · ')}',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: ok ? null : context.colors.error,
                  ),
                ),
              ),
              Touch(
                label: '复制报文',
                tap: () async {
                  await Clipboard.setData(ClipboardData(text: t.rawPayload));
                  if (context.mounted) toast(context, '已复制原始请求 JSON');
                },
                child: const Padding(
                  padding: EdgeInsets.all(6),
                  child: Icon(FIcons.copy, size: 15),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'TTFT ${t.ttftMs ?? '-'}ms · 总耗时 ${t.totalMs ?? '-'}ms · $usageText',
            style: TextStyle(fontSize: 12, color: context.quiet),
          ),
          if (t.note.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                t.note,
                style: TextStyle(fontSize: 12, color: context.quiet),
              ),
            ),
          if (t.errorBody != null && t.errorBody!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                t.errorBody!,
                maxLines: 6,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: context.colors.error),
              ),
            ),
          Touch(
            label: expanded ? '收起请求报文' : '查看原始请求 JSON',
            tap: () => setState(() => expanded = !expanded),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Text(
                expanded ? '收起原始请求 JSON' : '展开原始请求 JSON',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          if (expanded)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: context.soft,
                borderRadius: BorderRadius.circular(10),
              ),
              child: SelectableText(
                t.rawPayload,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
              ),
            ),
        ],
      ),
    );
  }
}
