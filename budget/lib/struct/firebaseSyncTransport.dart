import 'dart:async';
import 'dart:typed_data';

import 'package:budget/struct/syncSnapshot.dart';
import 'package:cloud_firestore/cloud_firestore.dart' as fs;

// Moves database snapshots to and from Cloud Firestore for the manual sync.
// This file only knows about Firestore documents, so it can be tested without
// the rest of the app (see test/firebase_sync_transport_test.dart).
//
// Layout, per signed-in user:
//   users/{uid}/devices/{deviceId}
//       name, live ("a" or "b"), chunkCount, counts {a, b}, updatedAt,
//       sizeBytes, crc, schemaVersion
//   users/{uid}/devices/{deviceId}/chunks/{a_0000, a_0001, ... b_0000, ...}
//       d: bytes
//
// A device's upload always goes to the slot that is NOT live, and "live" is
// switched only once every chunk has been written. Another device that is
// downloading at that moment keeps reading a complete, untouched copy.

const Duration syncNetworkTimeout = Duration(seconds: 90);

class FirebaseSyncException implements Exception {
  FirebaseSyncException(this.message);
  final String message;
  @override
  String toString() => message;
}

int syncIntOrZero(dynamic value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return 0;
}

DateTime syncDateFromMillis(dynamic value) {
  if (value is num) return DateTime.fromMillisecondsSinceEpoch(value.toInt());
  return DateTime(0);
}

bool hasLiveSnapshot(Map<String, dynamic>? details) {
  return details != null &&
      details["live"] is String &&
      syncIntOrZero(details["chunkCount"]) > 0;
}

Future<Uint8List> downloadSnapshot(
  fs.DocumentReference<Map<String, dynamic>> deviceDoc,
  Map<String, dynamic> details,
) async {
  if (hasLiveSnapshot(details) == false)
    throw FirebaseSyncException("This device has not finished an upload yet");
  String slot = details["live"];
  int chunkCount = syncIntOrZero(details["chunkCount"]);

  List<List<int>> chunks = [];
  for (int i = 0; i < chunkCount; i++) {
    fs.DocumentSnapshot<Map<String, dynamic>> chunk = await deviceDoc
        .collection("chunks")
        .doc(syncChunkId(slot, i))
        .get(const fs.GetOptions(source: fs.Source.server))
        .timeout(syncNetworkTimeout);
    dynamic data = chunk.data()?["d"];
    if (data is! fs.Blob)
      throw FirebaseSyncException(
          "Part of this device's data is missing, sync that device again");
    chunks.add(data.bytes);
  }

  Uint8List bytes;
  try {
    bytes = unpackSnapshot(chunks);
  } catch (e) {
    throw FirebaseSyncException(
        "This device's data could not be read, sync that device again");
  }
  // The decoder does not always notice cut off data, so always compare the
  // result with the size and checksum recorded by the device that uploaded it
  if (bytes.length != syncIntOrZero(details["sizeBytes"]) ||
      syncIntOrZero(details["crc"]) != snapshotChecksum(bytes))
    throw FirebaseSyncException(
        "This device's data changed while it was being downloaded, sync again");
  return bytes;
}

// Uploads [dbBytes] as this device's snapshot, unless the copy already in
// Firestore is identical. Returns true if something was uploaded.
//
// [currentDetails] is the device document as it is now (null if this device
// never uploaded). [snapshotTime] must be a moment BEFORE [dbBytes] was read.
Future<bool> uploadSnapshot(
  fs.DocumentReference<Map<String, dynamic>> deviceDoc,
  Map<String, dynamic>? currentDetails, {
  required Uint8List dbBytes,
  required DateTime snapshotTime,
  required String deviceName,
  required int schemaVersion,
  int chunkSize = syncChunkSizeBytes,
  void Function(double fraction)? onProgress,
}) async {
  int checksum = snapshotChecksum(dbBytes);

  if (hasLiveSnapshot(currentDetails) &&
      currentDetails!["crc"] != null &&
      syncIntOrZero(currentDetails["crc"]) == checksum &&
      syncIntOrZero(currentDetails["sizeBytes"]) == dbBytes.length) {
    return false;
  }

  List<Uint8List> chunks = packSnapshot(dbBytes, chunkSize: chunkSize);
  String? liveSlot =
      currentDetails?["live"] is String ? currentDetails!["live"] : null;
  String slot = otherSyncSlot(liveSlot);
  dynamic currentCounts = currentDetails?["counts"];
  Map<String, int> counts = {
    "a": syncIntOrZero(currentCounts is Map ? currentCounts["a"] : null),
    "b": syncIntOrZero(currentCounts is Map ? currentCounts["b"] : null),
  };
  int previousCountInSlot = counts[slot] ?? 0;

  // Record how many chunks this slot may hold before writing them, so an
  // interrupted upload never leaves chunks behind that nobody knows about
  if (chunks.length > previousCountInSlot) {
    counts[slot] = chunks.length;
    await deviceDoc.set(
      {"counts": counts, "name": deviceName},
      fs.SetOptions(merge: true),
    ).timeout(syncNetworkTimeout);
  }

  fs.CollectionReference<Map<String, dynamic>> chunksCollection =
      deviceDoc.collection("chunks");
  for (int i = 0; i < chunks.length; i++) {
    await chunksCollection
        .doc(syncChunkId(slot, i))
        .set({"d": fs.Blob(chunks[i])}).timeout(syncNetworkTimeout);
    if (onProgress != null) onProgress((i + 1) / chunks.length);
  }

  // Remove what is left over from an earlier, larger upload to this slot
  for (int i = chunks.length; i < (counts[slot] ?? 0); i++) {
    await chunksCollection
        .doc(syncChunkId(slot, i))
        .delete()
        .timeout(syncNetworkTimeout);
  }
  counts[slot] = chunks.length;

  // Switching "live" is what makes the new copy visible to other devices
  await deviceDoc.set(
    {
      "name": deviceName,
      "live": slot,
      "chunkCount": chunks.length,
      "counts": counts,
      "updatedAt": snapshotTime.millisecondsSinceEpoch,
      "sizeBytes": dbBytes.length,
      "crc": checksum,
      "schemaVersion": schemaVersion,
    },
    fs.SetOptions(merge: true),
  ).timeout(syncNetworkTimeout);
  return true;
}
