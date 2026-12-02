import 'dart:math';
import 'dart:typed_data';

import 'package:budget/struct/firebaseSyncTransport.dart';
import 'package:budget/struct/syncSnapshot.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

// Exercises the upload/download logic of the manual sync against an in-memory
// Firestore. Small chunk sizes are used so a "database" spans many chunks.
void main() {
  Uint8List randomBytes(int length, int seed) {
    Random random = Random(seed);
    return Uint8List.fromList(
        List<int>.generate(length, (_) => random.nextInt(256)));
  }

  late FakeFirebaseFirestore firestore;
  late CollectionReference<Map<String, dynamic>> devices;

  setUp(() {
    firestore = FakeFirebaseFirestore();
    devices = firestore.collection("users").doc("user1").collection("devices");
  });

  Future<Map<String, dynamic>?> details(String device) async {
    return (await devices.doc(device).get()).data();
  }

  Future<List<String>> chunkIds(String device) async {
    QuerySnapshot<Map<String, dynamic>> snapshot =
        await devices.doc(device).collection("chunks").get();
    return snapshot.docs.map((doc) => doc.id).toList()..sort();
  }

  Future<bool> upload(String device, Uint8List bytes,
      {int chunkSize = 1000, DateTime? time}) async {
    return await uploadSnapshot(
      devices.doc(device),
      await details(device),
      dbBytes: bytes,
      snapshotTime: time ?? DateTime(2026, 1, 1),
      deviceName: device,
      schemaVersion: 46,
      chunkSize: chunkSize,
    );
  }

  test('what one device uploads, another downloads unchanged', () async {
    Uint8List db = randomBytes(10500, 1);
    expect(await upload("phone", db), isTrue);

    Map<String, dynamic> phone = (await details("phone"))!;
    expect(phone["live"], "a");
    expect(phone["chunkCount"], greaterThan(5));
    expect(phone["sizeBytes"], db.length);
    expect(phone["updatedAt"], DateTime(2026, 1, 1).millisecondsSinceEpoch);
    expect((await chunkIds("phone")).length, phone["chunkCount"]);

    expect(await downloadSnapshot(devices.doc("phone"), phone), equals(db));
  });

  test('nothing is uploaded when the database did not change', () async {
    Uint8List db = randomBytes(3000, 2);
    expect(await upload("phone", db, time: DateTime(2026, 1, 1)), isTrue);
    expect(await upload("phone", db, time: DateTime(2026, 1, 2)), isFalse);
    // The upload time other devices compare against is untouched
    expect((await details("phone"))!["updatedAt"],
        DateTime(2026, 1, 1).millisecondsSinceEpoch);
  });

  test('uploads alternate slots and the previous copy stays intact', () async {
    Uint8List first = randomBytes(4000, 3);
    Uint8List second = randomBytes(4200, 4);
    await upload("phone", first);
    Map<String, dynamic> afterFirst = (await details("phone"))!;
    await upload("phone", second);
    Map<String, dynamic> afterSecond = (await details("phone"))!;

    expect(afterFirst["live"], "a");
    expect(afterSecond["live"], "b");
    expect(await downloadSnapshot(devices.doc("phone"), afterSecond),
        equals(second));
    // A device still holding the old details can finish its download
    expect(await downloadSnapshot(devices.doc("phone"), afterFirst),
        equals(first));
  });

  test('a smaller upload removes the leftover chunks of a larger one',
      () async {
    await upload("phone", randomBytes(9000, 5)); // slot a, large
    await upload("phone", randomBytes(9000, 6)); // slot b, large
    Uint8List small = randomBytes(1500, 7);
    await upload("phone", small); // slot a again, small

    Map<String, dynamic> phone = (await details("phone"))!;
    expect(phone["live"], "a");
    List<String> ids = await chunkIds("phone");
    int inA = ids.where((id) => id.startsWith("a_")).length;
    int inB = ids.where((id) => id.startsWith("b_")).length;
    expect(inA, phone["chunkCount"]);
    expect(inA, phone["counts"]["a"]);
    expect(inB, phone["counts"]["b"]);
    expect(inA, lessThan(inB));
    expect(await downloadSnapshot(devices.doc("phone"), phone), equals(small));
  });

  test('an interrupted upload is not visible and leaves nothing behind',
      () async {
    Uint8List good = randomBytes(3000, 8);
    await upload("phone", good);
    Map<String, dynamic> before = (await details("phone"))!;

    // Simulate an upload to slot b that died after the intent and a few
    // chunks were written, but before "live" was switched
    await devices.doc("phone").set({
      "counts": {"a": before["counts"]["a"], "b": 9}
    }, SetOptions(merge: true));
    for (int i = 0; i < 9; i++) {
      await devices
          .doc("phone")
          .collection("chunks")
          .doc(syncChunkId("b", i))
          .set({"d": Blob(randomBytes(100, 100 + i))});
    }

    // Other devices still get the last complete copy
    Map<String, dynamic> during = (await details("phone"))!;
    expect(during["live"], "a");
    expect(await downloadSnapshot(devices.doc("phone"), during), equals(good));

    // The next upload reuses slot b and clears what the failed one left
    Uint8List next = randomBytes(2000, 9);
    await upload("phone", next);
    Map<String, dynamic> after = (await details("phone"))!;
    expect(after["live"], "b");
    List<String> ids = await chunkIds("phone");
    expect(ids.where((id) => id.startsWith("b_")).length, after["chunkCount"]);
    expect(await downloadSnapshot(devices.doc("phone"), after), equals(next));
  });

  test('a device that never finished an upload is rejected', () async {
    await devices.doc("tablet").set({
      "name": "tablet",
      "counts": {"a": 3, "b": 0}
    });
    Map<String, dynamic> tablet = (await details("tablet"))!;
    expect(hasLiveSnapshot(tablet), isFalse);
    await expectLater(() => downloadSnapshot(devices.doc("tablet"), tablet),
        throwsA(isA<FirebaseSyncException>()));
  });

  test('missing or damaged chunks are reported, never returned as data',
      () async {
    Uint8List db = randomBytes(6000, 10);
    await upload("phone", db);
    Map<String, dynamic> phone = (await details("phone"))!;
    CollectionReference<Map<String, dynamic>> chunks =
        devices.doc("phone").collection("chunks");

    // The last chunk is gone
    String last = syncChunkId("a", (phone["chunkCount"] as int) - 1);
    Map<String, dynamic> lastData = (await chunks.doc(last).get()).data()!;
    await chunks.doc(last).delete();
    await expectLater(() => downloadSnapshot(devices.doc("phone"), phone),
        throwsA(isA<FirebaseSyncException>()));

    // The last chunk is cut short
    Uint8List lastBytes = (lastData["d"] as Blob).bytes;
    await chunks.doc(last).set({
      "d": Blob(Uint8List.sublistView(lastBytes, 0, lastBytes.length ~/ 2))
    });
    await expectLater(() => downloadSnapshot(devices.doc("phone"), phone),
        throwsA(isA<FirebaseSyncException>()));

    // A chunk in the middle has different content
    await chunks.doc(last).set(lastData);
    expect(await downloadSnapshot(devices.doc("phone"), phone), equals(db));
    await chunks
        .doc(syncChunkId("a", 1))
        .set({"d": Blob(randomBytes(1000, 11))});
    await expectLater(() => downloadSnapshot(devices.doc("phone"), phone),
        throwsA(isA<FirebaseSyncException>()));
  });

  test('devices do not see each other\'s chunks', () async {
    Uint8List phoneDb = randomBytes(2500, 12);
    Uint8List tabletDb = randomBytes(2500, 13);
    await upload("phone", phoneDb);
    await upload("tablet", tabletDb);
    expect(
        await downloadSnapshot(devices.doc("phone"), (await details("phone"))!),
        equals(phoneDb));
    expect(
        await downloadSnapshot(
            devices.doc("tablet"), (await details("tablet"))!),
        equals(tabletDb));
    expect((await devices.get()).docs.length, 2);
  });

  test('a real-sized database stays within Firestore document limits',
      () async {
    // 3 MB that does not compress
    Uint8List db = randomBytes(3 * 1024 * 1024, 14);
    await upload("phone", db, chunkSize: syncChunkSizeBytes);
    QuerySnapshot<Map<String, dynamic>> chunks =
        await devices.doc("phone").collection("chunks").get();
    expect(chunks.docs.length, greaterThanOrEqualTo(4));
    for (QueryDocumentSnapshot<Map<String, dynamic>> chunk in chunks.docs) {
      expect((chunk.data()["d"] as Blob).bytes.length,
          lessThan(1024 * 1024 - 2048));
    }
    expect(
        await downloadSnapshot(devices.doc("phone"), (await details("phone"))!),
        equals(db));
  });
}
