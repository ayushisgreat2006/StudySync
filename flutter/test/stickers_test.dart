import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studysync/features/chat/data/stickers.dart';
import 'package:studysync/features/chat/presentation/sticker_shelf.dart';

class _Cache extends Fake implements StickerCache {
  @override
  Future<StickerArt> load(String id) async => StickerArt(
      Uint8List.fromList(base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=')),
      false);
}

void main() {
  test(
      'migrates existing import and custom stickers and updates a pack in place',
      () {
    final lib = StickerLibrary(jsonEncode({
      'saved': ['pic'],
      'pack': ['one'],
      'title': 'Original'
    }));
    lib.add('Cats', 'Cats', ['two', 'two']);
    expect(lib.packs.length, 2);
    lib.add('cats', 'New cats', ['three']);
    final restored = StickerLibrary(lib.encode());
    expect(restored.saved, ['pic']);
    expect(restored.packs.map((p) => p.title), ['New cats', 'Original']);
    expect(restored.packs.first.ids, ['three']);
    expect(() => lib.add('Bad', 'Bad', ['../file']), throwsFormatException);
  });

  testWidgets(
      'horizontal pack navigation jumps down the vertical list and returns a compact sticker',
      (tester) async {
    tester.view.physicalSize = const Size(340, 650);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final lib = StickerLibrary();
    for (int i = 0; i < 6; i++) {
      lib.add('p$i', 'Pack $i', List.generate(24, (j) => '${i}_$j'));
    }
    FlutterSecureStorage.setMockInitialValues(
        {'ss.user_id': 'me', 'stickers.v1.me': lib.encode()});
    String? result;
    await tester.pumpWidget(ProviderScope(
        overrides: [stickerCacheProvider.overrideWithValue(_Cache())],
        child: MaterialApp(
            home: Scaffold(
                body: Builder(
                    builder: (ctx) => TextButton(
                        onPressed: () async {
                          result = await showModalBottomSheet<String>(
                              context: ctx,
                              isScrollControlled: true,
                              builder: (_) => StickerShelf(onPicking: (_) {}));
                        },
                        child: const Text('Open')))))));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('My stickers'), findsOneWidget);
    await tester.drag(find.text('Mine'), const Offset(-550, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pack 0').first);
    await tester.pumpAndSettle();
    expect(find.text('Pack 0'), findsNWidgets(2));
    await tester.tap(find.byWidgetPredicate(
        (w) => w is StickerView && w.payload == 'tg:0_1' && w.animate));
    await tester.pumpAndSettle();
    expect(result, 'tg:0_1');
  });
}
