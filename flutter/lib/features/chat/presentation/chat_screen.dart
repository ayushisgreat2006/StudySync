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

class _ChatScreenState extends ConsumerState<ChatScreen> with WidgetsBindingObserver {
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
    if (state == AppLifecycleState.paused || state == AppLifecycleState.inactive) {
      ref.read(secureStoreProvider).lockChat();
    }
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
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

    // FLAG_SECURE equivalent is set in MainActivity for chat routes.
    return Scaffold(
      appBar: AppBar(
        leading: BackButton(onPressed: () {
          ref.read(secureStoreProvider).lockChat();
          context.pop();
        }),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(state.partnerName, style: theme.textTheme.titleLarge),
            Text(
              state.typing ? 'typing...' : 'encrypted',
              style: theme.textTheme.labelSmall,
            ),
          ],
        ),
        actions: <Widget>[
          IconButton(
            icon: const Icon(Icons.lock_outline, size: 20),
            onPressed: () => ref.read(secureStoreProvider).lockChat(),
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          Expanded(
            child: ListView.builder(
              controller: _scroll,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              itemCount: state.messages.length,
              itemBuilder: (BuildContext context, int index) {
                final ChatMessage message = state.messages[index];
                final bool mine = controller.isMine(message);
                return _Bubble(
                  message: message,
                  mine: mine,
                  onReply: () => controller.setReply(message),
                  onDelete: () => controller.deleteForEveryone(message),
                  onReact: (String emoji) => controller.react(message, emoji),
                  onPin: () => controller.pinMessage(message),
                  read: message.readBy.isNotEmpty,
                );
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
              decoration: BoxDecoration(border: Border(top: BorderSide(color: theme.dividerColor))),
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
                      decoration: const InputDecoration(
                        hintText: 'Message',
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 12),
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.arrow_upward_rounded),
                    onPressed: () {
                      final String text = _input.text;
                      _input.clear();
                      controller.send(text).then((_) => _scrollToEnd());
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
    required this.message,
    required this.mine,
    required this.onReply,
    required this.onDelete,
    required this.onReact,
    required this.onPin,
    required this.read,
  });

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
        onDoubleTap: _doubleTap,
        onLongPress: () => _reactionSheet(context),
        child: Stack(
          clipBehavior: Clip.none,
          children: <Widget>[
            Container(
              constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.74),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: mine ? theme.colorScheme.onSurface : Colors.transparent,
                border: mine ? null : Border.all(color: theme.dividerColor),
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
                  if (m.deleted)
                    Text(
                      'Message deleted',
                      style: TextStyle(
                        fontStyle: FontStyle.italic,
                        color: mine ? theme.colorScheme.surface.withValues(alpha: 0.6) : theme.colorScheme.secondary,
                      ),
                    )
                  else
                    Text(
                      m.plaintext ?? 'unreadable on this device',
                      style: TextStyle(
                        fontSize: 16,
                        height: 1.3,
                        color: mine ? theme.colorScheme.surface : theme.colorScheme.onSurface,
                      ),
                    ),
                  const SizedBox(height: 4),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        '${m.createdAt.hour.toString().padLeft(2, '0')}:${m.createdAt.minute.toString().padLeft(2, '0')}',
                        style: TextStyle(
                          fontSize: 10,
                          color: mine
                              ? theme.colorScheme.surface.withValues(alpha: 0.6)
                              : theme.colorScheme.secondary,
                        ),
                      ),
                      if (mine) ...<Widget>[
                        const SizedBox(width: 4),
                        Icon(
                          m.pending ? Icons.schedule : (widget.read ? Icons.done_all : Icons.done),
                          size: 13,
                          color: theme.colorScheme.surface.withValues(alpha: 0.7),
                        ),
                      ],
                    ],
                  ),
                  if (m.reactions.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        m.reactions.entries.map((MapEntry<String, List<String>> e) => '${e.key} ${e.value.length}').join('  '),
                        style: const TextStyle(fontSize: 12),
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
                    builder: (BuildContext context, double scale, Widget? child) => Transform.scale(
                      scale: scale,
                      child: child,
                    ),
                    child: const Icon(Icons.favorite, color: Colors.white, size: 34),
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
        widget.onReply();
        return false;
      },
      background: const Padding(
        padding: EdgeInsets.only(left: 12),
        child: Align(alignment: Alignment.centerLeft, child: Icon(Icons.reply, size: 20)),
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
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: <String>['❤️', '👍', '😂', '😮', '😢', '🔥'].map((String emoji) {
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
            ListTile(leading: const Icon(Icons.reply), title: const Text('Reply'), onTap: () {
              Navigator.pop(context);
              widget.onReply();
            }),
            ListTile(leading: const Icon(Icons.push_pin_outlined), title: const Text('Pin'), onTap: () {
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
                  Navigator.pop(context);
                },
              ),
          ],
        ),
      ),
    );
  }
}
