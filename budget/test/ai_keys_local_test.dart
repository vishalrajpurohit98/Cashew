import 'dart:convert';

import 'package:budget/struct/aiAssistant/aiAssistant.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/settings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

// AI keys must stay on the phone: never in the settings that go into backup
// files and the synced database.
void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({
      "userSettings": jsonEncode({"username": "Vishal", "theme": "system"}),
    });
    sharedPreferences = await SharedPreferences.getInstance();
  });

  test("keys are saved apart from the backed-up settings", () async {
    await AiSettings.setApiKey("groq", "gsk_example_secret");
    expect(AiSettings.apiKeyFor("groq"), "gsk_example_secret");
    expect(sharedPreferences.getString("userSettings"),
        isNot(contains("gsk_example_secret")));
  });

  test("secret-looking settings are left out of backups", () {
    String backup = settingsJsonForBackup(jsonEncode({
      "username": "Vishal",
      "aiApiKey_groq": "gsk_1",
      "geminiApiKey": "g_2",
      "githubToken": "t_3",
      "syncPassword": "p_4",
      "clientSecret": "s_5",
    }));
    Map<String, dynamic> kept = jsonDecode(backup);
    expect(kept.keys, ["username"]);
    for (String secret in ["gsk_1", "g_2", "t_3", "p_4", "s_5"])
      expect(backup, isNot(contains(secret)));
  });

  test("normal settings are untouched", () {
    String original =
        jsonEncode({"username": "Vishal", "monthlySpendingLimit": 20000});
    expect(jsonDecode(settingsJsonForBackup(original)),
        jsonDecode(original));
    expect(settingsJsonForBackup("not json"), "not json");
  });
}
