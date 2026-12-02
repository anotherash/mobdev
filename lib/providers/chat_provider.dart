import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/chat_message.dart';
import '../services/api_service.dart';
import '../services/local_store.dart';

class History {
  final entries = <String, ChatMessage>{};
  bool busy = false, loaded = false, more = true, sending = false;
  String? error;
  int revision = 0;
  List<ChatMessage> get newestFirst => entries.values.toList()
    ..sort((a, b) {
      final byTime = b.time.compareTo(a.time);
      return byTime != 0
          ? byTime
          : (int.tryParse(b.id) ?? 0).compareTo(int.tryParse(a.id) ?? 0);
    });
}

class ChatProvider extends ChangeNotifier {
  ChatProvider(this.api, this.store);
  final ApiService api;
  final LocalStore store;
  String? username, token, selected, imagePath, error, channelError;
  bool restoring = true, authBusy = false, loadingChannels = false;
  List<String> channelsList = [];
  final histories = <String, History>{};
  final drafts = <String, String>{};
  int session = 0, localId = 0;
  Future<void> writes = Future.value();
  String reason(Object e) =>
      e is ApiException && e.status == 0 ? 'network' : 'server';
  Future<void> restoreSession() async {
    try {
      final saved = await store.readSession();
      if (saved != null) {
        await enter(saved.$1, saved.$2);
      }
    } catch (e) {
      error = reason(e);
    } finally {
      restoring = false;
      notifyListeners();
    }
  }

  Future<void> enter(String name, String key) async {
    drafts.addAll(await store.drafts(name));
    username = name;
    token = key;
    session++;
    unawaited(loadChannels());
  }

  Future<void> login(String name, String password) async {
    if (authBusy) return;
    authBusy = true;
    error = null;
    notifyListeners();
    try {
      final key = await api.login(name.trim(), password);
      await store.saveSession(name.trim(), key);
      await enter(name.trim(), key);
    } catch (e) {
      error = e is ApiException && [400, 401, 403, 404].contains(e.status)
          ? 'auth'
          : reason(e);
    } finally {
      authBusy = false;
      notifyListeners();
    }
  }

  Future<void> logout({bool expired = false}) async {
    final old = token, user = username;
    if (old == null || user == null) return;
    session++;
    token = null;
    username = null;
    selected = null;
    imagePath = null;
    channelsList = [];
    histories.clear();
    drafts.clear();
    loadingChannels = false;
    channelError = null;
    authBusy = true;
    error = expired ? 'expired' : null;
    notifyListeners();
    try {
      await writes;
      await store.clearSession();
      await store.clearDrafts(user);
    } finally {
      authBusy = false;
      notifyListeners();
    }
    if (!expired) {
      try {
        await api.logout(old);
      } catch (_) {}
    }
  }

  Future<bool> invalid(Object e, int generation) async {
    if (session != generation) return true;
    if (e is ApiException && e.status == 401) {
      await logout(expired: true);
      return true;
    }
    return false;
  }

  Future<void> loadChannels() async {
    if (loadingChannels || token == null) return;
    final gen = session;
    loadingChannels = true;
    channelError = null;
    notifyListeners();
    try {
      final list = await api.channels();
      if (gen == session) channelsList = list;
    } catch (e) {
      if (!await invalid(e, gen)) channelError = reason(e);
    } finally {
      if (gen == session) {
        loadingChannels = false;
        notifyListeners();
      }
    }
  }

  void select(String? channel) {
    selected = channel;
    imagePath = null;
    notifyListeners();
    if (channel != null && !(histories[channel]?.loaded ?? false)) {
      unawaited(load(channel));
    }
  }

  void image(String? path) {
    imagePath = path;
    notifyListeners();
  }

  Future<void> load(String channel, {bool older = false}) async {
    final h = histories.putIfAbsent(channel, History.new);
    if (h.busy || (older && !h.more)) return;
    final gen = session;
    h.busy = true;
    h.error = null;
    notifyListeners();
    try {
      final ids = h.entries.keys.map(int.tryParse).whereType<int>();
      final cursor = older && ids.isNotEmpty
          ? ids.reduce((a, b) => a < b ? a : b)
          : 0xffffffffffff;
      final rows = await api.messages(
        channel,
        lastKnownId: cursor,
        reverse: true,
        token: token,
      );
      if (gen != session) return;
      if (older || !h.loaded) h.more = rows.length == 20;
      for (final m in rows) {
        h.entries[m.id] = m;
      }
      h.loaded = true;
    } catch (e) {
      if (!await invalid(e, gen)) h.error = reason(e);
    } finally {
      if (gen == session) {
        h.busy = false;
        notifyListeners();
      }
    }
  }

  void edit(String c, String value) {
    drafts[c] = value;
    final user = username!;
    histories[c]!.revision++;
    writes = writes.then((_) => store.saveDraft(user, c, value)).catchError((
      Object e,
    ) {
      if (username == user) {
        histories[c]?.error = 'storage';
        notifyListeners();
      }
    });
    notifyListeners();
  }

  Future<void> send(String c, {ChatMessage? retry}) async {
    final h = histories[c]!, gen = session, rev = h.revision;
    final text = retry?.text ?? drafts[c] ?? '';
    if (h.sending || text.trim().isEmpty) return;
    final pending =
        retry?.copyWith(status: MessageStatus.sending) ??
        ChatMessage(
          id: 'local-${++localId}',
          sender: username!,
          channel: c,
          text: text,
          time: DateTime.now(),
          status: MessageStatus.sending,
        );
    h.error = null;
    h.sending = true;
    h.entries[pending.id] = pending;
    notifyListeners();
    try {
      final id = await api.sendText(token!, username!, c, text);
      if (gen != session) return;
      if (int.tryParse(id) == null) throw ApiException(0, 'unknown');
      h.entries.remove(pending.id);
      h.entries.putIfAbsent(
        id,
        () => pending.copyWith(id: id, status: MessageStatus.sent),
      );
      if (rev == h.revision && drafts[c] == text) edit(c, '');
    } catch (e) {
      if (!await invalid(e, gen)) {
        h.entries[pending.id] = pending.copyWith(
          status: MessageStatus.failed,
          uncertain: true,
        );
        h.error = reason(e);
      }
    } finally {
      if (gen == session) {
        h.sending = false;
        notifyListeners();
      }
    }
  }
}
