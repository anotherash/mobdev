import 'dart:async';

import 'package:channel_chat/providers/chat_provider.dart';
import 'package:channel_chat/services/local_store.dart';
import 'package:channel_chat/services/api_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

class SessionStore extends LocalStore {
  @override
  Future<void> clearSession() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'Кэш до ответа сети, разделение аккаунтов и удаление при выходе',
    () async {
      SharedPreferences.setMockInitialValues({});
      final store = SessionStore();
      await store.writeChannels('alice', ['study']);
      await store.writeChannels('bob', ['general']);
      final response = Completer<void>();
      final chat = ChatProvider(
        ApiService(
          client: MockClient((_) async {
            await response.future;
            throw http.ClientException("offline");
          }),
        ),
        store,
      );
      await chat.enter('alice', 'test');
      expect(chat.loadingChannels, true);
      expect(chat.channelsList, ['study']);
      response.complete();
      await Future<void>.delayed(Duration.zero);
      expect(chat.channelError, 'network');
      expect(chat.channelsList, ['study']);
      await chat.logout(expired: true);
      expect(chat.channelsList, isEmpty);
      expect(await store.readChannels('alice'), ['study']);
      await chat.enter('alice', 'new');
      await chat.logout();
      expect(await store.readChannels('alice'), isNull);
      expect(await store.readChannels('bob'), ['general']);
    },
  );
}
