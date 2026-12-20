import 'dart:convert';
import 'package:flutter/material.dart';
import '../core/cards.dart';
import '../core/context.dart';
import '../core/gateway.dart';
import '../core/library.dart';
import '../core/tavern.dart';
import 'connect.dart';
import 'files.dart';
import 'kit.dart';

class Studio extends StatelessWidget {
  const Studio(this.app, {super.key});
  final Tavern app;
  static const modes = {'system': '跟随系统', 'light': '浅色', 'dark': '深色'};
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: app,
    builder: (context, _) {
      final prefs = app.prefs;
      return PageShell(
        '设置与工具',
        ListView(
          padding: const EdgeInsets.all(18),
          children: [
            Panel(
              children: [
                RowLink(
                  FIcons.keyRound,
                  '连接模型',
                  () => open<bool>(context, Connect(app)),
                  detail: app.ready ? prefs.connection.model : '尚未连接',
                ),
                RowLink(
                  FIcons.userRound,
                  '我的身份',
                  () => open(context, Identities(app)),
                  detail: '新会话使用 · ${prefs.persona(prefs.personaId).name}',
                ),
                RowLink(FIcons.sunMoon, '外观', () async {
                  final mode = await sheet<String>(
                    context,
                    '外观',
                    (ctx) => Column(
                      children: [
                        for (final choice in modes.entries)
                          RowLink(
                            choice.key == prefs.theme
                                ? FIcons.check
                                : FIcons.circle,
                            choice.value,
                            () => Navigator.pop(ctx, choice.key),
                          ),
                      ],
                    ),
                  );
                  if (mode != null) {
                    prefs.theme = mode;
                    await app.savePrefs();
                  }
                }, detail: modes[prefs.theme]),
              ],
            ),
            const SizedBox(height: 16),
            const Caption('创作工具'),
            Panel(
              children: [
                RowLink(
                  FIcons.bookOpen,
                  '世界书',
                  () => open(context, WorldBook(app)),
                  detail: '匹配关键词时加入设定',
                ),
                RowLink(
                  FIcons.zap,
                  '快捷回复',
                  () => open(context, Snippets(app)),
                  detail: '在输入框旁的加号中使用',
                ),
                RowLink(
                  FIcons.slidersHorizontal,
                  '生成设置',
                  () => open(context, Generation(app)),
                  detail: '系统提示词、温度与输出长度',
                ),
              ],
            ),
            const SizedBox(height: 22),
            Panel(
              children: [
                RowLink(
                  FIcons.info,
                  '关于 SillyTavern APP',
                  () => showLicensePage(
                    context: context,
                    applicationName: 'SillyTavern APP',
                    applicationVersion: '3.0.0',
                  ),
                  detail: '独立开发的移动客户端 · 开源许可',
                ),
              ],
            ),
            const Caption('角色和聊天仅存于当前设备，卸载前请导出。打开自动摘要会产生额外模型请求。'),
          ],
        ),
      );
    },
  );
}

class Generation extends StatefulWidget {
  const Generation(this.app, {super.key});
  final Tavern app;
  @override
  State<Generation> createState() => _GenerationState();
}

class _GenerationState extends State<Generation> {
  late final prefs = widget.app.prefs;
  late final prompt = TextEditingController(text: prefs.prompt);
  late final temp = TextEditingController(text: prefs.temperature?.toString());
  late final length = TextEditingController(text: prefs.maxTokens?.toString());
  late final contextWindow = TextEditingController(
    text: prefs.contextTokens.toString(),
  );
  late final protocolCtrl = TextEditingController(text: prefs.protocolOverride);
  late final anchorCtrl = TextEditingController(text: prefs.anchorOverride);
  late final prefillCtrl = TextEditingController(text: prefs.prefillOverride);
  late bool autoRecover = prefs.autoRecover;
  @override
  void dispose() {
    prompt.dispose();
    temp.dispose();
    length.dispose();
    contextWindow.dispose();
    protocolCtrl.dispose();
    anchorCtrl.dispose();
    prefillCtrl.dispose();
    super.dispose();
  }

  Future<void> save() async {
    final value = double.tryParse(temp.text);
    final max = int.tryParse(length.text);
    final window = int.tryParse(contextWindow.text);
    if (temp.text.trim().isNotEmpty &&
            (value == null ||
                !value.isFinite ||
                value < 0 ||
                value >
                    (prefs.connection.protocol == Protocol.anthropic
                        ? 1
                        : 2)) ||
        length.text.trim().isNotEmpty && (max == null || max < 1) ||
        (window == null || window < 1024 || window > 131072)) {
      throw const ServiceError('请检查温度范围、输出长度和上下文窗口');
    }
    prefs
      ..customParams = true
      ..prompt = prompt.text.trim()
      ..protocolOverride = protocolCtrl.text.trim()
      ..anchorOverride = anchorCtrl.text.trim()
      ..prefillOverride = prefillCtrl.text.trim().isEmpty
          ? ''
          : prefillCtrl.text
      ..temperature = value
      ..maxTokens = max
      ..contextTokens = window
      ..autoRecover = autoRecover;
    await widget.app.savePrefs();
  }

  @override
  Widget build(BuildContext context) => PageShell(
    '生成设置',
    ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Field(
          prompt,
          '对所有角色生效，可使用 {{char}} 和 {{user}}',
          title: '系统提示词',
          lines: 8,
        ),
        const SizedBox(height: 22),
        Field(
          temp,
          prefs.connection.protocol == Protocol.anthropic ? '0 到 1' : '0 到 2',
          title: '温度',
          keyboard: const TextInputType.numberWithOptions(decimal: true),
        ),
        const Caption('数值越低，措辞通常越稳定。默认 0.85。'),
        const SizedBox(height: 12),
        Field(
          length,
          '填写正整数',
          title: '最多生成的 Token 数',
          keyboard: TextInputType.number,
        ),
        const Caption('默认 500。留空沿用服务商默认值（Anthropic 默认 4096）。'),
        const SizedBox(height: 12),
        Field(
          contextWindow,
          '1024 到 131072',
          title: '上下文窗口上限（Token）',
          keyboard: TextInputType.number,
        ),
        const Caption('默认 32768（支持超长上下文与批量阶梯截断，最大化命中缓存）。'),
        const SizedBox(height: 12),
        RowLink(
          FIcons.zap,
          '异常回复自动重试',
          () => setState(() => autoRecover = !autoRecover),
          detail: '回复开头命中模板化拒答时，自动用开头预填重试一次',
          end: FSwitch(
            value: autoRecover,
            semanticsLabel: '异常回复自动重试',
            onChange: (v) => setState(() => autoRecover = v),
          ),
        ),
        const SizedBox(height: 18),
        const Divider(),
        const SizedBox(height: 14),
        const Caption('叙事协议与预填高级自定义（留空则使用内置默认，可随时恢复）'),
        const SizedBox(height: 8),
        Field(protocolCtrl, baseProtocol, title: '顶部基础协议（静态缓存区）', lines: 6),
        const SizedBox(height: 14),
        Field(anchorCtrl, tailAnchor, title: '尾部叙事锚点（每轮跟在最后）', lines: 3),
        const SizedBox(height: 14),
        Field(prefillCtrl, prefillTemplate, title: '开头预填模板（prefix）', lines: 3),
        const Caption('提示：支持 {{char}} 和 {{user}}。末尾的换行与引号会原样保留。'),
        const SizedBox(height: 8),
        RowLink(FIcons.refreshCw, '恢复默认叙事模板', () {
          setState(() {
            protocolCtrl.clear();
            anchorCtrl.clear();
            prefillCtrl.clear();
          });
        }, detail: '清空上述三项自定义并回到内置精简版'),
      ],
    ),
    footer: Primary(
      '保存设置',
      save,
      success: '已保存',
      onDone: () => Navigator.pop(context),
    ),
  );
}

class Identities extends StatelessWidget {
  const Identities(this.app, {super.key, this.story});
  final Tavern app;
  final Story? story;
  Future<void> edit(BuildContext context, [Persona? person]) async {
    final name = await ask(
      context,
      '身份名称',
      value: person?.name ?? '',
      hint: '希望角色怎么称呼你？',
      lines: 1,
    );
    if (name == null || !context.mounted) return;
    final text = await ask(
      context,
      '身份设定',
      value: person?.description ?? '',
      hint: '背景、与你有关的设定（可选）',
      allowEmpty: true,
    );
    if (text == null) return;
    final value = Persona(person?.id ?? newId(), name, text);
    final people = app.prefs.people;
    if (person == null) {
      people.add(value);
    } else {
      people[people.indexOf(person)] = value;
    }
    await app.savePrefs();
    if (context.mounted && person == null) await choose(context, value);
  }

  Future<void> choose(BuildContext context, Persona p) async {
    final s = story;
    if (s == null) {
      app.prefs.personaId = p.id;
      await app.savePrefs();
    } else {
      app.cancel(s);
      s.personaId = p.id;
      await app.save(s, changed: false);
      if (context.mounted) Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: app,
    builder: (context, _) => PageShell(
      story == null ? '我的身份' : '切换身份',
      ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Caption(
            story == null ? '点选新会话默认使用的身份。已有会话保持原来的选择。' : '只改变此后发言的身份，历史消息保留。',
          ),
          for (final p in [app.prefs.persona(''), ...app.prefs.people])
            RowLink(
              (story?.personaId ?? app.prefs.personaId) == p.id
                  ? FIcons.circleCheck
                  : FIcons.circle,
              p.name,
              () => choose(context, p),
              detail: p.description,
              end: p.id.isEmpty
                  ? const SizedBox.shrink()
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Glyph(FIcons.squarePen, '编辑身份', () => edit(context, p)),
                        Glyph(FIcons.trash2, '删除身份', () async {
                          if (app.stories.values.any(
                            (s) => s.personaId == p.id,
                          )) {
                            toast(context, '请先切换使用这个身份的会话');
                            return;
                          }
                          if (await confirm(context, '删除这个身份？', p.name)) {
                            if (app.prefs.personaId == p.id) {
                              app.prefs.personaId = '';
                            }
                            app.prefs.people.remove(p);
                            await app.savePrefs();
                          }
                        }),
                      ],
                    ),
            ),
        ],
      ),
      footer: Primary('添加身份', () => edit(context), icon: FIcons.plus),
    ),
  );
}

class Snippets extends StatelessWidget {
  const Snippets(this.app, {super.key, this.story});
  final Tavern app;
  final Story? story;
  List<String> get items => story?.facts ?? app.prefs.shortcuts;
  Future<void> save() =>
      story == null ? app.savePrefs() : app.save(story!, changed: false);
  Future<void> edit(BuildContext context, [int? i]) async {
    final text = await ask(
      context,
      story == null ? '快捷回复' : '固定记忆',
      value: i == null ? '' : items[i],
      lines: 6,
    );
    if (text == null) return;
    if (i == null) {
      items.add(text);
    } else {
      items[i] = text;
    }
    await save();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: app,
    builder: (context, _) => PageShell(
      story == null ? '快捷回复' : '记忆与作者注记',
      ListView(
        padding: const EdgeInsets.all(20),
        children: [
          if (story case final s?) ...[
            RowLink(
              FIcons.notebookPen,
              '作者注记',
              () async {
                final text = await ask(
                  context,
                  '作者注记',
                  value: s.note,
                  allowEmpty: true,
                  hint: '本段场景的节奏、视角或语气',
                );
                if (text != null) {
                  s.note = text;
                  await save();
                }
              },
              detail: s.note.isEmpty ? '跟在聊天记录之后，影响下一次回复' : s.note,
            ),
            RowLink(
              FIcons.history,
              '自动摘要',
              () {
                app.cancel(s);
                s.autoMemo = !s.autoMemo;
                save();
              },
              detail: '每积累 6 条较早的消息时单独请求模型，保留最近 6 条原文。会额外计费。',
              end: FSwitch(
                value: s.autoMemo,
                semanticsLabel: '自动摘要',
                onChange: (v) async {
                  app.cancel(s);
                  s.autoMemo = v;
                  await save();
                },
              ),
            ),
            RowLink(
              FIcons.notebookText,
              '前文摘要',
              () async {
                final text = await ask(
                  context,
                  '前文摘要',
                  value: s.memo,
                  allowEmpty: true,
                  hint: '清空可恢复使用近期原文',
                  lines: 10,
                );
                if (text != null) {
                  app.cancel(s);
                  if (text.isEmpty) {
                    s.resetMemo();
                  } else {
                    s.memo = text;
                  }
                  await save();
                }
              },
              detail: s.memo.isEmpty ? '尚无摘要，可手动填写' : s.memo,
            ),
            const Divider(),
            const SizedBox(height: 14),
            const Caption('固定记忆仅在这段会话中使用，每次生成都会带上。'),
          ] else
            const Caption('点击条目编辑。聊天时先填入输入框，确认后再发送。'),
          for (final (i, value) in items.indexed)
            RowLink(
              FIcons.notebookText,
              value,
              () => edit(context, i),
              end: Glyph(FIcons.trash2, '删除条目', () async {
                if (await confirm(context, '删除这条内容？', value)) {
                  items.removeAt(i);
                  await save();
                }
              }),
            ),
        ],
      ),
      footer: Primary(
        story == null ? '添加快捷回复' : '添加固定记忆',
        () => edit(context),
        icon: FIcons.plus,
      ),
    ),
  );
}

class WorldBook extends StatelessWidget {
  const WorldBook(this.app, {super.key});
  final Tavern app;
  List<Json> get entries => app.prefs.lore;
  String keys(Json item) => strings(item['keys'] ?? item['key']).join('、');
  Future<void> edit(BuildContext context, [Json? item]) async {
    final words = await ask(
      context,
      '触发关键词',
      value: item == null ? '' : keys(item),
      hint: '用逗号分隔，留空则始终加入',
      lines: 2,
      allowEmpty: true,
    );
    if (words == null || !context.mounted) return;
    final text = await ask(
      context,
      '世界书内容',
      value: str(item?['content']),
      hint: '触发时提供给模型的背景资料',
      lines: 8,
    );
    if (text == null) return;
    final list = words
        .split(RegExp('[，,、]'))
        .map((k) => k.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    final value = {
      ...?item,
      'keys': list,
      'constant': list.isEmpty,
      'content': text,
    };
    if (item == null) {
      entries.add(value);
    } else {
      entries[entries.indexOf(item)] = value;
    }
    await app.savePrefs();
  }

  Future<void> import(BuildContext context) async {
    try {
      final text = await readTextFile(context, '导入世界书 JSON');
      if (text == null) return;
      final list = Cards.world(
        jsonDecode(text),
      ).where((e) => str(e['content']).isNotEmpty).toList();
      if (list.isEmpty) throw const FormatException();
      entries.addAll(list);
      await app.savePrefs();
      if (context.mounted) toast(context, '已导入 ${list.length} 个条目');
    } catch (_) {
      if (context.mounted) toast(context, '无法导入，请检查世界书 JSON');
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: app,
    builder: (context, _) => PageShell(
      '世界书',
      ListView.builder(
        padding: const EdgeInsets.all(18),
        itemCount: entries.length + 1,
        itemBuilder: (context, i) {
          if (i == 0) {
            return const Caption(
              '这里的条目对全部会话生效。最近 6 条消息出现关键词时加入内容，角色卡内置的世界书仅用于该角色。',
            );
          }
          final e = entries[i - 1];
          final off = e['enabled'] == false || e['disable'] == true;
          return RowLink(
            FIcons.book,
            e['constant'] == true ? '始终加入' : keys(e),
            () => edit(context, e),
            detail: str(e['content']),
            end: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Glyph(
                  off ? FIcons.toggleLeft : FIcons.toggleRight,
                  off ? '启用' : '停用',
                  () {
                    e['enabled'] = off;
                    e['disable'] = !off;
                    app.savePrefs();
                  },
                ),
                Glyph(FIcons.trash2, '删除条目', () async {
                  if (await confirm(context, '删除世界书条目？', str(e['content']))) {
                    entries.remove(e);
                    await app.savePrefs();
                  }
                }),
              ],
            ),
          );
        },
      ),
      actions: [Glyph(FIcons.download, '导入世界书', () => import(context))],
      footer: Primary('新建条目', () => edit(context), icon: FIcons.plus),
    ),
  );
}
