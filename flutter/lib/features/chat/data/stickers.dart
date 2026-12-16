import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/network/api_client.dart';
import '../../../core/providers.dart';

const telegramPrefix = 'tg:';
final _fileId = RegExp(r'^[a-zA-Z0-9_-]{1,512}$');

class StickerPack {
  StickerPack(this.name, this.title, this.ids);
  final String name, title;
  final List<String> ids;
  Map<String, dynamic> toJson() => {'name': name, 'title': title, 'ids': ids};
}

class StickerLibrary {
  final saved = <String>[];
  final packs = <StickerPack>[];

  StickerLibrary([String? raw]) {
    if (raw == null) return;
    final data = jsonDecode(raw) as Map;
    saved.addAll(List<String>.from(data['saved'] ?? []));
    for (final row in data['packs'] ?? []) {
      packs.add(StickerPack(
          row['name'], row['title'], List<String>.from(row['ids'])));
    }
    if (data['pack'] is List && (data['pack'] as List).isNotEmpty) {
      packs.add(StickerPack(
          '', data['title'] ?? 'Telegram', List<String>.from(data['pack'])));
    }
  }

  void add(String name, String title, List<String> ids) {
    final valid = ids.where(_fileId.hasMatch).toSet().toList();
    if (valid.isEmpty)
      throw const FormatException('This pack has no supported stickers.');
    packs.removeWhere((p) =>
        p.name.toLowerCase() == name.toLowerCase() ||
        (p.name.isEmpty && p.ids.any(valid.contains)));
    packs.insert(0, StickerPack(name, title, valid));
  }

  String encode() => jsonEncode({'saved': saved, 'packs': packs});
}

class StickerArt {
  StickerArt(this.bytes, this.vector);
  final Uint8List bytes;
  final bool vector;
}

final stickerCacheProvider =
    Provider((ref) => StickerCache(ref.watch(apiClientProvider)));

class StickerCache {
  StickerCache(this.api);
  final ApiClient api;
  final _cache = LinkedHashMap<String, StickerArt>();
  final _pending = <String, Future<StickerArt>>{};
  final _waiting = Queue<Completer<void>>();
  int _used = 0, _running = 0;

  Future<StickerArt> load(String id) {
    if (!_fileId.hasMatch(id))
      return Future.error(const FormatException('Invalid sticker'));
    final cached = _cache.remove(id);
    if (cached != null) {
      _cache[id] = cached;
      return Future.value(cached);
    }
    return _pending.putIfAbsent(
        id,
        () => _fetch(id).whenComplete(() {
              _pending.remove(id);
            }));
  }

  Future<StickerArt> _fetch(String id) async {
    if (_running >= 4) {
      final ready = Completer<void>();
      _waiting.add(ready);
      await ready.future;
    } else {
      _running++;
    }
    try {
      final response = await api.raw.post<List<int>>('/stickers/file',
          data: {'fileId': id},
          options: Options(responseType: ResponseType.bytes));
      final raw = response.data!;
      final value = StickerArt(
          raw is Uint8List ? raw : Uint8List.fromList(raw),
          response.headers
                  .value('content-type')
                  ?.startsWith('application/json') ==
              true);
      _cache[id] = value;
      _used += raw.length;
      while (_used > 12 * 1024 * 1024 || _cache.length > 96) {
        _used -= _cache.remove(_cache.keys.first)!.bytes.length;
      }
      return value;
    } finally {
      if (_waiting.isNotEmpty) {
        _waiting.removeFirst().complete();
      } else {
        _running--;
      }
    }
  }
}
