import 'dart:async';
import 'dart:convert';

import 'package:channel_chat/models/chat_message.dart';
import 'package:channel_chat/providers/chat_provider.dart';
import 'package:channel_chat/services/api_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'chat_test.dart' show MemorySession;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'Офлайн, редактирование, отмена, перезапуск, FIFO и независимость каналов',
    () async {
      var online = false;
      final calls = <String>[];
      final first = Completer<http.Response>();
      final started = Completer<void>();
      final api = ApiService(
        client: MockClient((req) async {
          if (!online) throw http.ClientException('offline');
          if (req.url.path == '/channels') {
            return http.Response('["A","B"]', 200);
          }
          if (req.url.path != '/messages') return http.Response('[]', 200);
          final text = jsonDecode(req.body)['data']['Text']['text'] as String;
          calls.add(text);
          if (text == 'edited') {
            started.complete();
            return first.future;
          }
          return http.Response('${calls.length}', 200);
        }),
      );
      final store = MemorySession();
      final p = ChatProvider(api, store)..foreground = true;
      await p.enter('student', 'token');
      for (final (c, text) in [
        ('A', 'one'),
        ('A', 'two'),
        ('A', 'cancel'),
        ('B', 'three'),
      ]) {
        await p.load(c);
        p.edit(c, text);
        await p.send(c);
      }
      final a = p.histories['A']!.entries;
      await p.changeQueued('A', a.keys.first, text: 'edited');
      await p.changeQueued('A', a.keys.last);
      expect(
        (await store.outbox('student')).map((m) => m.text),
        containsAll(['edited', 'two', 'three']),
      );
      expect(await store.outbox('other'), isEmpty);
      expect(calls, isEmpty);
      online = true;
      final next = ChatProvider(api, store)..foreground = true;
      await next.enter('student', 'token');
      await started.future;
      await pumpEventQueue();
      expect(calls, containsAll(['edited', 'three']));
      expect(calls, isNot(contains('two')));
      // Так запись увидит новый процесс после закрытия во время POST.
      expect(
        (await store.outbox('student'))
            .firstWhere((m) => m.text == 'edited')
            .status,
        MessageStatus.failed,
      );
      first.complete(http.Response('', 503));
      await pumpEventQueue();
      await next.drain('A');
      expect(calls, isNot(contains('two')));
      await next.changeQueued('A', a.keys.first);
      expect(calls.last, 'two');
      expect(await store.outbox('student'), isEmpty);
    },
  );

  test(
    '401 сохраняет очередь до входа того же пользователя, выход очищает её',
    () async {
      var posts = 0;
      final api = ApiService(
        client: MockClient((req) async {
          if (req.url.path == '/messages') {
            posts++;
            return http.Response('', 401);
          }
          return http.Response('[]', 200);
        }),
      );
      final store = MemorySession(),
          p = ChatProvider(api, store)..foreground = true;
      await p.enter('first', 'token');
      await p.load('A');
      p.edit('A', 'hello');
      await p.send('A');
      expect(p.token, isNull);
      expect((await store.outbox('first')).single.status, MessageStatus.queued);
      await p.enter('other', 'token');
      await pumpEventQueue();
      expect(posts, 1);
      expect(p.histories, isEmpty);
      await p.logout();
      p.foreground = false;
      await p.enter('first', 'new');
      expect(p.histories['A']!.entries.values.single.text, 'hello');
      await p.logout();
      expect(await store.outbox('first'), isEmpty);
    },
  );
}
