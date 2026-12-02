import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/chat_message.dart';

class ApiException implements Exception {
  ApiException(this.status, this.message);
  final int status;
  final String message;
}

class ApiService {
  ApiService({http.Client? client}) : _client = client ?? http.Client();
  final http.Client _client;
  static const base = 'https://faerytea.name';
  Future<dynamic> _request(
    String method,
    String path, {
    String? token,
    Object? body,
    Map<String, String>? query,
  }) async {
    try {
      final uri = Uri.parse('$base$path').replace(queryParameters: query);
      final response =
          await (method == 'GET'
                  ? _client.get(uri, headers: _headers(token))
                  : _client.post(
                      uri,
                      headers: {
                        ..._headers(token),
                        'Content-Type': 'application/json',
                      },
                      body: jsonEncode(body),
                    ))
              .timeout(const Duration(seconds: 20));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw ApiException(response.statusCode, "http");
      }
      if (response.body.isEmpty) return null;
      try {
        return jsonDecode(utf8.decode(response.bodyBytes));
      } catch (_) {
        return response.body;
      }
    } on ApiException {
      rethrow;
    } catch (e) {
      throw ApiException(0, 'network');
    }
  }

  Map<String, String> _headers(String? token) => {'X-Auth-Token': ?token};
  Future<String> login(String name, String password) async {
    final r = await _request(
      'POST',
      '/login',
      body: {'name': name, 'pwd': password},
    );
    if (r is Map) return '${r['token'] ?? r['Token'] ?? ''}';
    return '$r'.replaceAll('"', '');
  }

  Future<List<String>> channels() async {
    final r = await _request('GET', '/channels');
    return (r as List).map((e) => '$e').toList();
  }

  Future<List<ChatMessage>> messages(
    String channel, {
    int limit = 20,
    int lastKnownId = 0,
    bool reverse = false,
    String? token,
  }) async {
    final path = channel == '1@channel'
        ? '/1ch'
        : '/channel/${Uri.encodeComponent(channel)}';
    final r = await _request(
      'GET',
      path,
      token: token,
      query: {
        'limit': '$limit',
        'lastKnownId': '$lastKnownId',
        'reverse': '$reverse',
      },
    );
    return (r as List)
        .map(
          (row) => ChatMessage.fromJson(
            row as Map<String, dynamic>,
            defaultChannel: channel,
          ),
        )
        .toList();
  }

  Future<String> sendText(
    String token,
    String from,
    String to,
    String text,
  ) async {
    final r = await _request(
      'POST',
      '/messages',
      token: token,
      body: {
        'from': from,
        'to': to,
        'data': {
          'Text': {'text': text},
        },
      },
    );
    return r is Map ? '${r['id'] ?? r['ID'] ?? ''}' : '$r'.replaceAll('"', '');
  }

  Future<List<int>> image(String path, {bool thumb = false}) async {
    final r = await _client
        .get(
          Uri.parse(
            '$base/${thumb ? 'thumb' : 'img'}/${path.replaceFirst(RegExp(r'^/'), '')}',
          ),
        )
        .timeout(const Duration(seconds: 25));
    if (r.statusCode != 200) throw ApiException(r.statusCode, 'image');
    return r.bodyBytes;
  }

  Future<void> logout(String token) async {
    await _request('POST', '/logout', token: token, body: {});
  }
}
