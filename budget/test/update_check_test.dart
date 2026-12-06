import 'package:budget/struct/updateCheck.dart';
import 'package:flutter_test/flutter_test.dart';

String release({List<String> apks = const [], String tag = "build-64"}) => '''
{
  "tag_name": "$tag",
  "name": "Kharcha 5.4.3 (build 64)",
  "html_url": "https://github.com/vishalrajpurohit98/Cashew/releases/tag/$tag",
  "published_at": "2026-12-06T04:00:00Z",
  "assets": [
    ${apks.map((name) => '{"name": "$name", "browser_download_url": "https://example.com/$name"}').join(",")}
  ]
}
''';

void main() {
  test("picks the APK for the phone's chip", () {
    String body = release(apks: [
      "kharcha-5.4.3-build64-arm32.apk",
      "kharcha-5.4.3-build64-arm64.apk",
      "kharcha-5.4.3-build64-x86_64.apk",
    ]);
    AvailableUpdate? update =
        parseLatestRelease(body, abis: ["arm64-v8a", "armeabi-v7a"]);
    expect(update?.build, 64);
    expect(update?.apkName, "kharcha-5.4.3-build64-arm64.apk");
    expect(parseLatestRelease(body, abis: ["armeabi-v7a"])?.apkName,
        "kharcha-5.4.3-build64-arm32.apk");
    expect(parseLatestRelease(body, abis: ["x86_64"])?.apkName,
        "kharcha-5.4.3-build64-x86_64.apk");
  });

  test("older releases with one APK still work", () {
    AvailableUpdate? update = parseLatestRelease(
        release(apks: ["kharcha-5.4.3-build60.apk"]),
        abis: ["arm64-v8a"]);
    expect(update?.apkName, "kharcha-5.4.3-build60.apk");
  });

  test("no APK falls back to the release page", () {
    AvailableUpdate? update = parseLatestRelease(release(), abis: ["arm64-v8a"]);
    expect(update?.apkUrl, isNull);
    expect(update?.pageUrl, contains("/releases/tag/build-64"));
  });

  test("ignores answers that are not our releases", () {
    expect(parseLatestRelease('{"message": "Not Found"}'), isNull);
    expect(parseLatestRelease(release(tag: "v1.0")), isNull);
    expect(parseLatestRelease("not json"), isNull);
  });

  test("newer by build number, or by time for other builds", () {
    AvailableUpdate update = parseLatestRelease(release())!;
    expect(isUpdateNewer(update, buildNumber: 63), true);
    expect(isUpdateNewer(update, buildNumber: 64), false);
    // Published 2026-12-06 04:00 UTC
    int beforeByHours = DateTime.utc(2026, 12, 6, 1).millisecondsSinceEpoch ~/ 1000;
    int justBefore = DateTime.utc(2026, 12, 6, 3, 50).millisecondsSinceEpoch ~/ 1000;
    expect(isUpdateNewer(update, buildNumber: 0, builtAt: beforeByHours), true);
    // The release of the same code is published a little after it is built
    expect(isUpdateNewer(update, buildNumber: 0, builtAt: justBefore), false);
    // Unknown build: never nag
    expect(isUpdateNewer(update, buildNumber: 0, builtAt: 0), false);
  });

  test("reads the release notes", () {
    String body = """## What's new

<!-- notes -->
- **Clean up Google code, per-chip APKs**
  - One APK per chip type (`arm64`)
  - Update check in About
- **AI on Home**
<!-- /notes -->

## Install
- **arm64**: almost every phone.""";
    expect(releaseNotesFromBody(body), [
      "• Clean up Google code, per-chip APKs",
      "   – One APK per chip type (arm64)",
      "   – Update check in About",
      "• AI on Home",
    ]);
    expect(releaseNotesFromBody("Android app built from commit abc."), isEmpty);
    expect(releaseNotesFromBody(null), isEmpty);
  });

  test("notes come through from the release", () {
    String body = release().replaceFirst('"assets"',
        '"body": "<!-- notes -->\\n- **Widget**\\n<!-- /notes -->", "assets"');
    expect(parseLatestRelease(body)?.notes, ["• Widget"]);
  });
}
