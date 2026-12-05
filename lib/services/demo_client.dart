import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

// Только для --dart-define=DEMO=true. Используем тот же разбор HTTP-ответов.
http.Client demoClient() {
  final channels = ['general@channel', 'study@channel'];
  int next = DateTime.now().millisecondsSinceEpoch;
  final lastDemoArrival = <String, DateTime>{};
  final history = {
    for (final c in channels)
      c: List.generate(
        45,
        (i) => {
          'id': i + 1,
          'from': 'demo',
          'to': c,
          'time': 1700000000000 + i * 60000,
          'data': i == 44
              ? {
                  'Image': {'link': 'sample.png'},
                }
              : {
                  'Text': {'text': '${i + 1} · $c'},
                },
        },
      ),
  };
  final failed = <String>{};
  return MockClient((req) async {
    await Future<void>.delayed(const Duration(milliseconds: 450));
    final path = req.url.pathSegments;
    http.Response json(Object o) => http.Response.bytes(
      utf8.encode(jsonEncode(o)),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
    switch (path.first) {
      case 'login':
        final data = jsonDecode(req.body);
        return data['pwd'] == 'demo' &&
                ['demo', 'student'].contains(data['name'])
            ? http.Response('demo-session', 200)
            : http.Response('', 401);
      case 'channels':
        return json(channels);
      case 'channel':
        final cursor = int.parse(req.url.queryParameters['lastKnownId']!);
        final reverse = req.url.queryParameters["reverse"] == "true";
        final rows = history[path.last]!;
        final now = DateTime.now();
        final last = lastDemoArrival.putIfAbsent(path.last, () => now);
        if (!reverse && now.difference(last) >= const Duration(seconds: 25)) {
          lastDemoArrival[path.last] = now;
          rows.add({
            'id': ++next,
            'from': 'student-demo',
            'to': path.last,
            'time': now.millisecondsSinceEpoch,
            'data': {
              'Text': {
                'text':
                    '${path.last} · ${now.hour}:${now.minute.toString().padLeft(2, '0')}',
              },
            },
          });
        }
        return json(
          (reverse ? rows.reversed : rows)
              .where(
                (m) => reverse
                    ? (m['id'] as int) < cursor
                    : (m['id'] as int) > cursor,
              )
              .take(int.parse(req.url.queryParameters['limit']!))
              .toList(),
        );
      case 'messages':
        final m = jsonDecode(req.body) as Map<String, dynamic>;
        final text = m['data']['Text']['text'] as String;
        if (text == '401' && failed.add('${m['from']}:${m['to']}:401')) {
          return http.Response('', 401);
        }
        if (text == 'timeout' && failed.add('${m['to']}:$text')) {
          throw http.ClientException('timeout');
        }
        final id = ++next;
        history[m['to']]!.add({
          ...m,
          'id': id,
          'time': DateTime.now().millisecondsSinceEpoch,
        });
        return json(id);
      case 'thumb':
      case 'img':
        final data = await rootBundle.load('assets/sample.png');
        return http.Response.bytes(data.buffer.asUint8List(), 200);
      case 'logout':
        return http.Response('', 200);
      default:
        return http.Response('', 404);
    }
  });
}
