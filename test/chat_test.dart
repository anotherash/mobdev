import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:channel_chat/providers/chat_provider.dart';
import 'package:channel_chat/services/local_store.dart';
import 'package:channel_chat/services/api_service.dart';
import 'package:channel_chat/models/chat_message.dart';

class MemorySession extends LocalStore {
  int clears = 0;
  @override
  Future<void> clearSession() async {
    clears++;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test('Повтор обновляет строку, новый черновик переживает подтверждение и перезапуск', () async {
    final reply = Completer<http.Response>();
    int posts = 0;
    final api = ApiService(
      client: MockClient((req) async {
        if (req.url.path == '/messages') {
          posts++;
          return posts == 1 ? http.Response('', 503) : reply.future;
        }
        if (req.url.path == '/channels') return http.Response('["A","B"]', 200);
        return http.Response(
          posts > 1
              ? '[{"id":42,"from":"u","data":{"Text":{"text":"first"}}}]'
              : '[]',
          200,
        );
      }),
    );
    final store = MemorySession();
    final p = ChatProvider(api, store)..foreground = true;
    await p.enter('u', 'key');
    p.select('A');
    await Future<void>.delayed(Duration.zero);
    p.edit('A', 'first');
    await p.send('A');
    final h = p.histories['A']!;
    final failed = h.entries.values.single;
    expect(failed.status, MessageStatus.failed);
    final sending = p.send('A', retry: failed);
    await p.send('A', retry: failed);
    p.edit('A', 'second');
    p.select('B');
    p.edit('B', 'third');
    reply.complete(http.Response('42', 200));
    await sending;
    await p.load('A');
    expect(posts, 2);
    expect(h.entries.keys, ['42']);
    await p.writes;
    final next = ChatProvider(api, store);
    await next.enter('u', 'key');
    expect(next.drafts, {'A': 'second', 'B': 'third'});
    expect(await store.drafts('u:other'), isEmpty);
    await next.logout();
    expect(await store.drafts('u'), isEmpty);
  });
  test('Страницы по 20 объединяются по id, ошибка сохраняет историю', () async {
    final pages = <int>[];
    final p = ChatProvider(
      ApiService(
        client: MockClient((req) async {
          if (req.url.path == '/channels') return http.Response('[]', 200);
          expect(req.url.queryParameters['limit'], '20');
          expect(req.url.queryParameters['reverse'], 'true');
          final cursor = int.parse(req.url.queryParameters['lastKnownId']!);
          pages.add(cursor);
          if (pages.length == 3) return http.Response('', 503);
          final ids = pages.length == 1
              ? List.generate(20, (i) => 100 - i)
              : [81, 80];
          return http.Response(
            jsonEncode(
              ids
                  .map(
                    (id) => {
                      'id': id,
                      'from': 'u',
                      'data': {
                        'Text': {'text': 'x'},
                      },
                    },
                  )
                  .toList(),
            ),
            200,
          );
        }),
      ),
      MemorySession(),
    );
    await p.enter('u', 'key');
    await p.load('A');
    await p.load('A', older: true);
    expect(pages.last, 81);
    await p.load('A');
    expect(p.histories['A']!.entries.length, 21);
    expect(p.histories['A']!.error, 'server');
  });
  test('Параллельные 401 завершают сессию один раз', () async {
    final gate = Completer<void>();
    final store = MemorySession();
    final p = ChatProvider(
      ApiService(
        client: MockClient((req) async {
          if (req.url.path == '/channels') return http.Response('[]', 200);
          await gate.future;
          return http.Response('', 401);
        }),
      ),
      store,
    );
    await p.enter('u', 'key');
    final a = p.load('A'), b = p.load('B');
    gate.complete();
    await Future.wait([a, b]);
    expect(store.clears, 1);
    expect(p.histories, isEmpty);
    expect(p.token, isNull);
  });
}
