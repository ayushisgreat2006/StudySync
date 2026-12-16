import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/providers.dart';
import '../data/attachments.dart';

class AttachmentTile extends StatefulWidget {
  const AttachmentTile(this.data, this.color, {super.key});
  final String? data;
  final Color color;
  @override
  State<AttachmentTile> createState() => _AttachmentTileState();
}

class _AttachmentTileState extends State<AttachmentTile> {
  bool loading = false;
  Future<void> open(Attachment file) async {
    setState(() => loading = true);
    try {
      final bytes = await file.download();
      if (!mounted) return;
      if (file.mime.startsWith('image/')) {
        await showDialog<void>(
            context: context,
            builder: (context) => Dialog.fullscreen(
                child: Scaffold(
                    appBar: AppBar(title: Text(file.name)),
                    body: Center(
                        child: InteractiveViewer(
                            maxScale: 5,
                            child: Image.memory(bytes,
                                cacheWidth: 1600,
                                errorBuilder: (_, __, ___) =>
                                    const Text('Unsupported image')))))));
      } else {
        await attachmentChannel
            .invokeMethod('open', {'bytes': bytes, 'mime': file.mime});
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Unable to open this file. Tap to retry.')));
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final file = Attachment.parse(widget.data);
    if (file == null) {
      return Text('File unavailable', style: TextStyle(color: widget.color));
    }
    final icon = switch (file.mime.split('/').first) {
      'image' => Icons.photo_outlined,
      'audio' => Icons.headphones_rounded,
      'video' => Icons.play_circle_outline,
      _ => Icons.description_outlined
    };
    return GestureDetector(
        onTap: loading ? null : () => open(file),
        child: Row(children: [
          SizedBox.square(
              dimension: 36,
              child: loading
                  ? CircularProgressIndicator(color: widget.color)
                  : Icon(icon, size: 32, color: widget.color)),
          const SizedBox(width: 10),
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text(file.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontWeight: FontWeight.w600, color: widget.color)),
                Text('${(file.size / 1024).ceil()} KB · Open',
                    style: TextStyle(fontSize: 12, color: widget.color)),
              ]))
        ]));
  }
}

class StickerShelf extends ConsumerStatefulWidget {
  const StickerShelf({required this.onPicking, super.key});
  final ValueChanged<bool> onPicking;
  @override
  ConsumerState<StickerShelf> createState() => _StickerShelfState();
}

class _StickerShelfState extends ConsumerState<StickerShelf> {
  static const storage = FlutterSecureStorage(
      aOptions: AndroidOptions(encryptedSharedPreferences: true));
  final input = TextEditingController();
  String? key, error;
  bool busy = true;
  List<String> saved = [], pack = [];
  String title = 'Telegram';
  int page = 0;
  final previews = <String, Future<Uint8List>>{};

  @override
  void initState() {
    super.initState();
    run(() async {
      final user = await ref.read(secureStoreProvider).userId();
      if (user == null) throw const FormatException('Sign in to use stickers');
      key = 'stickers.v1.$user';
      final raw = await storage.read(key: key!);
      if (raw != null) {
        final data = jsonDecode(raw);
        saved = List<String>.from(data['saved']);
        pack = List<String>.from(data['pack']);
        title = data['title'];
      }
    });
  }

  @override
  void dispose() {
    input.dispose();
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

  Future<void> persist() => storage.write(
      key: key!,
      value: jsonEncode({'saved': saved, 'pack': pack, 'title': title}));

  Future<void> importPack() async {
    final name = telegramPack(input.text);
    if (name == null) {
      throw const FormatException(
          'Paste a t.me/addstickers link or pack name.');
    }
    final data = await ref
        .read(apiClientProvider)
        .post('/stickers/import', body: {'setName': name});
    final ids = List<String>.from(data['stickers']);
    if (ids.isEmpty) {
      throw const FormatException('This pack has no static stickers.');
    }
    title = data['title'];
    pack = ids;
    page = 0;
    previews.clear();
    input.clear();
    await persist();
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
    saved = [value, ...saved.where((s) => s != value)].take(24).toList();
    await persist();
  }

  Future<Uint8List> preview(String id) async {
    final result = await ref.read(apiClientProvider).raw.post<List<int>>(
        '/stickers/file',
        data: {'fileId': id},
        options: Options(responseType: ResponseType.bytes));
    return Uint8List.fromList(result.data!);
  }

  Widget grid(List<Widget> cells) => GridView.count(
      crossAxisCount: 4,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      children: cells);
  Widget tile(Uint8List bytes, {bool local = false}) => InkWell(
      onTap: busy
          ? null
          : () => run(() async {
                final sticker = local
                    ? bytes
                    : await attachmentChannel.invokeMethod<Uint8List>(
                        'sticker', bytes);
                if (mounted) Navigator.pop(context, base64Encode(sticker!));
              }),
      onLongPress: local && !busy
          ? () => run(() async {
                saved.remove(base64Encode(bytes));
                await persist();
              })
          : null,
      child: Padding(
          padding: const EdgeInsets.all(5),
          child: Image.memory(bytes,
              cacheWidth: 160,
              errorBuilder: (_, __, ___) =>
                  const Icon(Icons.broken_image_outlined))));

  @override
  Widget build(BuildContext context) {
    return SafeArea(
        child: Padding(
            padding: EdgeInsets.only(
                bottom: MediaQuery.viewInsetsOf(context).bottom),
            child: SizedBox(
                height: MediaQuery.sizeOf(context).height * .63,
                child: ListView(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    children: [
                      Row(children: [
                        Text('Stickers',
                            style: Theme.of(context).textTheme.titleLarge),
                        const Spacer(),
                        TextButton.icon(
                            onPressed:
                                busy || key == null ? null : () => run(create),
                            icon:
                                const Icon(Icons.add_photo_alternate_outlined),
                            label: const Text('Create'))
                      ]),
                      if (busy) const LinearProgressIndicator(),
                      if (error != null) Text(error!),
                      if (saved.isNotEmpty) ...[
                        const Text('My stickers · Hold to remove'),
                        grid([
                          for (final s in saved)
                            tile(base64Decode(s), local: true)
                        ])
                      ],
                      const SizedBox(height: 12),
                      TextField(
                          controller: input,
                          decoration: InputDecoration(
                              hintText: 'Telegram pack link',
                              suffixIcon: IconButton(
                                  tooltip: 'Import static pack',
                                  onPressed: busy || key == null
                                      ? null
                                      : () => run(importPack),
                                  icon: const Icon(Icons.arrow_forward)))),
                      const SizedBox(height: 8),
                      if (pack.isEmpty)
                        const Text(
                            'Import a static pack with a t.me/addstickers link. A new pack replaces the previous import.'),
                      if (pack.isNotEmpty) ...[
                        Row(children: [
                          Expanded(
                              child: Text(title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis)),
                          IconButton(
                              onPressed: page == 0
                                  ? null
                                  : () => setState(() {
                                        page--;
                                        previews.clear();
                                      }),
                              icon: const Icon(Icons.chevron_left)),
                          Text('${page + 1}/${(pack.length / 8).ceil()}'),
                          IconButton(
                              onPressed: (page + 1) * 8 >= pack.length
                                  ? null
                                  : () => setState(() {
                                        page++;
                                        previews.clear();
                                      }),
                              icon: const Icon(Icons.chevron_right))
                        ]),
                        grid([
                          for (final id in pack.skip(page * 8).take(8))
                            FutureBuilder<Uint8List>(
                                key: ValueKey(id),
                                future:
                                    previews.putIfAbsent(id, () => preview(id)),
                                builder: (_, snapshot) {
                                  if (snapshot.hasError) {
                                    return IconButton(
                                        onPressed: () =>
                                            setState(() => previews.remove(id)),
                                        icon: const Icon(Icons.refresh));
                                  }
                                  if (!snapshot.hasData) {
                                    return const Center(
                                        child: Icon(Icons.more_horiz));
                                  }
                                  return tile(snapshot.data!);
                                })
                        ])
                      ]
                    ]))));
  }
}
