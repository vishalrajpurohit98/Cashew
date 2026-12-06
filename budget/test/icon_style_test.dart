import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// The app ships only the Rounded Material Symbols font
// (third_party/material_symbols_icons). An Outlined (Symbols.name) or Sharp
// (Symbols.name_sharp) icon would show as an empty box, so use
// Symbols.name_rounded everywhere.
void main() {
  test("only Rounded Material Symbols are used", () {
    RegExp symbol = RegExp(r"Symbols\.([a-z0-9_]+)");
    List<String> wrong = [];
    for (FileSystemEntity file in Directory("lib").listSync(recursive: true)) {
      if (file is! File || !file.path.endsWith(".dart")) continue;
      List<String> lines = file.readAsLinesSync();
      for (int i = 0; i < lines.length; i++) {
        for (RegExpMatch match in symbol.allMatches(lines[i])) {
          String name = match.group(1)!;
          if (!name.endsWith("_rounded"))
            wrong.add("${file.path}:${i + 1} Symbols.$name");
        }
      }
    }
    expect(wrong, isEmpty,
        reason: "Use the _rounded version of these icons:\n" + wrong.join("\n"));
  });
}
