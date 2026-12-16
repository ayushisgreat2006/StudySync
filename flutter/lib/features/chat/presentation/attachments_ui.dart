import 'package:flutter/material.dart';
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
