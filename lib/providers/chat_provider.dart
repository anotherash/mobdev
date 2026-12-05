import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/chat_message.dart';
import '../services/api_service.dart';
import '../services/local_store.dart';
import '../services/notifications.dart';

class History {
  final entries = <String, ChatMessage>{};
  bool busy = false, loaded = false, more = true, sending = false;
  bool cacheChecked = false, refreshFailed = false;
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
  ChatProvider(this.api, this.store, [this.notifications]);
  final ChatNotifications? notifications;
  bool alertsEnabled = false;
  final muted = <String>{};
  (String, String)? pendingTap;
  String accountTag(String user) => '${LocalStore.mode}/$user';
  void tapChannel(String account, String channel) {
    pendingTap = (account, channel);
    applyTap();
  }

  void applyTap() {
    final tap = pendingTap, user = username;
    if (tap != null &&
        user != null &&
        token != null &&
        tap.$1 == accountTag(user)) {
      select(tap.$2, fromNotification: true);
    }
  }

  Future<bool> toggleAlerts() async {
    final gen = session;
    final enabled = !alertsEnabled && (await notifications?.request() ?? false);
    if (session != gen) return false;
    alertsEnabled = enabled;
    if (!enabled) await notifications?.clear(accountTag(username!));
    if (session == gen) await saveAlerts();
    return enabled;
  }

  Future<void> toggleMute(String c) async {
    if (!muted.remove(c)) muted.add(c);
    await saveAlerts();
  }

  Future<void> saveAlerts() {
    final user = username!, enabled = alertsEnabled, channels = {...muted};
    notifyListeners();
    writes = writes
        .then((_) => store.saveAlerts(user, enabled, channels))
        .catchError((Object e) {
          if (username == user) channelError = 'storage';
        });
    return writes;
  }

  final ApiService api;
  final LocalStore store;
  String? username, token, selected, imagePath, error, channelError;
  bool restoring = true, authBusy = false, loadingChannels = false;
  bool hasSavedChannels = false;
  List<String> channelsList = [];
  final histories = <String, History>{};
  final drafts = <String, String>{};
  int session = 0, localId = 0;
  final marks = <String, (int, int)>{};
  final probes = <String, Future<void>>{};
  bool foreground = false;
  int? pollingSession;
  int unread(String c) => marks[c]?.$2 ?? 0;
  void setMark(String c, int cursor, int count) {
    if (marks[c] == (cursor, count)) return;
    marks[c] = (cursor, count);
    final user = username!;
    writes = writes
        .then((_) => store.saveMark(user, c, cursor, count))
        .catchError((Object e) {
          if (username == user) channelError = 'storage';
        });
  }

  void readEnd(String c) {
    final mark = marks[c];
    if (mark == null ||
        mark.$2 == 0 ||
        !foreground ||
        selected != c ||
        imagePath != null) {
      return;
    }
    final h = histories[c];
    if (h == null || !h.entries.containsKey(mark.$1.toString())) return;
    setMark(c, mark.$1, 0);
    notifyListeners();
  }

  Future<void> poll() async {
    final gen = session;
    if (!foreground || token == null || pollingSession == gen) return;
    pollingSession = gen;
    try {
      await loadChannels();
      final order = {?selected, ...channelsList};
      for (final c in order) {
        if (!foreground || session != gen || channelError == 'network') break;
        if (histories[c]?.busy == true) continue;
        final job = probe(c, gen);
        probes[c] = job;
        try {
          await job;
        } finally {
          if (identical(probes[c], job)) probes.remove(c);
        }
      }
    } finally {
      if (pollingSession == gen) pollingSession = null;
    }
  }

  Future<void> probe(String c, int gen) async {
    try {
      final previous = marks[c];
      if (previous == null) {
        final latest = await api.messages(
          c,
          limit: 1,
          lastKnownId: 0xffffffffffff,
          reverse: true,
          token: token,
        );
        if (session == gen) {
          setMark(c, latest.isEmpty ? 0 : int.parse(latest.first.id), 0);
        }
        return;
      }
      var cursor = previous.$1;
      var arrived = 0;
      while (foreground && gen == session) {
        final rows = await api.messages(c, lastKnownId: cursor, token: token);
        if (gen != session) return;
        final fresh = {
          for (final m in rows)
            if (int.parse(m.id) > cursor) m.id: m,
        };
        if (fresh.isEmpty) break;
        cursor = fresh.keys.map(int.parse).reduce((a, b) => a > b ? a : b);
        arrived += fresh.values.where((m) => m.sender != username).length;
        final h = histories.putIfAbsent(c, History.new);
        await restoreHistory(c, h, gen);
        if (session != gen) return;
        h.entries.addAll(fresh);
        h.loaded = true;
        h.refreshFailed = false;
        h.error = null;
        if (!await persist(c, h) || gen != session) {
          if (gen == session) notifyListeners();
          return;
        }
        setMark(
          c,
          cursor,
          unread(c) + fresh.values.where((m) => m.sender != username).length,
        );
        notifyListeners();
        if (rows.length < 20) break;
      }
      await writes;
      if (gen == session &&
          foreground &&
          arrived > 0 &&
          alertsEnabled &&
          selected != c &&
          !muted.contains(c) &&
          channelError != 'storage') {
        await notifications?.show(accountTag(username!), c, arrived);
      }
      if (gen == session &&
          selected == c &&
          (!(histories[c]?.loaded ?? false) ||
              histories[c]?.refreshFailed == true)) {
        await load(c, afterProbe: true);
      }
    } catch (e) {
      if (!await invalid(e, gen) && selected == c) {
        final h = histories[c];
        if (h != null) {
          h.error = reason(e);
          h.refreshFailed = true;
          notifyListeners();
        }
      }
    }
  }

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
    final cached = await store.readChannels(name);
    hasSavedChannels = cached != null;
    channelsList = cached ?? [];
    marks.addAll(await store.readMarks(name));
    for (final m in await store.outbox(name)) {
      histories.putIfAbsent(m.channel, History.new).entries[m.id] = m;
    }
    username = name;
    token = key;
    final settings = await store.alerts(name);
    alertsEnabled = settings.firstOrNull == 'true';
    muted.addAll(settings.skip(1));
    session++;
    applyTap();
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
    hasSavedChannels = false;
    histories.clear();
    marks.clear();
    muted.clear();
    alertsEnabled = false;
    if (!expired && pendingTap?.$1 == accountTag(user)) pendingTap = null;
    probes.clear();
    drafts.clear();
    loadingChannels = false;
    channelError = null;
    authBusy = true;
    error = expired ? 'expired' : null;
    notifyListeners();
    try {
      await writes;
      await store.clearSession();
      if (!expired) {
        await notifications?.clear(accountTag(user));
        await store.clearAlerts(user);
        await store.clearDrafts(user);
        await store.clearChannels(user);
        await store.clearMediaHistory(user);
      }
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
      if (gen != session) return;
      channelsList = list;
      final user = username!;
      writes = writes
          .then((_) => store.writeChannels(user, list))
          .then((_) {
            if (gen == session) hasSavedChannels = true;
          })
          .catchError((Object e) {
            if (gen == session) channelError = 'storage';
          });
      await writes;
      if (gen == session && foreground) {
        for (final c in histories.keys.toList()) {
          unawaited(drain(c, reachable: true));
        }
      }
    } catch (e) {
      if (!await invalid(e, gen)) channelError = reason(e);
    } finally {
      if (gen == session) {
        loadingChannels = false;
        notifyListeners();
      }
    }
  }

  void select(String? channel, {bool fromNotification = false}) {
    if (!fromNotification &&
        username != null &&
        pendingTap?.$1 == accountTag(username!)) {
      pendingTap = null;
    }
    selected = channel;
    imagePath = null;
    notifyListeners();
    if (channel != null) {
      unawaited(load(channel));
    }
  }

  void image(String? path) {
    imagePath = path;
    notifyListeners();
  }

  Future<void> load(
    String channel, {
    bool older = false,
    bool afterProbe = false,
  }) async {
    if (username == null) return;
    final h = histories.putIfAbsent(channel, History.new);
    if (h.busy || (older && !h.more)) return;
    final gen = session;
    h.busy = true;
    h.error = null;
    notifyListeners();
    try {
      await restoreHistory(channel, h, gen);
      if (gen != session) return;
      if (!afterProbe) await probes[channel];
      if (gen != session) return;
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
      if (!older && marks[channel] == null) {
        setMark(
          channel,
          rows.fold<int>(
            0,
            (n, m) => int.parse(m.id) > n ? int.parse(m.id) : n,
          ),
          0,
        );
      }
      h.loaded = true;
      h.refreshFailed = false;
      await persist(channel, h);
      if (!older &&
          !afterProbe &&
          gen == session &&
          foreground &&
          rows.any((m) => int.parse(m.id) > (marks[channel]?.$1 ?? 0))) {
        await probe(channel, gen);
      }
    } catch (e) {
      if (!await invalid(e, gen)) {
        h.error = reason(e);
        h.refreshFailed = true;
      }
    } finally {
      if (gen == session) {
        h.busy = false;
        notifyListeners();
      }
    }
  }

  Future<void> restoreHistory(String channel, History h, int gen) async {
    if (h.cacheChecked) return;
    final cached = await store.history(username!, channel);
    if (session != gen || h.cacheChecked) return;
    h.cacheChecked = true;
    if (cached == null) return;
    for (final m in cached.$1) {
      h.entries.putIfAbsent(m.id, () => m);
    }
    h.loaded = true;
    h.more = cached.$2;
    notifyListeners();
  }

  Future<bool> persist(String channel, History h) async {
    var saved = true;
    final user = username!, rows = h.newestFirst, more = h.more;
    writes = writes
        .then((_) => store.saveHistory(user, channel, rows, more))
        .catchError((Object e) {
          saved = false;
          h.error = 'cache';
        });
    await writes;
    return saved;
  }

  Future<List<int>> getImage(String path, bool thumb) async {
    final user = username!, gen = session;
    if (thumb) {
      final cached = await store.thumbnail(user, path);
      if (cached != null) return cached;
    }
    late final List<int> bytes;
    try {
      bytes = await api.image(path, thumb: thumb);
    } on ApiException catch (e) {
      await invalid(e, gen);
      rethrow;
    }
    if (thumb && session == gen) {
      writes = writes
          .then((_) => store.saveThumbnail(user, path, bytes))
          .catchError((Object _) {});
      await writes;
    }
    return bytes;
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

  Future<bool> saveQueue(String c, History h) async {
    final user = username!, gen = session;
    final rows = h.entries.values
        .where((m) => m.status != MessageStatus.sent)
        .toList();
    var ok = true;
    writes = writes.then((_) => store.saveOutbox(user, c, rows)).catchError((
      Object _,
    ) {
      ok = false;
      if (gen == session) {
        h.error = 'storage';
        notifyListeners();
      }
    });
    await writes;
    return ok && gen == session;
  }

  Future<void> changeQueued(String c, String id, {String? text}) async {
    final h = histories[c], row = h?.entries[id];
    if (h == null || row == null) return;
    if (text == null &&
        (row.status == MessageStatus.queued ||
            row.status == MessageStatus.failed)) {
      h.entries.remove(id);
    } else if (row.status == MessageStatus.queued &&
        text != null &&
        text.trim().isNotEmpty) {
      h.entries[id] = row.copyWith(text: text);
    } else {
      return;
    }
    notifyListeners();
    if (await saveQueue(c, h)) await drain(c);
  }

  Future<void> send(String c, {ChatMessage? retry}) async {
    final h = histories[c]!;
    if (retry != null) {
      if (h.entries[retry.id]?.status != MessageStatus.failed) return;
      h.entries[retry.id] = retry.copyWith(
        status: MessageStatus.queued,
        uncertain: false,
      );
    } else {
      final text = drafts[c] ?? '';
      if (text.trim().isEmpty) return;
      final now = DateTime.now();
      final id = 'local-${now.microsecondsSinceEpoch}-${++localId}';
      h.entries[id] = ChatMessage(
        id: id,
        sender: username!,
        channel: c,
        text: text,
        time: now,
        status: MessageStatus.queued,
      );
      // Сначала записываем очередь, затем очищаем прежнюю версию черновика.
      final rev = h.revision;
      drafts[c] = '';
      notifyListeners();
      if (!await saveQueue(c, h)) return;
      if (h.revision == rev && drafts[c] == '') edit(c, '');
      await drain(c);
      return;
    }
    notifyListeners();
    if (await saveQueue(c, h)) await drain(c);
  }

  Future<void> drain(String c, {bool reachable = false}) async {
    final h = histories[c]!, gen = session;
    ChatMessage? head() => h.entries.values
        .where((m) => m.status != MessageStatus.sent)
        .firstOrNull;
    if (!foreground ||
        token == null ||
        h.sending ||
        head()?.status != MessageStatus.queued) {
      return;
    }
    h.sending = true;
    try {
      // Ошибка GET означает, что POST ещё не начинался и повтор безопасен.
      if (!reachable) await api.channels();
      while (foreground && gen == session) {
        final row = head();
        if (row == null || row.status != MessageStatus.queued) break;
        h.entries[row.id] = row.copyWith(status: MessageStatus.sending);
        notifyListeners();
        if (!await saveQueue(c, h)) {
          h.entries[row.id] = row;
          break;
        }
        if (!foreground) {
          h.entries[row.id] = row;
          await saveQueue(c, h);
          break;
        }
        try {
          final id = await api.sendText(token!, username!, c, row.text);
          if (gen != session) return;
          if (int.tryParse(id) == null) throw ApiException(0, 'unknown');
          // При отправке сразу после запуска история могла ещё не открываться.
          final cached = h.cacheChecked
              ? null
              : await store.history(username!, c);
          if (gen != session) return;
          if (cached != null && !h.cacheChecked) {
            for (final m in cached.$1) {
              h.entries.putIfAbsent(m.id, () => m);
            }
            h.more = cached.$2;
          }
          h.entries.remove(row.id);
          h.entries.putIfAbsent(
            id,
            () => row.copyWith(id: id, status: MessageStatus.sent),
          );
          await persist(c, h);
          if (gen != session || !await saveQueue(c, h)) break;
          notifyListeners();
        } catch (e) {
          if (gen != session) return;
          final expired = e is ApiException && e.status == 401;
          h.entries[row.id] = expired
              ? row
              : row.copyWith(status: MessageStatus.failed, uncertain: true);
          await saveQueue(c, h);
          await invalid(e, gen);
          break;
        }
      }
    } catch (e) {
      await invalid(e, gen);
    } finally {
      h.sending = false;
      if (gen == session) notifyListeners();
    }
  }
}
