import 'dart:math';
import 'dart:typed_data';

import 'package:budget/struct/syncSnapshot.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Uint8List randomBytes(int length, int seed) {
    Random random = Random(seed);
    return Uint8List.fromList(
        List<int>.generate(length, (_) => random.nextInt(256)));
  }

  test('a snapshot survives being packed and unpacked', () {
    // Random data does not compress, so this spans several chunks
    Uint8List original = randomBytes(2 * 1024 * 1024 + 123, 1);
    List<Uint8List> chunks = packSnapshot(original);
    expect(chunks.length, greaterThan(2));
    expect(unpackSnapshot(chunks), equals(original));
  });

  test('every chunk fits in a Firestore document', () {
    List<Uint8List> chunks = packSnapshot(randomBytes(3 * 1024 * 1024, 2));
    for (Uint8List chunk in chunks) {
      // Firestore allows 1 MiB per document, including field names
      expect(chunk.length, lessThanOrEqualTo(syncChunkSizeBytes));
      expect(chunk.length, lessThan(1024 * 1024 - 1024));
    }
  });

  test('compressible data is stored compressed', () {
    Uint8List zeros = Uint8List(5 * 1024 * 1024);
    List<Uint8List> chunks = packSnapshot(zeros);
    expect(chunks.length, 1);
    expect(unpackSnapshot(chunks), equals(zeros));
  });

  test('an empty and a tiny database work', () {
    expect(unpackSnapshot(packSnapshot(Uint8List(0))), isEmpty);
    expect(unpackSnapshot(packSnapshot([1, 2, 3])), equals([1, 2, 3]));
  });

  test('a small chunk size splits and rejoins exactly', () {
    Uint8List original = randomBytes(1000, 3);
    List<Uint8List> chunks = packSnapshot(original, chunkSize: 64);
    expect(chunks.every((chunk) => chunk.length <= 64), isTrue);
    expect(unpackSnapshot(chunks), equals(original));
  });

  test('damaged or incomplete data is detected', () {
    Uint8List original = randomBytes(300 * 1024, 4);
    List<Uint8List> chunks = packSnapshot(original, chunkSize: 64 * 1024);
    expect(chunks.length, greaterThan(2));
    // A missing chunk: the decoder may not complain about cut off data, so
    // the checksum is what has to catch it (as the sync does)
    bool missingDetected = false;
    try {
      Uint8List result = unpackSnapshot(chunks.sublist(0, chunks.length - 1));
      missingDetected = result.length != original.length ||
          snapshotChecksum(result) != snapshotChecksum(original);
    } catch (e) {
      missingDetected = true;
    }
    expect(missingDetected, isTrue);
    // Chunks from two different uploads mixed together
    List<Uint8List> other =
        packSnapshot(randomBytes(300 * 1024, 5), chunkSize: 64 * 1024);
    List<Uint8List> mixed = [chunks[0], ...other.sublist(1)];
    bool detected = false;
    try {
      Uint8List result = unpackSnapshot(mixed);
      detected = snapshotChecksum(result) != snapshotChecksum(original);
    } catch (e) {
      detected = true;
    }
    expect(detected, isTrue);
  });

  test('checksum changes when the data changes', () {
    Uint8List a = randomBytes(1000, 6);
    Uint8List b = Uint8List.fromList(a)..[500] = (a[500] + 1) % 256;
    expect(snapshotChecksum(a), isNot(snapshotChecksum(b)));
    expect(snapshotChecksum(a), snapshotChecksum(Uint8List.fromList(a)));
  });

  test('chunk ids and slots', () {
    expect(syncChunkId("a", 0), "a_0000");
    expect(syncChunkId("b", 12), "b_0012");
    expect(otherSyncSlot(null), "a");
    expect(otherSyncSlot("a"), "b");
    expect(otherSyncSlot("b"), "a");
  });
}
