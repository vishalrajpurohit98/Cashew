import 'dart:typed_data';

import 'package:archive/archive.dart';

// Helpers that turn a database file into pieces small enough to be stored as
// Cloud Firestore documents, and back again.
//
// A Firestore document can hold at most 1 MiB, so the (gzip compressed)
// database is cut into chunks comfortably below that limit.

const int syncChunkSizeBytes = 700 * 1024;

int snapshotChecksum(List<int> bytes) {
  return getCrc32(bytes);
}

List<Uint8List> packSnapshot(List<int> dbBytes,
    {int chunkSize = syncChunkSizeBytes}) {
  if (chunkSize <= 0) throw ArgumentError("chunkSize must be positive");
  List<int>? compressed = GZipEncoder().encode(dbBytes);
  if (compressed == null) throw ("Could not compress the database");
  Uint8List packed = Uint8List.fromList(compressed);
  List<Uint8List> chunks = [];
  for (int offset = 0; offset < packed.length; offset += chunkSize) {
    int end = offset + chunkSize;
    if (end > packed.length) end = packed.length;
    chunks.add(Uint8List.sublistView(packed, offset, end));
  }
  return chunks;
}

Uint8List unpackSnapshot(List<List<int>> chunks) {
  BytesBuilder builder = BytesBuilder(copy: false);
  for (List<int> chunk in chunks) {
    builder.add(chunk);
  }
  return Uint8List.fromList(GZipDecoder().decodeBytes(builder.takeBytes()));
}

String syncChunkId(String slot, int index) {
  return slot + "_" + index.toString().padLeft(4, "0");
}

// Uploads alternate between two slots, so the copy other devices are reading
// is never overwritten while a new one is being written
String otherSyncSlot(String? slot) {
  return slot == "a" ? "b" : "a";
}
