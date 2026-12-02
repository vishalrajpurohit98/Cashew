import 'dart:convert';

// The details of YOUR Firebase project that the manual sync connects to.
//
// They are read from the google-services.json that the Firebase console
// gives you, which can be imported inside the app (More > Sync). Nothing
// needs to be built into the app.

const String firebaseSyncConfigKey = "firebaseSyncConfig";

// Paste this into Firebase console > Firestore Database > Rules.
// Keep in step with firestore.rules.
const String firebaseSyncSecurityRules = """rules_version = '2';
service cloud.firestore {
  match /databases/{database}/documents {
    match /users/{userId}/{document=**} {
      allow read, write: if request.auth != null && request.auth.uid == userId;
    }
  }
}
""";

class FirebaseSyncConfigException implements Exception {
  FirebaseSyncConfigException(this.message);
  final String message;
  @override
  String toString() => message;
}

class FirebaseSyncConfig {
  FirebaseSyncConfig({
    required this.apiKey,
    required this.appId,
    required this.projectId,
    required this.messagingSenderId,
    this.storageBucket,
  });

  final String apiKey;
  final String appId;
  final String projectId;
  final String messagingSenderId;
  final String? storageBucket;

  Map<String, dynamic> toJson() => {
        "apiKey": apiKey,
        "appId": appId,
        "projectId": projectId,
        "messagingSenderId": messagingSenderId,
        "storageBucket": storageBucket,
      };

  String encode() => jsonEncode(toJson());

  // Reads what encode() produced. Returns null if there is nothing usable.
  static FirebaseSyncConfig? decode(String? stored) {
    if (stored == null || stored.trim() == "") return null;
    try {
      dynamic json = jsonDecode(stored);
      if (json is! Map) return null;
      FirebaseSyncConfig config = FirebaseSyncConfig(
        apiKey: (json["apiKey"] ?? "").toString(),
        appId: (json["appId"] ?? "").toString(),
        projectId: (json["projectId"] ?? "").toString(),
        messagingSenderId: (json["messagingSenderId"] ?? "").toString(),
        storageBucket: json["storageBucket"]?.toString(),
      );
      if (config.apiKey == "" || config.appId == "" || config.projectId == "")
        return null;
      return config;
    } catch (e) {
      return null;
    }
  }

  // Reads the contents of a google-services.json file.
  // If the file lists several Android apps, the one matching [packageName]
  // is used, otherwise the first.
  static FirebaseSyncConfig fromGoogleServicesJson(
    String contents, {
    String? packageName,
  }) {
    dynamic json;
    try {
      json = jsonDecode(contents.trim());
    } catch (e) {
      throw FirebaseSyncConfigException(
          "That is not a google-services.json file. Download it again from the Firebase console.");
    }
    if (json is! Map || json["project_info"] is! Map || json["client"] is! List)
      throw FirebaseSyncConfigException(
          "That is not a google-services.json file. Download it again from the Firebase console.");

    Map projectInfo = json["project_info"];
    List clients =
        (json["client"] as List).where((client) => client is Map).toList();
    if (clients.isEmpty)
      throw FirebaseSyncConfigException(
          "This file has no Android app in it. Add an Android app in the Firebase console and download the file again.");

    String? packageOf(dynamic client) {
      dynamic info = client["client_info"];
      dynamic android = info is Map ? info["android_client_info"] : null;
      dynamic name = android is Map ? android["package_name"] : null;
      return name is String ? name : null;
    }

    dynamic client = clients.first;
    for (dynamic candidate in clients) {
      if (packageName != null && packageOf(candidate) == packageName) {
        client = candidate;
        break;
      }
    }

    dynamic clientInfo = client["client_info"];
    String appId = (clientInfo is Map ? clientInfo["mobilesdk_app_id"] : null)
            ?.toString() ??
        "";
    String apiKey = "";
    dynamic apiKeys = client["api_key"];
    if (apiKeys is List) {
      for (dynamic entry in apiKeys) {
        if (entry is Map && (entry["current_key"] ?? "").toString() != "") {
          apiKey = entry["current_key"].toString();
          break;
        }
      }
    }
    String projectId = (projectInfo["project_id"] ?? "").toString();
    String projectNumber = (projectInfo["project_number"] ?? "").toString();

    if (appId == "" || apiKey == "" || projectId == "")
      throw FirebaseSyncConfigException(
          "This google-services.json is incomplete. Download it again from the Firebase console.");

    return FirebaseSyncConfig(
      apiKey: apiKey,
      appId: appId,
      projectId: projectId,
      messagingSenderId: projectNumber,
      storageBucket: projectInfo["storage_bucket"]?.toString(),
    );
  }
}
