import 'dart:convert';
import 'package:uuid/uuid.dart';

typedef Json = Map<String, dynamic>;
String newId() => const Uuid().v4();
int timestamp() => DateTime.now().millisecondsSinceEpoch;
String str(dynamic value) => value is String ? value.trim() : '';
List<String> strings(dynamic values) =>
    values is List ? values.map(str).where((s) => s.isNotEmpty).toList() : [];
List<Json> records(dynamic values) =>
    values is List ? values.whereType<Json>().toList() : [];
Json object(dynamic value) => value is Json ? value : {};

class Role {
  Role(this.id, this.fields, {this.hasImage = false});
  final String id;
  final Json fields;
  final bool hasImage;
  String get name => str(fields['name']);
  String get description => str(fields['description']);
  List<String> get tags => strings(fields['tags']);
  List<String> get openings => {
    str(fields['first_mes']),
    ...strings(fields['alternate_greetings']),
  }.where((s) => s.isNotEmpty).toList();
  String render(String text, String user) => text
      .replaceAll(RegExp(r'\{\{char\}\}', caseSensitive: false), name)
      .replaceAll(RegExp(r'\{\{user\}\}', caseSensitive: false), user);
  Json toJson() => {'id': id, 'fields': fields, 'image': hasImage};
  factory Role.load(Json row) =>
      Role(row['id'], row['fields'], hasImage: row['image'] == true);
}

class Persona {
  Persona(this.id, this.name, this.description);
  final String id, name, description;
  Json toJson() => {'id': id, 'name': name, 'description': description};
  factory Persona.load(Json row) =>
      Persona(row['id'], row['name'], row['description']);
}

class Choice {
  Choice(this.text, this.speaker, this.name);
  final String text, speaker, name;
  Json toJson() => {'text': text, 'role': speaker, 'name': name};
  factory Choice.load(Json row) =>
      Choice(row['text'], row['role'], row['name']);
}

/// One place in the transcript. Only current enters the next model request.
class Turn {
  Turn(
    this.choices, {
    this.selected = 0,
    this.user = false,
    int? time,
    String? key,
  }) : time = time ?? timestamp(),
       key = key ?? newId();
  final String key;
  final int time;
  final bool user;
  final List<Choice> choices;
  int selected;
  Choice get current => choices[selected];
  Json toJson() => {
    'id': key,
    'time': time,
    'user': user,
    'choices': choices,
    'selected': selected,
  };
  factory Turn.load(Json row) {
    final choices = records(row['choices']).map(Choice.load).toList();
    if (choices.isEmpty) throw const FormatException('消息缺少正文');
    return Turn(
      choices,
      key: row['id'],
      time: row['time'],
      user: row['user'] == true,
      selected: ((row['selected'] as int?) ?? 0).clamp(0, choices.length - 1),
    );
  }
}

class Story {
  Story(this.id, this.members, this.title, this.personaId, {int? updated})
    : updated = updated ?? timestamp();
  final String id;
  final List<String> members;
  String title, personaId;
  int updated;
  bool pinned = false;
  String note = '', memo = '', draft = '';
  bool autoMemo = false;
  int summarized = 0;
  int windowStart = 0;
  final turns = <Turn>[];
  final muted = <String>{};
  final facts = <String>[];
  bool get group => members.length > 1;
  void resetMemo() {
    memo = '';
    summarized = 0;
    windowStart = 0;
  }

  void invalidateFrom(int index) {
    if (index < summarized) resetMemo();
    if (index < windowStart) {
      windowStart = index.clamp(summarized, turns.length);
    }
  }

  Json toJson() => {
    'id': id,
    'members': members,
    'title': title,
    'persona': personaId,
    'updated': updated,
    'pinned': pinned,
    'note': note,
    'memo': memo,
    'autoMemo': autoMemo,
    'summarized': summarized,
    'windowStart': windowStart,
    'turns': turns,
    'muted': muted.toList(),
    'facts': facts,
    'draft': draft,
  };
  factory Story.load(Json row) {
    final story = Story(
      row['id'],
      strings(row['members']),
      row['title'],
      row['persona'],
      updated: row['updated'],
    );
    story.pinned = row['pinned'] == true;
    story.note = str(row['note']);
    story.memo = str(row['memo']);
    story.autoMemo = row['autoMemo'] == true;
    story.draft = row['draft'] as String? ?? '';
    story.turns.addAll(records(row['turns']).map(Turn.load));
    story.summarized = ((row['summarized'] as int?) ?? 0).clamp(
      0,
      story.turns.length,
    );
    story.windowStart = ((row['windowStart'] as int?) ?? story.summarized)
        .clamp(story.summarized, story.turns.length);
    story.muted.addAll(strings(row['muted']).where(story.members.contains));
    story.facts.addAll(strings(row['facts']));
    return story;
  }

  Story branch(int index) {
    final fork = Story(newId(), [...members], '$title · 分支', personaId)
      ..note = note
      ..autoMemo = autoMemo
      ..muted.addAll(muted)
      ..turns.addAll(
        turns
            .take(index + 1)
            .map(
              (turn) => Turn(
                [...turn.choices],
                selected: turn.selected,
                user: turn.user,
                time: turn.time,
              ),
            ),
      );
    if (memo.isNotEmpty && summarized <= index + 1) {
      fork.memo = memo;
      fork.summarized = summarized;
    }
    fork.windowStart = windowStart.clamp(fork.summarized, fork.turns.length);
    fork.facts.addAll(facts);
    return fork;
  }
}

enum Protocol { openai, anthropic }

class Connection {
  const Connection({
    this.base = 'https://api.deepseek.com',
    this.model = '',
    this.protocol = Protocol.openai,
  });
  final String base, model;
  final Protocol protocol;

  Uri endpoint({bool models = false}) {
    final uri = Uri.tryParse(base.trim());
    if (uri == null ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        (uri.scheme != 'https' &&
            !(uri.scheme == 'http' &&
                const ['localhost', '127.0.0.1', '::1'].contains(uri.host)))) {
      throw const FormatException('请填写完整的 HTTPS 接口地址');
    }
    var path = uri.path
        .replaceFirst(RegExp(r'/+$'), '')
        .replaceFirst(RegExp(r'/(chat/completions|messages|models)$'), '');
    if (path.isEmpty) path = '/v1';
    return uri.replace(
      path:
          '$path/${models
              ? 'models'
              : protocol == Protocol.anthropic
              ? 'messages'
              : 'chat/completions'}',
    );
  }

  String get scope => '${protocol.name}|${endpoint()}';
  Json toJson() => {'base': base, 'model': model, 'protocol': protocol.name};
  factory Connection.load(Json row) => Connection(
    base: row['base'] ?? 'https://api.deepseek.com',
    model: str(row['model']),
    protocol: row['protocol'] == 'anthropic'
        ? Protocol.anthropic
        : Protocol.openai,
  );
}

class Preferences {
  static const defaultTemperature = 0.85;
  static const defaultMaxTokens = 500;
  static const defaultContextTokens = 32768;

  Connection connection = const Connection();
  String theme = 'system', personaId = '', prompt = '';
  String protocolOverride = '';
  String anchorOverride = '';
  String prefillOverride = '';
  bool adult = false;
  bool customParams = false;
  bool autoRecover = true;
  double? temperature = defaultTemperature;
  int? maxTokens = defaultMaxTokens;
  int contextTokens = defaultContextTokens;
  final people = <Persona>[];
  final lore = <Json>[];
  final shortcuts = <String>[];
  Persona persona(String id) =>
      people.where((p) => p.id == id).firstOrNull ?? Persona('', '我', '');
  Json toJson() => {
    'connection': connection,
    'theme': theme,
    'persona': personaId,
    'prompt': prompt,
    'protocolOverride': protocolOverride,
    'anchorOverride': anchorOverride,
    'prefillOverride': prefillOverride,
    'adult': adult,
    'customParams': customParams,
    'autoRecover': autoRecover,
    'temperature': temperature,
    'maxTokens': maxTokens,
    'contextTokens': contextTokens,
    'people': people,
    'lore': lore,
    'shortcuts': shortcuts,
  };
  factory Preferences.load(Json row) {
    final p = Preferences();
    final custom = row['customParams'] == true;
    p.connection = Connection.load(object(row['connection']));
    p.theme = row['theme'] ?? 'system';
    p.personaId = str(row['persona']);
    p.prompt = str(row['prompt']);
    p.protocolOverride = row['protocolOverride'] is String
        ? row['protocolOverride'] as String
        : '';
    p.anchorOverride = row['anchorOverride'] is String
        ? row['anchorOverride'] as String
        : '';
    p.prefillOverride = row['prefillOverride'] is String
        ? row['prefillOverride'] as String
        : '';
    p.adult = row['adult'] == true;
    p.customParams = custom;
    p.autoRecover = row['autoRecover'] != false;
    p.temperature =
        (row['temperature'] as num?)?.toDouble() ??
        (custom ? null : defaultTemperature);
    p.maxTokens =
        (row['maxTokens'] as num?)?.toInt() ??
        (custom ? null : defaultMaxTokens);
    final rawContext = (row['contextTokens'] as num?)?.toInt();
    p.contextTokens =
        (rawContext == null || (!custom && rawContext == 6144)
                ? defaultContextTokens
                : rawContext)
            .clamp(1024, 131072);
    p.people.addAll(records(row['people']).map(Persona.load));
    p.lore.addAll(records(row['lore']));
    p.shortcuts.addAll(strings(row['shortcuts']));
    return p;
  }
  Preferences();
}

String encode(Object value) => jsonEncode(value);
