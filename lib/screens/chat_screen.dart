import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/chat_provider.dart';
import '../models/chat_message.dart';
import '../l10n/app_localizations.dart';
import 'image_screen.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key});
  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> with WidgetsBindingObserver {
  late final ChatProvider provider;
  Timer? timer;
  @override
  void initState() {
    super.initState();
    provider = context.read<ChatProvider>();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        activity(
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed,
        );
      }
    });
  }

  void activity(bool active) {
    timer?.cancel();
    provider.foreground = active;
    if (active) {
      unawaited(provider.poll());
      timer = Timer.periodic(
        const Duration(seconds: 30),
        (_) => unawaited(provider.poll()),
      );
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) =>
      activity(state == AppLifecycleState.resumed);
  @override
  void dispose() {
    timer?.cancel();
    provider.foreground = false;
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.watch<ChatProvider>(), s = AppLocalizations.of(context)!;
    final c = p.selected, path = p.imagePath;
    void back() {
      if (path != null) {
        p.image(null);
      } else {
        p.select(null);
      }
    }

    final wide = MediaQuery.orientationOf(context) == Orientation.landscape;
    final channels = Column(
      children: [
        ListTile(
          title: Text(s.channels),
          trailing: IconButton(
            tooltip: s.refresh,
            onPressed: p.loadingChannels ? null : p.loadChannels,
            icon: const Icon(Icons.refresh),
          ),
        ),
        if (p.loadingChannels) const LinearProgressIndicator(),
        if (p.hasSavedChannels &&
            p.channelError != null &&
            p.channelError != "storage")
          Text(s.savedChannels),
        if (p.channelError != null)
          TextButton(
            onPressed: p.loadChannels,
            child: Text(
              '${p.channelError == "storage"
                  ? s.cacheWriteFailed
                  : p.channelError == "network"
                  ? s.networkError
                  : s.serverError}. ${s.retry}',
            ),
          ),
        Expanded(
          child: p.channelsList.isEmpty
              ? Center(
                  child: Text(
                    p.loadingChannels || p.channelError != null
                        ? ''
                        : s.emptyChannels,
                  ),
                )
              : ListView.builder(
                  key: const PageStorageKey('channels'),
                  itemCount: p.channelsList.length,
                  itemBuilder: (context, i) {
                    final name = p.channelsList[i];
                    return ListTile(
                      selected: c == name,
                      title: Text(name),
                      trailing: p.unread(name) > 0
                          ? Badge(label: Text(p.unread(name).toString()))
                          : null,
                      onTap: () => p.select(name),
                    );
                  },
                ),
        ),
      ],
    );
    final chat = c == null
        ? Center(child: Text(s.chooseChannel))
        : Conversation(key: ValueKey(c), channel: c);
    return PopScope(
      canPop: c == null && path == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) back();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: c == null ? null : BackButton(onPressed: back),
          title: Text(path != null ? s.picture : c ?? s.channels),
          actions: [
            if (path == null && c == null)
              IconButton(
                tooltip: p.alertsEnabled ? s.disableAlerts : s.enableAlerts,
                icon: Icon(
                  p.alertsEnabled
                      ? Icons.notifications_active
                      : Icons.notifications_none,
                ),
                onPressed: () async {
                  final enabling = !p.alertsEnabled;
                  final enabled = await p.toggleAlerts();
                  if (context.mounted && enabling && !enabled) {
                    ScaffoldMessenger.of(context)
                        .showSnackBar(SnackBar(content: Text(s.alertDenied)));
                  }
                },
              ),
            if (path == null && c != null)
              IconButton(
                tooltip: p.muted.contains(c) ? s.unmute : s.mute,
                icon: Icon(
                  p.muted.contains(c)
                      ? Icons.notifications_off
                      : Icons.notifications,
                ),
                onPressed: () => p.toggleMute(c),
              ),
            if (c != null && path == null)
              IconButton(
                tooltip: s.refresh,
                onPressed: () => p.load(c),
                icon: const Icon(Icons.refresh),
              ),
            if (path == null)
              IconButton(
                tooltip: s.logout,
                onPressed: p.logout,
                icon: const Icon(Icons.logout),
              ),
          ],
        ),
        body: SafeArea(
          child: path != null
              ? ChatImage(path)
              : Row(
                  children: [
                    if (wide || c == null)
                      Expanded(flex: wide ? 2 : 1, child: channels),
                    if (wide || c != null)
                      Expanded(
                        key: const ValueKey("chatPane"),
                        flex: 3,
                        child: chat,
                      ),
                  ],
                ),
        ),
      ),
    );
  }
}

class Conversation extends StatefulWidget {
  const Conversation({super.key, required this.channel});
  final String channel;
  @override
  State<Conversation> createState() => _ConversationState();
}

class _ConversationState extends State<Conversation> {
  late final TextEditingController editor;
  final scroll = ScrollController();
  // Пока читают старую историю, новые строки ждут за границей видимого списка.
  int? cutoff;
  void scrollChanged() {
    if (!scroll.hasClients) return;
    final p = context.read<ChatProvider>(), c = widget.channel;
    if (scroll.offset <= 1) {
      if (cutoff != null) setState(() => cutoff = null);
      p.readEnd(c);
    } else if (cutoff == null) {
      final ids = p.histories[c]?.entries.keys
          .map(int.tryParse)
          .whereType<int>();
      if (ids != null && ids.isNotEmpty) {
        cutoff = ids.reduce((a, b) => a > b ? a : b);
      }
    }
  }

  @override
  void initState() {
    super.initState();
    scroll.addListener(scrollChanged);
    editor = TextEditingController(
      text: context.read<ChatProvider>().drafts[widget.channel] ?? '',
    );
  }

  @override
  void dispose() {
    scroll.dispose();
    editor.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.watch<ChatProvider>(),
        s = AppLocalizations.of(context)!,
        c = widget.channel;
    final h = p.histories[c];
    if (h == null) return const Center(child: CircularProgressIndicator());
    final draft = p.drafts[c] ?? '';
    if (editor.text != draft) {
      editor.value = TextEditingValue(
        text: draft,
        selection: TextSelection.collapsed(offset: draft.length),
      );
    }
    final items = h.newestFirst
        .where((m) => cutoff == null || (int.tryParse(m.id) ?? 0) <= cutoff!)
        .toList();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && scroll.hasClients) scrollChanged();
    });
    return Column(
      children: [
        if (h.busy) const LinearProgressIndicator(),
        if (p.unread(c) > 0 && cutoff != null)
          TextButton(
            onPressed: () {
              scroll.jumpTo(0);
              scrollChanged();
            },
            child: Text(s.newMessages),
          ),
        if (h.refreshFailed) Text(h.loaded ? s.cachedHistory : s.neverLoaded),
        Expanded(
          child: ListView.builder(
            controller: scroll,
            reverse: true,
            key: PageStorageKey('history:$c'),
            itemCount: items.length + 1,
            itemBuilder: (context, i) {
              if (i == items.length) {
                return Column(
                  children: [
                    if (items.isEmpty && !h.busy && h.error == null)
                      Text(s.emptyMessages),
                    if (h.loaded && h.more)
                      TextButton(
                        onPressed: h.busy ? null : () => p.load(c, older: true),
                        child: Text(s.loadOlder),
                      ),
                  ],
                );
              }
              final m = items[i];
              return ListTile(
                key: ValueKey(m.id),
                title: Text(m.sender),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (m.image != null)
                      Semantics(
                        button: true,
                        label: s.picture,
                        child: InkWell(
                          onTap: () => p.image(m.image),
                          child: SizedBox(
                            height: 100,
                            child: ChatImage(
                              m.image!,
                              key: ValueKey(m.image),
                              thumb: true,
                            ),
                          ),
                        ),
                      )
                    else
                      Text(m.text),
                    if (m.sender == p.username)
                      Text(switch (m.status) {
                        MessageStatus.queued => s.queued,
                        MessageStatus.sent => s.sent,
                        MessageStatus.sending => s.sending,
                        MessageStatus.failed => s.sendFailed,
                      }),
                    if (m.status == MessageStatus.failed) Text(s.queueWarning),
                    if (m.status == MessageStatus.queued ||
                        m.status == MessageStatus.failed)
                      Wrap(
                        children: [
                          if (m.status == MessageStatus.queued)
                            TextButton(
                              onPressed: () async {
                                var value = m.text;
                                final edited = await showDialog<String>(
                                  context: context,
                                  builder: (ctx) => AlertDialog(
                                    title: Text(s.editQueued),
                                    content: TextFormField(
                                      initialValue: value,
                                      autofocus: true,
                                      decoration: InputDecoration(
                                        labelText: s.messageHint,
                                      ),
                                      onChanged: (v) => value = v,
                                    ),
                                    actions: [
                                      TextButton(
                                        onPressed: () => Navigator.pop(ctx),
                                        child: Text(s.cancel),
                                      ),
                                      TextButton(
                                        onPressed: () {
                                          if (value.trim().isNotEmpty) {
                                            Navigator.pop(ctx, value);
                                          }
                                        },
                                        child: Text(s.saveQueued),
                                      ),
                                    ],
                                  ),
                                );
                                if (mounted && edited != null) {
                                  await p.changeQueued(c, m.id, text: edited);
                                }
                              },
                              child: Text(s.editQueued),
                            ),
                          TextButton(
                            onPressed: () => p.changeQueued(c, m.id),
                            child: Text(s.removeQueued),
                          ),
                        ],
                      ),
                    if (m.status == MessageStatus.failed)
                      Wrap(
                        children: [
                          TextButton(
                            onPressed: h.sending
                                ? null
                                : () async {
                                    final yes = await showDialog<bool>(
                                      context: context,
                                      builder: (ctx) => AlertDialog(
                                        content: Text(s.retryWarning),
                                        actions: [
                                          TextButton(
                                            onPressed: () =>
                                                Navigator.pop(ctx, false),
                                            child: Text(s.cancel),
                                          ),
                                          TextButton(
                                            onPressed: () =>
                                                Navigator.pop(ctx, true),
                                            child: Text(s.retryAnyway),
                                          ),
                                        ],
                                      ),
                                    );
                                    if (yes == true &&
                                        mounted &&
                                        p.selected == c) {
                                      await p.send(c, retry: m);
                                    }
                                  },
                            child: Text(s.retry),
                          ),
                          TextButton(
                            onPressed: () {
                              final current = p.drafts[c] ?? '';
                              p.edit(
                                c,
                                current.isEmpty || current == m.text
                                    ? m.text
                                    : '$current\n${m.text}',
                              );
                            },
                            child: Text(s.restoreText),
                          ),
                        ],
                      ),
                  ],
                ),
              );
            },
          ),
        ),
        if (h.error != null)
          TextButton(
            onPressed: () => p.load(c),
            child: Text(
              '${switch (h.error) {
                "network" => s.networkError,
                "storage" => s.storageError,
                "cache" => s.historyWriteError,
                _ => s.serverError,
              }}. ${s.refresh}',
              maxLines: 2,
            ),
          ),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: editor,
                onChanged: (v) => p.edit(c, v),
                minLines: 1,
                maxLines: 2,
                decoration: InputDecoration(labelText: s.messageHint),
              ),
            ),
            IconButton(
              tooltip: s.send,
              onPressed: draft.trim().isEmpty ? null : () => p.send(c),
              icon: const Icon(Icons.send),
            ),
          ],
        ),
      ],
    );
  }
}
