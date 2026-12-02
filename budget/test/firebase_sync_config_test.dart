import 'dart:convert';

import 'package:budget/struct/firebaseSyncConfig.dart';
import 'package:flutter_test/flutter_test.dart';

// A google-services.json shaped like the one the Firebase console produces
// (all values are made up)
Map<String, dynamic> sampleFile({List<Map<String, dynamic>>? clients}) {
  Map<String, dynamic> client(String package, String appId, String key) => {
        "client_info": {
          "mobilesdk_app_id": appId,
          "android_client_info": {"package_name": package}
        },
        "oauth_client": [],
        "api_key": [
          {"current_key": key}
        ],
        "services": {
          "appinvite_service": {"other_platform_oauth_client": []}
        }
      };
  return {
    "project_info": {
      "project_number": "123456789012",
      "project_id": "my-budget-sync",
      "storage_bucket": "my-budget-sync.firebasestorage.app"
    },
    "client": clients ??
        [
          client("com.budget.tracker_app",
              "1:123456789012:android:aaaaaaaaaaaaaaaaaaaaaa", "key-one")
        ],
    "configuration_version": "1"
  };
}

void main() {
  test('reads a google-services.json', () {
    FirebaseSyncConfig config = FirebaseSyncConfig.fromGoogleServicesJson(
        jsonEncode(sampleFile()),
        packageName: "com.budget.tracker_app");
    expect(config.projectId, "my-budget-sync");
    expect(config.appId, "1:123456789012:android:aaaaaaaaaaaaaaaaaaaaaa");
    expect(config.apiKey, "key-one");
    expect(config.messagingSenderId, "123456789012");
    expect(config.storageBucket, "my-budget-sync.firebasestorage.app");
  });

  test('tolerates pretty printing and surrounding whitespace', () {
    String pretty =
        "\n\n  " + JsonEncoder.withIndent("  ").convert(sampleFile()) + "\n ";
    expect(FirebaseSyncConfig.fromGoogleServicesJson(pretty).projectId,
        "my-budget-sync");
  });

  test('picks the app with the matching package name', () {
    Map<String, dynamic> file = sampleFile();
    Map<String, dynamic> other = jsonDecode(jsonEncode(file["client"][0]));
    other["client_info"]["mobilesdk_app_id"] = "1:1:android:other";
    other["client_info"]["android_client_info"]["package_name"] = "com.other";
    other["api_key"][0]["current_key"] = "key-other";
    file["client"] = [other, file["client"][0]];

    FirebaseSyncConfig matching = FirebaseSyncConfig.fromGoogleServicesJson(
        jsonEncode(file),
        packageName: "com.budget.tracker_app");
    expect(matching.apiKey, "key-one");

    // A different package name still works: the first app is used
    FirebaseSyncConfig fallback = FirebaseSyncConfig.fromGoogleServicesJson(
        jsonEncode(file),
        packageName: "com.not.listed");
    expect(fallback.apiKey, "key-other");
  });

  test('rejects things that are not a google-services.json', () {
    for (String bad in [
      "",
      "hello",
      "[]",
      "{}",
      '{"apiKey": "web-config", "projectId": "x"}',
      jsonEncode(sampleFile(clients: [])),
      jsonEncode(sampleFile()..["client"][0]["api_key"] = []), // no key
      jsonEncode(sampleFile()..["project_info"].remove("project_id")),
    ]) {
      expect(() => FirebaseSyncConfig.fromGoogleServicesJson(bad),
          throwsA(isA<FirebaseSyncConfigException>()),
          reason: bad);
    }
  });

  test('survives being saved and loaded', () {
    FirebaseSyncConfig config =
        FirebaseSyncConfig.fromGoogleServicesJson(jsonEncode(sampleFile()));
    FirebaseSyncConfig? loaded = FirebaseSyncConfig.decode(config.encode());
    expect(loaded, isNotNull);
    expect(loaded!.toJson(), config.toJson());
  });

  test('nothing usable saved means not set up', () {
    expect(FirebaseSyncConfig.decode(null), isNull);
    expect(FirebaseSyncConfig.decode(""), isNull);
    expect(FirebaseSyncConfig.decode("not json"), isNull);
    expect(FirebaseSyncConfig.decode("[]"), isNull);
    expect(FirebaseSyncConfig.decode('{"apiKey": "only-a-key"}'), isNull);
  });

  test('the in-app rules match firestore.rules', () {
    // Compared without comments and blank lines
    List<String> meaningful(String text) => text
        .split("\n")
        .map((line) => line.trim())
        .where((line) => line != "" && line.startsWith("//") == false)
        .toList();
    expect(meaningful(firebaseSyncSecurityRules), [
      "rules_version = '2';",
      "service cloud.firestore {",
      "match /databases/{database}/documents {",
      "match /users/{userId}/{document=**} {",
      "allow read, write: if request.auth != null && request.auth.uid == userId;",
      "}",
      "}",
      "}",
    ]);
  });
}
