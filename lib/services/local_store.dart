import 'dart:convert';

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

  Future<void> clearDrafts(String user) async {
    final prefs = await SharedPreferences.getInstance();
    for (final key in prefs.getKeys().where(
      (k) => k.startsWith(prefix(user)),
    )) {
      await prefs.remove(key);
    }
  }
}
