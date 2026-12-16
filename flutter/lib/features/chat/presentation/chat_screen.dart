import 'package:flutter/services.dart';
import '../../../core/config/app_config.dart';
import '../../calls/application/call_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/providers.dart';
import '../../../core/theme/app_theme.dart';
import '../application/chat_controller.dart';
import '../data/chat_repository.dart';

class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({super.key});

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen>
    with WidgetsBindingObserver {
  final TextEditingController _input = TextEditingController();
  final ScrollController _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Auto relock when the app goes to the background.
    if (state == AppLifecycleState.paused) {
      ref.read(secureStoreProvider).lockChat();
      context.go('/');
    }
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          0,
          duration: AppTheme.motion,
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final ChatState state = ref.watch(chatControllerProvider);
    final ChatController controller = ref.read(chatControllerProvider.notifier);
    final ThemeData theme = Theme.of(context);

    if (state.loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (state.locked) {
      return Scaffold(
        appBar: AppBar(leading: const BackButton()),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const Icon(Icons.lock_outline, size: 42),
                const SizedBox(height: 16),
                Text('Not yet', style: theme.textTheme.headlineMedium),
                const SizedBox(height: 8),
                Text(
                  'Study to your daily minimum first. Then the chat opens.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium,
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (state.conversationId.isEmpty) {
      return Scaffold(
          appBar: AppBar(),
          body: Center(
              child: TextButton.icon(
                  onPressed: () => ref.invalidate(chatControllerProvider),
                  icon: const Icon(Icons.refresh),
                  label: const Text('Retry chat'))));
    }
    final colors = theme.colorScheme;
    final messages = {for (final m in state.messages) m.id: m};
    void lock() {
      ref.read(secureStoreProvider).lockChat();
      context.pop();
    }

    return Scaffold(
      appBar: AppBar(
        leading: BackButton(onPressed: lock),
        titleSpacing: 0,
        title: Row(children: [
          CircleAvatar(
              radius: 18,
              backgroundColor: colors.surfaceContainerHighest,
              child: Text(
                  state.partnerName.isEmpty
                      ? '?'
                      : state.partnerName.characters.first.toUpperCase(),
                  style: TextStyle(color: colors.primary))),
          const SizedBox(width: 10),
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text(state.partnerName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium),
                Text(state.typing ? 'Typing…' : 'Private chat',
                    style: theme.textTheme.bodySmall?.copyWith(
                        color:
                            state.typing ? colors.primary : colors.secondary)),
              ]))
        ]),
        actions: [
          if (AppConfig.enableCalls)
            IconButton(
                tooltip: 'Voice call',
                icon: const Icon(Icons.call_outlined),
                onPressed: () {
                  FocusScope.of(context).unfocus();
                  ref.read(callControllerProvider).start(state.partnerName);
                }),
          IconButton(
              tooltip: 'Lock chat',
              icon: const Icon(Icons.lock_outline, size: 20),
              onPressed: lock),
        ],
      ),
      body: Column(
        children: <Widget>[
          Expanded(
            child: state.messages.isEmpty
                ? Center(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.chat_bubble_outline_rounded,
                        color: colors.primary, size: 34),
                    const SizedBox(height: 12),
                    Text('Say hello to ${state.partnerName}',
                        style: theme.textTheme.titleMedium),
                  ]))
                : ListView.builder(
                    reverse: true,
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    controller: _scroll,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 12),
                    itemCount: state.messages.length,
                    itemBuilder: (BuildContext context, int index) {
                      final offset = state.messages.length - 1 - index;
                      final message = state.messages[offset];
                      final date = message.createdAt.toLocal();
                      final showDate = offset == 0 ||
                          !DateUtils.isSameDay(date,
                              state.messages[offset - 1].createdAt.toLocal());
                      final quote = messages[message.replyToId];
                      final bool mine = controller.isMine(message);
                      return Column(key: ValueKey(message.clientId), children: [
                        if (showDate)
                          Padding(
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              child: Text(
                                  DateUtils.isSameDay(date, DateTime.now())
                                      ? 'Today'
                                      : MaterialLocalizations.of(context)
                                          .formatMediumDate(date),
                                  style: theme.textTheme.bodySmall)),
                        _Bubble(
                          quote: quote?.deleted == true
                              ? 'Message deleted'
                              : quote?.plaintext,
                          message: message,
                          mine: mine,
                          onReply: () => controller.setReply(message),
                          onDelete: () => controller.deleteForEveryone(message),
                          onReact: (String emoji) =>
                              controller.react(message, emoji),
                          onPin: () => controller.pinMessage(message),
                          read: message.readBy.contains(state.partnerId),
                        ),
                        if (message.failed)
                          Align(
                              alignment: Alignment.centerRight,
                              child: TextButton.icon(
                                  icon: const Icon(Icons.refresh),
                                  label: const Text('Not sent · Retry'),
                                  onPressed: () => controller.retry(message))),
                      ]);
                    },
                  ),
          ),
          if (state.replyTo != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: theme.dividerColor)),
              ),
              child: Row(
                children: <Widget>[
                  const Icon(Icons.reply, size: 16),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      state.replyTo!.plaintext ?? 'message',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: () => controller.setReply(null),
                  ),
                ],
              ),
            ),
          SafeArea(
            top: false,
            child: Container(
              decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: theme.dividerColor))),
              padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: <Widget>[
                  Expanded(
                    child: TextField(
                      controller: _input,
                      minLines: 1,
                      maxLines: 5,
                      textCapitalization: TextCapitalization.sentences,
                      onChanged: (_) => controller.onTypingChanged(),
                      decoration: InputDecoration(
                        filled: true,
                        fillColor: colors.surfaceContainerHighest,
                        hintText: 'Message',
                        border: InputBorder.none,
                        enabledBorder: OutlineInputBorder(
                            borderSide: BorderSide.none,
                            borderRadius: BorderRadius.circular(24)),
                        focusedBorder: OutlineInputBorder(
                            borderSide: BorderSide.none,
                            borderRadius: BorderRadius.circular(24)),
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 18, vertical: 12),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconButton.filled(
                    tooltip: 'Send',
                    icon: const Icon(Icons.arrow_upward_rounded),
                    onPressed: () {
                      final String text = _input.text;
                      _input.clear();
                      controller.send(text);
                      _scrollToEnd();
                    },
                  ),
                ],
              ),
            ),
          ),
          if (state.error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(state.error!, style: theme.textTheme.bodyMedium),
            ),
        ],
      ),
    );
  }
}

class _Bubble extends StatefulWidget {
  const _Bubble({
    this.quote,
    required this.message,
    required this.mine,
    required this.onReply,
    required this.onDelete,
    required this.onReact,
    required this.onPin,
    required this.read,
  });

  final String? quote;
  final ChatMessage message;
  final bool mine;
  final VoidCallback onReply;
  final VoidCallback onDelete;
  final ValueChanged<String> onReact;
  final VoidCallback onPin;
  final bool read;

  @override
  State<_Bubble> createState() => _BubbleState();
}

class _BubbleState extends State<_Bubble> {
  bool _showHeart = false;

  Future<void> _doubleTap() async {
    setState(() => _showHeart = true);
    widget.onReact('❤️');
    await Future<void>.delayed(const Duration(milliseconds: 700));
    if (mounted) setState(() => _showHeart = false);
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final bool mine = widget.mine;
    final ChatMessage m = widget.message;

    final Widget content = Container(
      margin: const EdgeInsets.symmetric(vertical: 3),
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: GestureDetector(
        onDoubleTap: m.deleted || m.pending || m.failed ? null : _doubleTap,
        onLongPress: m.deleted || m.pending || m.failed
            ? null
            : () => _reactionSheet(context),
        child: Stack(
          clipBehavior: Clip.none,
          children: <Widget>[
            Container(
              constraints: BoxConstraints(
                  maxWidth: MediaQuery.sizeOf(context).width * 0.74),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: mine
                    ? theme.colorScheme.primary
                    : theme.colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.only(
                  topLeft: const Radius.circular(16),
                  topRight: const Radius.circular(16),
                  bottomLeft: Radius.circular(mine ? 16 : 4),
                  bottomRight: Radius.circular(mine ? 4 : 16),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  if (!m.deleted && m.replyToId != null)
                    Container(
                        padding: const EdgeInsets.only(left: 8),
                        margin: const EdgeInsets.only(bottom: 6),
                        decoration: BoxDecoration(
                            border: Border(
                                left: BorderSide(
                                    width: 2,
                                    color: mine
                                        ? theme.colorScheme.onPrimary
                                        : theme.colorScheme.primary))),
                        child: Text(widget.quote ?? 'Earlier message',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 13,
                                color: mine
                                    ? theme.colorScheme.onPrimary
                                    : theme.colorScheme.onSurface))),
                  if (m.deleted)
                    Text(
                      'Message deleted',
                      style: TextStyle(
                        fontStyle: FontStyle.italic,
                        color: mine
                            ? theme.colorScheme.onPrimary
                                .withValues(alpha: 0.82)
                            : theme.colorScheme.secondary,
                      ),
                    )
                  else
                    Text(
                      m.plaintext ?? 'unreadable on this device',
                      style: TextStyle(
                        fontSize: 16,
                        height: 1.3,
                        color: mine
                            ? theme.colorScheme.onPrimary
                            : theme.colorScheme.onSurface,
                      ),
                    ),
                  const SizedBox(height: 4),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        TimeOfDay.fromDateTime(m.createdAt.toLocal())
                            .format(context),
                        style: TextStyle(
                          fontSize: 10,
                          color: mine
                              ? theme.colorScheme.onPrimary
                                  .withValues(alpha: 0.82)
                              : theme.colorScheme.secondary,
                        ),
                      ),
                      if (mine) ...<Widget>[
                        const SizedBox(width: 4),
                        Icon(
                          m.failed
                              ? Icons.error_outline
                              : m.pending
                                  ? Icons.schedule
                                  : (widget.read ? Icons.done_all : Icons.done),
                          size: 13,
                          color: theme.colorScheme.onPrimary,
                        ),
                      ],
                    ],
                  ),
                  if (m.reactions.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        m.reactions.entries
                            .map((MapEntry<String, List<String>> e) =>
                                '${e.key} ${e.value.length}')
                            .join('  '),
                        style: TextStyle(
                            fontSize: 12,
                            color: mine
                                ? theme.colorScheme.onPrimary
                                : theme.colorScheme.onSurface),
                      ),
                    ),
                ],
              ),
            ),
            if (_showHeart)
              Positioned.fill(
                child: Center(
                  child: TweenAnimationBuilder<double>(
                    tween: Tween<double>(begin: 0.3, end: 1.2),
                    duration: const Duration(milliseconds: 450),
                    curve: Curves.elasticOut,
                    builder:
                        (BuildContext context, double scale, Widget? child) =>
                            Transform.scale(
                      scale: scale,
                      child: child,
                    ),
                    child: const Icon(Icons.favorite,
                        color: Colors.white, size: 34),
                  ),
                ),
              ),
          ],
        ),
      ),
    );

    return Dismissible(
      key: ValueKey<String>(m.clientId),
      direction: DismissDirection.startToEnd,
      confirmDismiss: (_) async {
        if (!m.deleted && !m.pending && !m.failed) widget.onReply();
        return false;
      },
      background: const Padding(
        padding: EdgeInsets.only(left: 12),
        child: Align(
            alignment: Alignment.centerLeft,
            child: Icon(Icons.reply, size: 20)),
      ),
      child: content,
    );
  }

  void _reactionSheet(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: theme.scaffoldBackgroundColor,
      builder: (BuildContext context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Wrap(
                alignment: WrapAlignment.center,
                children: <String>['❤️', '👍', '😂', '😮', '😢', '🔥']
                    .map((String emoji) {
                  return InkWell(
                    onTap: () {
                      widget.onReact(emoji);
                      Navigator.pop(context);
                    },
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Text(emoji, style: const TextStyle(fontSize: 26)),
                    ),
                  );
                }).toList(),
              ),
            ),
            const Divider(height: 1),
            ListTile(
                leading: const Icon(Icons.reply),
                title: const Text('Reply'),
                onTap: () {
                  Navigator.pop(context);
                  widget.onReply();
                }),
            ListTile(
                leading: const Icon(Icons.push_pin_outlined),
                title: const Text('Pin'),
                onTap: () {
                  Navigator.pop(context);
                  widget.onPin();
                }),
            if (widget.mine)
              ListTile(
                leading: const Icon(Icons.delete_outline),
                title: const Text('Delete for everyone'),
                onTap: () {
                  Navigator.pop(context);
                  widget.onDelete();
                },
              ),
            if (!widget.mine)
              ListTile(
                leading: const Icon(Icons.copy),
                title: const Text('Copy'),
                onTap: () {
                  if (widget.message.plaintext != null) {
                    Clipboard.setData(
                        ClipboardData(text: widget.message.plaintext!));
                  }
                  Navigator.pop(context);
                },
              ),
          ],
        ),
      ),
    );
  }
}
