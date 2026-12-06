import 'dart:convert';
import 'dart:io';

import 'package:budget/struct/aiAssistant/aiTransactionParser.dart';
import 'package:budget/widgets/askInSearch.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';

Map<String, dynamic> _read(String name) => json.decode(
    File("assets/translations/generated/$name.json").readAsStringSync());

void main() {
  test("Hinglish has every English text, with the same placeholders", () {
    Map<String, dynamic> en = _read("en");
    Map<String, dynamic> hing = _read("en-Hing");
    expect(hing.keys.toSet(), en.keys.toSet());
    RegExp placeholder = RegExp(r"\{[^}]*\}");
    for (String key in en.keys) {
      List<String> a = placeholder
          .allMatches(en[key])
          .map((m) => m.group(0)!)
          .toList()
        ..sort();
      List<String> b = placeholder
          .allMatches(hing[key])
          .map((m) => m.group(0)!)
          .toList()
        ..sort();
      expect(b, a, reason: key);
      expect((hing[key] as String).trim(), isNotEmpty, reason: key);
    }
  });

  test("Hinglish is listed with a name", () {
    Map<String, dynamic> names = json
        .decode(File("assets/static/language-names.json").readAsStringSync());
    expect(names["en_Hing"], "Hinglish");
  });

  test("dates still format with the Hinglish locale", () async {
    await initializeDateFormatting();
    expect(DateFormat.yMMMM("en_Hing").format(DateTime(2026, 12, 6)),
        "December 2026");
  });

  test("AI reply language", () {
    expect(aiRepliesInHinglish("auto", "en_Hing"), true);
    expect(aiRepliesInHinglish("auto", "en"), false);
    expect(aiRepliesInHinglish("auto", "System"), false);
    expect(aiRepliesInHinglish("hinglish", "en"), true);
    expect(aiRepliesInHinglish("en", "en_Hing"), false);
    expect(aiLanguageInstruction(false), "");
    expect(aiLanguageInstruction(true), contains("Hinglish"));
    expect(aiLanguageInstruction(true), contains("Devanagari"));
  });

  test("search questions are recognised", () {
    expect(looksLikeQuestion("how much on Zomato since Diwali?"), true);
    expect(looksLikeQuestion("Zomato kitna kharch hua"), true);
    expect(looksLikeQuestion("zomato"), false);
    expect(looksLikeQuestion("swiggy 450"), false);
  });
}
