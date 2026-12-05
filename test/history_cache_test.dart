import 'dart:async';
import 'dart:convert';

import 'package:channel_chat/providers/chat_provider.dart';
import 'package:channel_chat/services/local_store.dart';
import 'package:channel_chat/services/api_service.dart';
import 'package:channel_chat/models/chat_message.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'channel_cache_test.dart' show SessionStore;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test(
    'Страницы и миниатюра доступны новому контроллеру при потере сети',
    () async {
      var online = true, imageRequests = 0;
      final api = ApiService(
        client: MockClient((r) async {
          if (!online) throw http.ClientException('offline');
          if (r.url.path == '/channels') return http.Response('["A","B"]', 200);
          if (r.url.path.startsWith('/thumb/')) {
            imageRequests++;
            return http.Response.bytes([1, 2, 3], 200);
          }
          final older = r.url.queryParameters['lastKnownId'] == '11';
          final ids = older ? [11, 10] : List.generate(20, (i) => 30 - i);
          return http.Response(
            jsonEncode(
              ids
                  .map(
                    (id) => {
                      'id': id,
                      'from': 'x',
                      'to': 'A',
                      'data': {
                        'Text': {'text': 'msg$id'},
                      },
                    },
                  )
                  .toList(),
            ),
            200,
          );
        }),
      );
      final p = ChatProvider(api, LocalStore());
      await p.enter('alice', 'token');
      await p.load('A');
      await p.load('A', older: true);
      await p.getImage('a.png', true);
      online = false;
      final restart = ChatProvider(api, LocalStore());
      await restart.enter('alice', 'token');
      await restart.load('A');
      final h = restart.histories['A']!;
      expect(h.entries.length, 21);
      expect(h.entries['10']!.text, 'msg10');
      expect(h.refreshFailed, true);
      expect(await restart.getImage('a.png', true), [1, 2, 3]);
      expect(imageRequests, 1);
      await restart.load('B');
      expect(restart.histories['B']!.loaded, false);
      final other = LocalStore();
      expect(await other.history('bob', 'A'), isNull);
      expect(await other.thumbnail('bob', 'a.png'), isNull);
      await other.clearMediaHistory('alice');
      expect(await other.history('alice', 'A'), isNull);
      expect(await other.thumbnail('alice', 'a.png'), isNull);
    },
  );
  test('Лимиты истории и миниатюр вытесняют старые записи', () async {
    final store = LocalStore();
    final rows = List.generate(
      205,
      (i) => ChatMessage(
        id: '${205 - i}',
        sender: 'x',
        channel: 'A',
        text: 'msg',
        time: DateTime.now(),
      ),
    );
    await store.saveHistory('user', 'A', rows, false);
    final cached = (await store.history('user', 'A'))!;
    expect(cached.$1.length, 200);
    expect(cached.$1.last.id, '6');
    expect(cached.$2, true);
    for (var i = 0; i < 12; i++) {
      await store.saveHistory('user', 'chan$i', [], false);
    }
    expect(await store.history('user', 'A'), isNull);
    final bytes = List.filled(410000, 1);
    await store.saveThumbnail('user', 'old', bytes);
    await store.saveThumbnail('user', 'new', bytes);
    expect(await store.thumbnail('user', 'old'), isNull);
    expect((await store.thumbnail('user', 'new'))!.length, bytes.length);
  });
  test(
    'Опрос сохраняет новые сообщения закрытого канала после перезапуска',
    () async {
      final store = LocalStore();
      var newest = 1;
      final api = ApiService(
        client: MockClient((req) async {
          if (req.url.path == '/channels') return http.Response('["A"]', 200);
          final cursor = int.parse(req.url.queryParameters['lastKnownId']!);
          return http.Response(
            jsonEncode([
              for (var id = 1; id <= newest; id++)
                if (req.url.queryParameters['reverse'] == 'true'
                    ? id < cursor
                    : id > cursor)
                  {
                    'id': id,
                    'from': 'bob',
                    'to': 'A',
                    'data': {
                      'Text': {'text': 'msg$id'},
                    },
                  },
            ]),
            200,
          );
        }),
      );
      final first = ChatProvider(api, store);
      await first.enter('alice', 'key');
      await first.load('A');
      final second = ChatProvider(api, store);
      await second.enter('alice', 'key');
      await pumpEventQueue();
      newest = 2;
      second.foreground = true;
      await second.poll();
      expect(second.unread('A'), 1);
      expect(
        (await store.history('alice', 'A'))!.$1.map((m) => m.id),
        unorderedEquals(['1', '2']),
      );
    },
  );
  test('Открытие канала показывает кэш до завершения опроса', () async {
    final store = LocalStore();
    final cached = ChatMessage(
      id: '1',
      sender: 'bob',
      channel: 'A',
      text: 'cached',
      time: DateTime(2026),
    );
    await store.saveHistory('alice', 'A', [cached], false);
    final gate = Completer<http.Response>();
    final started = Completer<void>();
    final p = ChatProvider(
      ApiService(
        client: MockClient((req) async {
          if (req.url.path == '/channels') return http.Response('["A"]', 200);
          if (!started.isCompleted) started.complete();
          return gate.future;
        }),
      ),
      store,
    );
    await p.enter('alice', 'key');
    await pumpEventQueue();
    p.foreground = true;
    final poll = p.poll();
    await started.future;
    p.select('A');
    await pumpEventQueue();
    expect(p.histories['A']?.entries['1']?.text, 'cached');
    gate.complete(http.Response('[]', 200));
    await poll;
    await pumpEventQueue();
  });
  test(
    '401 для изображения завершает сессию, включая запрос миниатюры',
    () async {
      for (final thumb in [true, false]) {
        final store = SessionStore();
        final api = ApiService(
          client: MockClient(
            (req) async => req.url.path == '/channels'
                ? http.Response('[]', 200)
                : http.Response('', 401),
          ),
        );
        final p = ChatProvider(api, store);
        await p.enter('alice', 'key');
        await expectLater(
          p.getImage('a.png', thumb),
          throwsA(isA<ApiException>()),
        );
        expect(p.token, isNull);
        expect(p.error, 'expired');
      }
    },
  );
}
