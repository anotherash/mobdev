import 'dart:convert';

import '../models/chat_message.dart';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

class LocalStore {
  static const mode = bool.fromEnvironment('DEMO') ? 'demo' : 'live';
  final secure = const FlutterSecureStorage();
  Future<void> saveSession(String name, String token) =>
      secure.write(key: '$mode/session', value: jsonEncode([name, token]));
  Future<(String, String)?> readSession() async {
    final raw = await secure.read(key: '$mode/session');
    if (raw == null) return null;
    final pair = jsonDecode(raw) as List;
    return (pair.first as String, pair.last as String);
  }

  Future<void> clearSession() => secure.delete(key: '$mode/session');
  String prefix(String user) => '$mode/draft/${Uri.encodeComponent(user)}/';
  Future<Map<String, String>> drafts(String user) async {
    final prefs = await SharedPreferences.getInstance();
    return {
      for (final key in prefs.getKeys().where(
        (k) => k.startsWith(prefix(user)),
      ))
        key.substring(prefix(user).length): prefs.getString(key) ?? '',
    };
  }

  Future<void> saveDraft(String user, String channel, String text) async {
    final prefs = await SharedPreferences.getInstance();
    final key = prefix(user) + channel;
    if (text.isEmpty) {
      await prefs.remove(key);
    } else {
      await prefs.setString(key, text);
    }
  }

  String channelKey(String user) =>
      '$mode/channels/${Uri.encodeComponent(user)}';
  Future<List<String>?> readChannels(String user) async =>
      (await SharedPreferences.getInstance()).getStringList(channelKey(user));
  Future<void> writeChannels(String user, List<String> list) async {
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setStringList(channelKey(user), list)) {
      throw StateError('Channel cache write failed');
    }
  }

  Future<void> clearChannels(String user) async {
    await (await SharedPreferences.getInstance()).remove(channelKey(user));
  }

  String _cachePrefix(String user, String kind) =>
      '$mode/$kind/${Uri.encodeComponent(user)}/';
  Future<(List<ChatMessage>, bool)?> history(
    String user,
    String channel,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_cachePrefix(user, 'history') + channel);
    if (raw == null) return null;
    final page = jsonDecode(raw) as Map;
    return (
      (page['rows'] as List).map((m) => ChatMessage.fromJson(m)).toList(),
      page['more'] as bool,
    );
  }

  Future<void> saveHistory(
    String user,
    String channel,
    List<ChatMessage> newest,
    bool more,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final prefix = _cachePrefix(user, 'history'), key = prefix + channel;
    final confirmed = newest
        .where((m) => m.status == MessageStatus.sent)
        .take(201)
        .toList();
    final value = jsonEncode({
      'saved': DateTime.now().microsecondsSinceEpoch,
      'more': more || confirmed.length > 200,
      'rows': confirmed.take(200).map((m) => m.toJson()).toList(),
    });
    if (!await prefs.setString(key, value)) throw StateError('history');
    final keys = prefs.getKeys().where((k) => k.startsWith(prefix)).toList();
    if (keys.length > 12) {
      keys.sort(
        (a, b) => (jsonDecode(prefs.getString(a)!)['saved'] as int).compareTo(
          jsonDecode(prefs.getString(b)!)['saved'] as int,
        ),
      );
      for (final k in keys.take(keys.length - 12)) {
        await prefs.remove(k);
      }
    }
  }

  Future<List<int>?> thumbnail(String user, String path) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_cachePrefix(user, 'thumb') + path);
    return raw == null
        ? null
        : base64Decode(raw.substring(raw.indexOf(':') + 1));
  }

  Future<void> saveThumbnail(String user, String path, List<int> bytes) async {
    const budget = 1024 * 1024;
    final prefix = _cachePrefix(user, 'thumb'), key = prefix + path;
    final value =
        '${DateTime.now().microsecondsSinceEpoch}:${base64Encode(bytes)}';
    if (value.length > budget) return;
    final prefs = await SharedPreferences.getInstance();
    final keys =
        prefs.getKeys().where((k) => k.startsWith(prefix) && k != key).toList()
          ..sort(
            (a, b) => prefs
                .getString(a)!
                .substring(0, 16)
                .compareTo(prefs.getString(b)!.substring(0, 16)),
          );
    var size = keys.fold(
      value.length,
      (n, k) => n + prefs.getString(k)!.length,
    );
    for (final k in keys) {
      if (size <= budget) break;
      size -= prefs.getString(k)!.length;
      await prefs.remove(k);
    }
    await prefs.setString(key, value);
  }

  Future<List<ChatMessage>> outbox(String user) async {
    final prefs = await SharedPreferences.getInstance();
    final prefix = _cachePrefix(user, 'outbox');
    return [
      for (final key in prefs.getKeys().where((k) => k.startsWith(prefix)))
        for (final row in jsonDecode(prefs.getString(key)!) as List)
          ChatMessage.fromJson(row).copyWith(
            status: row['state'] == 'queued'
                ? MessageStatus.queued
                : MessageStatus.failed,
            uncertain: row['state'] != 'queued',
          ),
    ];
  }

  Future<void> saveOutbox(
    String user,
    String channel,
    List<ChatMessage> rows,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final key = _cachePrefix(user, 'outbox') + channel;
    final ok = rows.isEmpty
        ? await prefs.remove(key)
        : await prefs.setString(
            key,
            jsonEncode([
              for (final m in rows) {...m.toJson(), 'state': m.status.name},
            ]),
          );
    if (!ok) throw StateError('outbox');
  }

  Future<void> clearMediaHistory(String user) async {
    final prefs = await SharedPreferences.getInstance();
    for (final k in prefs.getKeys().where(
      (k) =>
          k.startsWith(_cachePrefix(user, 'outbox')) ||
          k.startsWith(_cachePrefix(user, 'read')) ||
          k.startsWith(_cachePrefix(user, 'history')) ||
          k.startsWith(_cachePrefix(user, 'thumb')),
    )) {
      await prefs.remove(k);
    }
  }

  Future<Map<String, (int, int)>> readMarks(String user) async {
    final prefs = await SharedPreferences.getInstance(),
        prefix = _cachePrefix(user, 'read');
    final result = <String, (int, int)>{};
    for (final key in prefs.getKeys().where((k) => k.startsWith(prefix))) {
      final pair = prefs.getStringList(key)!;
      result[key.substring(prefix.length)] = (
        int.parse(pair.first),
        int.parse(pair.last),
      );
    }
    return result;
  }

  Future<void> saveMark(
    String user,
    String channel,
    int cursor,
    int unread,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_cachePrefix(user, 'read') + channel, [
      '$cursor',
      '$unread',
    ]);
  }

  String alertsKey(String user) => '$mode/alerts/${Uri.encodeComponent(user)}';
  Future<List<String>> alerts(String user) async =>
      (await SharedPreferences.getInstance()).getStringList(alertsKey(user)) ??
      [];
  Future<void> saveAlerts(String user, bool enabled, Set<String> muted) async {
    await (await SharedPreferences.getInstance()).setStringList(
      alertsKey(user),
      [enabled.toString(), ...muted],
    );
  }

  Future<void> clearAlerts(String user) async {
    await (await SharedPreferences.getInstance()).remove(alertsKey(user));
  }

  Future<void> clearDrafts(String user) async {
    final prefs = await SharedPreferences.getInstance();
    for (final key in prefs.getKeys().where(
      (k) => k.startsWith(prefix(user)),
    )) {
      await prefs.remove(key);
    }
  }
}
