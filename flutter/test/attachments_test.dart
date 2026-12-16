import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:studysync/features/chat/data/attachments.dart';

void main() {
  test('pack links and names resolve without accepting arbitrary URLs', () {
    expect(telegramPack('https://t.me/addstickers/Study_42'), 'Study_42');
    expect(telegramPack('Study_42'), 'Study_42');
    expect(telegramPack('https://other.example/addstickers/pack'), isNull);
    expect(telegramPack('../pack'), isNull);
  });
  test('binary attachment round trip and modified ciphertext rejection', () {
    final key = randomSecret(32), nonce = randomSecret(12);
    final plain = Uint8List.fromList(List.generate(8193, (i) => i % 256));
    final cipher =
        transformFile((bytes: plain, key: key, nonce: nonce, encrypt: true));
    expect(cipher.length, plain.length + 16);
    expect(
        transformFile((bytes: cipher, key: key, nonce: nonce, encrypt: false)),
        plain);
    cipher[100] ^= 1;
    expect(
        () => transformFile(
            (bytes: cipher, key: key, nonce: nonce, encrypt: false)),
        throwsA(anything));
  });
  test('download descriptors enforce the signed upload host and file limit',
      () {
    Attachment? parse(String host, int size) => Attachment.parse(Attachment(
            'a',
            'audio/mp4',
            'https://$host/demo/raw/upload/v123/data',
            randomSecret(32),
            randomSecret(12),
            size)
        .encode());
    expect(parse('res.cloudinary.com', 123)?.name, 'a');
    expect(parse('res.cloudinary.com.example', 123), isNull);
    expect(parse('res.cloudinary.com', maxUpload + 1), isNull);
  });
}
