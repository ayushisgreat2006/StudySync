import 'password_dialog.dart';
import '../../auth/presentation/account_dialog.dart';
import 'sticker_shelf.dart';
import 'attachments_ui.dart';
import '../data/attachments.dart';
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

  bool picking = false;
  double? progress;
  final focus = FocusNode();

  Future<void> stickers() async {
    final value = await showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (_) => StickerShelf(onPicking: (flag) => picking = flag));
    if (value == null || !mounted) return;
    if (value.startsWith('emoji:')) {
      final emoji = value.substring(6);
      final selection = _input.selection;
      final start = selection.isValid ? selection.start : _input.text.length;
      final end = selection.isValid ? selection.end : start;
      _input.value = TextEditingValue(
          text: _input.text.replaceRange(start, end, emoji),
          selection: TextSelection.collapsed(offset: start + emoji.length));
      focus.requestFocus();
      return;
    }
    ref.read(chatControllerProvider.notifier).sendPayload(value, 'sticker');
    _scrollToEnd();
  }

  Future<void> attach() async {
    final mime = await showModalBottomSheet<String>(
        context: context,
        showDragHandle: true,
        builder: (context) => SafeArea(
                child: Wrap(children: [
              for (final item in [
                ('Photo', Icons.photo_outlined, 'image/*'),
                ('Video', Icons.movie_outlined, 'video/*'),
                ('Audio', Icons.headphones_rounded, 'audio/*'),
                ('File', Icons.attach_file, '*/*')
              ])
                ListTile(
                    leading: Icon(item.$2),
                    title: Text(item.$1),
                    onTap: () => Navigator.pop(context, item.$3)),
              const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('Encrypted upload · Up to 10 MB'))
            ])));
    if (mime == null || !mounted) return;
    try {
      picking = true;
      final file = await attachmentChannel
          .invokeMapMethod<String, dynamic>('pick', {'mime': mime});
      picking = false;
      if (file == null || !mounted) return;
      final confirm = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
                  title: const Text('Send attachment?'),
                  content: Text(file['name'] as String,
                      maxLines: 3, overflow: TextOverflow.ellipsis),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(context, false),
                        child: const Text('Cancel')),
                    TextButton(
                        onPressed: () => Navigator.pop(context, true),
                        child: const Text('Send'))
                  ]));
      if (confirm != true || !mounted) return;
      setState(() => progress = 0);
      final attachment =
          await Attachment.upload(ref.read(apiClientProvider), file, (v) {
        if (mounted && v - (progress ?? 0) > .025) setState(() => progress = v);
      });
      if (!mounted) return;
      ref
          .read(chatControllerProvider.notifier)
          .sendPayload(attachment.encode(), 'media');
      _scrollToEnd();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(e is PlatformException
                ? e.message ?? 'Cannot read this file'
                : 'Upload failed. Check your connection and server media settings.')));
      }
    } finally {
      picking = false;
      if (mounted) setState(() => progress = null);
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    focus.dispose();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Auto relock when the app goes to the background.
    if (!picking && state == AppLifecycleState.paused) {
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
              child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(
                state.error == null
                    ? 'Chat unavailable'
                    : state.error!.startsWith('Secure storage')
                        ? state.error!
                        : 'Could not open chat. Check your connection and retry.',
                textAlign: TextAlign.center),
            TextButton.icon(
                onPressed: () => ref.invalidate(chatControllerProvider),
                icon: const Icon(Icons.refresh),
                label: const Text('Retry chat'))
          ])));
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
                tooltip: 'Send alarm',
                icon: const Icon(Icons.alarm_add_rounded),
                onPressed: () {
                  FocusScope.of(context).unfocus();
                  ref.read(callControllerProvider).start(state.partnerName);
                }),
          PopupMenuButton<String>(
            tooltip: 'Chat settings',
            onSelected: (choice) {
              if (choice == 'lock') lock();
              if (choice == 'password') changeChatPassword(context, ref);
              if (choice == 'profile') editAccount(context, ref);
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'lock', child: Text('Lock chat')),
              PopupMenuItem(
                  value: 'password', child: Text('Change chat password')),
              PopupMenuItem(value: 'profile', child: Text('Edit profile')),
            ],
          ),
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
                              : quote?.preview,
                          message: message,
                          mine: mine,
                          onReply: () {
                            controller.setReply(message);
                            focus.requestFocus();
                          },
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
          if (progress != null)
            LinearProgressIndicator(value: progress == 0 ? null : progress),
          AnimatedSize(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 170),
              curve: Curves.easeOutCubic,
              alignment: Alignment.bottomCenter,
              child: state.replyTo == null
                  ? const SizedBox(width: double.infinity)
                  : Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 8),
                      decoration: BoxDecoration(
                        border:
                            Border(top: BorderSide(color: theme.dividerColor)),
                      ),
                      child: Row(
                        children: <Widget>[
                          const Icon(Icons.reply, size: 16),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              state.replyTo!.preview,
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
                    )),
          SafeArea(
            top: false,
            child: Container(
              decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: theme.dividerColor))),
              padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: <Widget>[
                  IconButton(
                      tooltip: 'Attach',
                      onPressed: progress == null ? attach : null,
                      icon: const Icon(Icons.add_circle_outline_rounded)),
                  Expanded(
                    child: TextField(
                      focusNode: focus,
                      controller: _input,
                      minLines: 1,
                      maxLines: 5,
                      textCapitalization: TextCapitalization.sentences,
                      onChanged: (_) => controller.onTypingChanged(),
                      decoration: InputDecoration(
                        filled: true,
                        fillColor: colors.surfaceContainerHighest,
                        hintText: 'Message',
                        suffixIcon: IconButton(
                            tooltip: 'Stickers',
                            onPressed: stickers,
                            icon: const Icon(Icons.emoji_emotions_outlined)),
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
  Widget _sticker(String? encoded) => encoded == null
      ? const Text('Sticker unavailable')
      : StickerView(encoded);

  Future<void> _doubleTap() async {
    if (_showHeart) return;
    HapticFeedback.selectionClick();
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
                  else if (m.kind == 'media')
                    AttachmentTile(
                        m.plaintext,
                        mine
                            ? theme.colorScheme.onPrimary
                            : theme.colorScheme.onSurface)
                  else if (m.kind == 'sticker')
                    _sticker(m.plaintext)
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
                    tween: Tween<double>(begin: 0.25, end: 1.25),
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 360),
                    curve: Curves.elasticOut,
                    builder:
                        (BuildContext context, double scale, Widget? child) =>
                            Transform.scale(
                      scale: scale,
                      child: child,
                    ),
                    child: const Icon(Icons.favorite,
                        color: Color(0xffff4868),
                        size: 42,
                        shadows: [
                          Shadow(blurRadius: 8, color: Colors.black26)
                        ]),
                  ),
                ),
              ),
          ],
        ),
      ),
    );

    return TweenAnimationBuilder<double>(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 190),
        curve: Curves.easeOutCubic,
        tween: Tween(
            begin: m.pending ||
                    DateTime.now().difference(m.createdAt).abs() <
                        const Duration(seconds: 2)
                ? 0.0
                : 1.0,
            end: 1.0),
        builder: (_, v, child) => Transform.translate(
            offset: Offset((mine ? 10 : -10) * (1 - v), 12 * (1 - v)),
            child: Opacity(opacity: v, child: child)),
        child: m.deleted || m.pending || m.failed
            ? content
            : _ReplyDrag(onReply: widget.onReply, child: content));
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
            if (!widget.mine && widget.message.kind == 'text')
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

/// Cap the drag so a reply never slides a whole message offscreen.
class _ReplyDrag extends StatefulWidget {
  const _ReplyDrag({required this.child, required this.onReply});
  final Widget child;
  final VoidCallback onReply;
  @override
  State<_ReplyDrag> createState() => _ReplyDragState();
}

class _ReplyDragState extends State<_ReplyDrag>
    with SingleTickerProviderStateMixin {
  late final offset = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 175));
  @override
  void dispose() {
    offset.dispose();
    super.dispose();
  }

  void reset() {
    if (MediaQuery.disableAnimationsOf(context)) {
      offset.reset();
    } else {
      offset.animateBack(0, curve: Curves.easeOutCubic);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sign = Directionality.of(context) == TextDirection.ltr ? 1 : -1;
    return GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragStart: (_) => offset.stop(),
        onHorizontalDragUpdate: (details) {
          final before = offset.value;
          offset.value =
              (before + sign * details.delta.dx / 68).clamp(0.0, 1.0);
          if (before < .72 && offset.value >= .72) {
            HapticFeedback.selectionClick();
          }
        },
        onHorizontalDragCancel: reset,
        onHorizontalDragEnd: (_) {
          if (offset.value >= .72) widget.onReply();
          reset();
        },
        child: AnimatedBuilder(
            animation: offset,
            child: widget.child,
            builder: (_, child) =>
                Stack(alignment: AlignmentDirectional.centerStart, children: [
                  if (offset.value > 0)
                    Transform.scale(
                        scale: offset.value,
                        child: CircleAvatar(
                            radius: 18,
                            backgroundColor: Theme.of(context)
                                .colorScheme
                                .surfaceContainerHighest,
                            child: Icon(Icons.reply_rounded,
                                color: Theme.of(context).colorScheme.primary))),
                  Transform.translate(
                      offset: Offset(sign * 68 * offset.value, 0), child: child)
                ])));
  }
}
