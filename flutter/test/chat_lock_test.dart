import 'package:flutter_test/flutter_test.dart';
import 'package:studysync/features/pair/data/pair_repository.dart';

void main() {
  test('chat stays locked below the minimum', () {
    final ChatLock lock = ChatLock.fromJson(<String, dynamic>{
      'unlocked': false,
      'minMinutes': 180,
      'todaySeconds': 4800,
      'remainingSeconds': 6000,
      'paired': true,
    });
    expect(lock.unlocked, isFalse);
    expect(lock.progress, closeTo(4800 / 10800, 0.001));
  });

  test('chat unlocks at exactly the minimum', () {
    final ChatLock lock = ChatLock.fromJson(<String, dynamic>{
      'unlocked': true,
      'minMinutes': 60,
      'todaySeconds': 3600,
      'remainingSeconds': 0,
      'paired': true,
    });
    expect(lock.unlocked, isTrue);
    expect(lock.progress, 1.0);
  });

  test('a zero minimum never blocks and progress caps at 1', () {
    const ChatLock lock = ChatLock(
      unlocked: true,
      minMinutes: 0,
      todaySeconds: 0,
      remainingSeconds: 0,
      paired: true,
    );
    expect(lock.progress, 1.0);
  });

  test('progress never goes past the ring', () {
    const ChatLock lock = ChatLock(
      unlocked: true,
      minMinutes: 60,
      todaySeconds: 99999,
      remainingSeconds: 0,
      paired: true,
    );
    expect(lock.progress, 1.0);
  });
}
