import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lottie/lottie.dart';
import '../../../core/providers.dart';
import '../data/attachments.dart';
import '../data/stickers.dart';

class StickerShelf extends ConsumerStatefulWidget {
  const StickerShelf({required this.onPicking, super.key});
  final ValueChanged<bool> onPicking;
  @override
  ConsumerState<StickerShelf> createState() => _StickerShelfState();
}

class _StickerShelfState extends ConsumerState<StickerShelf> {
  static const storage = FlutterSecureStorage(
      aOptions: AndroidOptions(encryptedSharedPreferences: true));

  String? key, error;
  bool busy = true, emojis = false;
  int selected = 0;
  final scroll = ScrollController();
  final tabs = ScrollController();
  var library = StickerLibrary();
  List<String> get saved => library.saved;

  @override
  void initState() {
    super.initState();
    run(() async {
      final user = await ref.read(secureStoreProvider).userId();
      if (user == null) throw const FormatException('Sign in to use stickers');
      key = 'stickers.v1.$user';
      library = StickerLibrary(await storage.read(key: key!));
    });
  }

  @override
  void dispose() {
    tabs.dispose();
    scroll.dispose();
    super.dispose();
  }

  Future<void> run(Future<void> Function() work) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await work();
    } on FormatException catch (e) {
      error = e.message;
    } catch (_) {
      error =
          'Could not load stickers. Check the pack link and server configuration.';
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> persist() => storage.write(key: key!, value: library.encode());

  Future<void> importPack() async {
    String link = '';
    final name = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
                scrollable: true,
                title: const Text('Import sticker pack'),
                content: TextField(
                    autofocus: true,
                    decoration:
                        const InputDecoration(hintText: 't.me/addstickers/…'),
                    onChanged: (v) => link = v,
                    onSubmitted: (v) => Navigator.pop(ctx, v)),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Cancel')),
                  FilledButton(
                      onPressed: () => Navigator.pop(ctx, link),
                      child: const Text('Import'))
                ]));
    if (name == null || !mounted) return;
    await run(() async {
      final pack = telegramPack(name);
      if (pack == null)
        throw const FormatException(
            'Paste a Telegram sticker pack link or name.');
      final data = await ref
          .read(apiClientProvider)
          .post('/stickers/import', body: {'setName': pack, 'animated': true});
      library.add(pack, data['title'], List<String>.from(data['stickers']));
      await persist();
      if (mounted) showSection(1);
    });
  }

  Future<void> create() async {
    final callback = widget.onPicking;
    callback(true);
    final file = await attachmentChannel.invokeMapMethod<String, dynamic>(
        'pick', {'mime': 'image/*'}).whenComplete(() => callback(false));
    if (file == null || !mounted) return;
    final bytes = await attachmentChannel.invokeMethod<Uint8List>(
        'sticker', file['bytes']);
    final value = base64Encode(bytes!);
    saved.remove(value);
    saved.insert(0, value);
    if (saved.length > 24) saved.removeLast();
    if (mounted) showSection(0);
    await persist();
  }

  static const _emoji =
      '😀 😃 😄 😁 😆 😅 😂 🤣 🥹 😊 😇 🙂 🙃 😉 😌 😍 🥰 😘 😋 😜 🤪 🤨 🧐 🤓 😎 🥳 😏 😒 😔 😭 😤 😡 🤯 😳 🥺 😱 😓 🤔 🤭 🫢 🤫 🤗 🫡 🫠 😴 😵‍💫 🤒 🤧 💀 👀 👋 🤚 ✌️ 🤞 🙌 🫶 🤝 👍 👎 👊 👏 🙏 💪 ✍️ ❤️ 🧡 💛 💚 💙 💜 🖤 🤍 💔 ❤️‍🔥 💕 💯 🔥 ✨ ⭐ 🌙 ☀️ 🌻 🍀 🐶 🐱 🐼 🍕 ☕ 🍫 🎂 🎉 🏆 🎧 🎯 💤 📚 📖 📝 💻 ⏰ ⏳ ✅ ❌ 💡 🚀';
  final offsets = <double>[];
  void showSection(int index) {
    setState(() {
      selected = index;
      emojis = false;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !scroll.hasClients || index >= offsets.length) return;
      scroll.animateTo(offsets[index].clamp(0, scroll.position.maxScrollExtent),
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic);
      revealTab(index);
    });
  }

  void revealTab(int index) {
    if (!tabs.hasClients) return;
    tabs.animateTo(
        (index * 112.0 - tabs.position.viewportDimension / 2 + 56)
            .clamp(0, tabs.position.maxScrollExtent),
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut);
  }

  Future<void> removePack(StickerPack pack) async {
    final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) =>
            AlertDialog(title: Text('Remove ${pack.title}?'), actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancel')),
              FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('Remove'))
            ]));
    if (ok != true || !mounted) return;
    await run(() async {
      library.packs.remove(pack);
      showSection(0);
      await persist();
    });
  }

  Widget stickerRows() {
    final groups = [StickerPack('', 'My stickers', saved), ...library.packs];
    final rows = <(int, int)>[];
    offsets.clear();
    double offset = 0;
    for (var i = 0; i < groups.length; i++) {
      offsets.add(offset);
      rows.add((i, -1));
      offset += 48;
      for (var start = 0; start < groups[i].ids.length; start += 4) {
        rows.add((i, start));
        offset += 86;
      }
    }
    return NotificationListener<ScrollUpdateNotification>(
        onNotification: (n) {
          if (n.depth == 0 && n.dragDetails != null) {
            final index =
                offsets.lastIndexWhere((y) => y <= n.metrics.pixels + 50);
            if (index >= 0 && index != selected) {
              setState(() => selected = index);
              revealTab(index);
            }
          }
          return false;
        },
        child: ListView.builder(
            controller: scroll,
            cacheExtent: 86,
            itemCount: rows.length,
            itemExtentBuilder: (i, _) => rows[i].$2 < 0 ? 48 : 86,
            itemBuilder: (context, i) {
              final (section, start) = rows[i];
              final pack = groups[section];
              if (start < 0) {
                return ListTile(
                    dense: true,
                    visualDensity: VisualDensity.compact,
                    title: Text(pack.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleSmall),
                    trailing: section == 0
                        ? TextButton.icon(
                            onPressed: busy ? null : () => run(create),
                            icon: const Icon(Icons.add),
                            label: const Text('Create'))
                        : IconButton(
                            tooltip: 'Remove pack',
                            icon: const Icon(Icons.delete_outline, size: 19),
                            onPressed: busy ? null : () => removePack(pack)));
              }
              return Row(children: [
                for (var j = start; j < start + 4; j++)
                  Expanded(
                      child: j >= pack.ids.length
                          ? const SizedBox()
                          : tile(pack.ids[j], section == 0))
              ]);
            }));
  }

  Widget tile(String id, bool local) {
    final payload = local ? id : '$telegramPrefix$id';
    return InkWell(
        onTap: busy
            ? null
            : () {
                HapticFeedback.selectionClick();
                Navigator.pop(context, payload);
              },
        onLongPress: local && !busy
            ? () => run(() async {
                  saved.remove(id);
                  await persist();
                })
            : null,
        child: Padding(
            padding: const EdgeInsets.all(5),
            child: StickerView(payload, size: 76)));
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final names = ['Mine', ...library.packs.map((p) => p.title)];
    final faces = _emoji.split(' ');
    return SafeArea(
        child: SizedBox(
            height: MediaQuery.sizeOf(context).height * .58,
            child: Column(children: [
              Row(children: [
                const SizedBox(width: 12),
                Expanded(
                    child: FittedBox(
                        alignment: Alignment.centerLeft,
                        fit: BoxFit.scaleDown,
                        child: SegmentedButton<bool>(
                            showSelectedIcon: false,
                            segments: const [
                              ButtonSegment(
                                  value: false, label: Text('Stickers')),
                              ButtonSegment(value: true, label: Text('Emoji'))
                            ],
                            selected: {emojis},
                            onSelectionChanged: (v) =>
                                setState(() => emojis = v.first)))),
                IconButton(
                    tooltip: 'Import Telegram pack',
                    onPressed: busy || key == null ? null : importPack,
                    icon: const Icon(Icons.add_box_outlined)),
                IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close)),
              ]),
              if (busy) const LinearProgressIndicator(minHeight: 2),
              if (error != null)
                Padding(
                    padding: const EdgeInsets.all(8),
                    child: Text(error!, style: TextStyle(color: colors.error))),
              if (!emojis) ...[
                SizedBox(
                    height: 52,
                    child: ListView.builder(
                        controller: tabs,
                        scrollDirection: Axis.horizontal,
                        itemExtent: 112,
                        itemCount: names.length,
                        itemBuilder: (context, i) => Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 4, vertical: 6),
                            child: Material(
                                color: selected == i
                                    ? colors.secondaryContainer
                                    : colors.surfaceContainerLow,
                                borderRadius: BorderRadius.circular(18),
                                child: InkWell(
                                    borderRadius: BorderRadius.circular(18),
                                    onTap: () => showSection(i),
                                    child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 8),
                                        child: Row(children: [
                                          if (i == 0)
                                            const Icon(Icons.star_outline,
                                                size: 18)
                                          else
                                            StickerView(
                                                '$telegramPrefix${library.packs[i - 1].ids.first}',
                                                size: 24,
                                                animate: false),
                                          const SizedBox(width: 4),
                                          Expanded(
                                              child: Text(names[i],
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: Theme.of(context)
                                                      .textTheme
                                                      .labelMedium)),
                                        ]))))))),
                const Divider(height: 1),
                Expanded(child: stickerRows()),
                if (library.packs.isEmpty && !busy)
                  TextButton(
                      onPressed: key == null ? null : importPack,
                      child: const Text('Import a Telegram sticker pack')),
              ] else
                Expanded(
                    child: GridView.builder(
                        padding: const EdgeInsets.all(8),
                        gridDelegate:
                            const SliverGridDelegateWithMaxCrossAxisExtent(
                                maxCrossAxisExtent: 56),
                        itemCount: faces.length,
                        itemBuilder: (ctx, i) => InkWell(
                            onTap: () =>
                                Navigator.pop(context, 'emoji:${faces[i]}'),
                            child: Center(
                                child: Text(faces[i],
                                    style: const TextStyle(fontSize: 26)))))),
            ])));
  }
}

class StickerView extends ConsumerStatefulWidget {
  const StickerView(this.payload,
      {this.size = 140, this.animate = true, super.key});
  final String payload;
  final double size;
  final bool animate;
  @override
  ConsumerState<StickerView> createState() => _StickerViewState();
}

class _StickerViewState extends ConsumerState<StickerView> {
  late Future<StickerArt> art;
  Future<StickerArt> load() {
    final value = widget.payload;
    if (value.startsWith(telegramPrefix))
      return ref
          .read(stickerCacheProvider)
          .load(value.substring(telegramPrefix.length));
    return Future.sync(() {
      if (value.length > 65536) throw const FormatException();
      return StickerArt(base64Decode(value), false);
    });
  }

  @override
  void initState() {
    super.initState();
    art = load();
  }

  @override
  void didUpdateWidget(StickerView old) {
    super.didUpdateWidget(old);
    if (old.payload != widget.payload) art = load();
  }

  @override
  Widget build(BuildContext context) {
    final animate = widget.animate && !MediaQuery.disableAnimationsOf(context);
    return SizedBox.square(
        dimension: widget.size,
        child: RepaintBoundary(
            child: FutureBuilder<StickerArt>(
                future: art,
                builder: (context, snapshot) {
                  if (snapshot.hasError)
                    return IconButton(
                        tooltip: 'Retry sticker',
                        onPressed: () => setState(() => art = load()),
                        icon: const Icon(Icons.refresh));
                  if (snapshot.connectionState != ConnectionState.done)
                    return const Center(
                        child: Icon(Icons.image_outlined, size: 18));
                  final value = snapshot.requireData;
                  Widget broken(BuildContext _, Object __, StackTrace? ___) =>
                      const Icon(Icons.broken_image_outlined);
                  if (value.vector)
                    return Lottie.memory(value.bytes,
                        backgroundLoading: true,
                        animate: animate,
                        repeat: animate,
                        frameRate: const FrameRate(24),
                        fit: BoxFit.contain,
                        errorBuilder: broken);
                  return TickerMode(
                      enabled: animate,
                      child: Image.memory(value.bytes,
                          cacheWidth: (widget.size * 2).round(),
                          semanticLabel: 'Sticker',
                          fit: BoxFit.contain,
                          errorBuilder: broken));
                })));
  }
}
