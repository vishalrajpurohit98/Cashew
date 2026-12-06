import 'dart:convert';

import 'package:budget/colors.dart';
import 'package:budget/functions.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/navigationFramework.dart';
import 'package:budget/widgets/openPopup.dart';
import 'package:budget/widgets/globalSnackbar.dart';
import 'package:budget/widgets/openSnackbar.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

// "New version available": the Android app checks the GitHub releases of
// this repository (built by .github/workflows/build-android.yml) at most
// once a day and offers the APK that fits the phone. Nothing is installed
// automatically: the APK opens in the browser, and Android asks before
// installing it over the current app (your data stays).

const String updateRepository = "vishalrajpurohit98/Cashew";

/// Set by GitHub Actions with --dart-define=KHARCHA_BUILD=<run number>
const int appBuildNumber = int.fromEnvironment("KHARCHA_BUILD");

/// Set for builds made elsewhere: --dart-define=KHARCHA_BUILT_AT=<unix time>
const int appBuiltAt = int.fromEnvironment("KHARCHA_BUILT_AT");

class AvailableUpdate {
  AvailableUpdate({
    required this.build,
    required this.title,
    required this.pageUrl,
    required this.published,
    this.apkUrl,
    this.apkName,
    this.notes = const [],
  });
  final int build;
  final String title;
  final String pageUrl;
  final DateTime published;
  final String? apkUrl;
  final String? apkName;

  /// What changed, one line each (see releaseNotesFromBody)
  final List<String> notes;
}

/// The "What's new" lines that GitHub Actions writes between
/// <!-- notes --> markers (.github/scripts/release_notes.py), as plain
/// text: "• Change" for each update, "   – detail" under it. Markdown bold
/// and code marks are removed. Empty if the release has no notes.
List<String> releaseNotesFromBody(String? body) {
  if (body == null) return [];
  int start = body.indexOf("<!-- notes -->");
  int end = body.indexOf("<!-- /notes -->");
  if (start == -1 || end == -1 || end < start) return [];
  List<String> lines = [];
  for (String line
      in body.substring(start + "<!-- notes -->".length, end).split("\n")) {
    String text = line.trimRight();
    if (text.trim().isEmpty) continue;
    bool detail = text.startsWith("  ");
    text = text.trim();
    if (text.startsWith("- ")) text = text.substring(2);
    text = text.replaceAll("**", "").replaceAll("`", "").trim();
    if (text.isEmpty) continue;
    lines.add(detail ? "   – " + text : "• " + text);
  }
  return lines;
}

/// Our APK names end in -arm64.apk, -arm32.apk or -x86_64.apk
String? apkSuffixForAbi(String abi) {
  switch (abi) {
    case "arm64-v8a":
      return "arm64";
    case "armeabi-v7a":
      return "arm32";
    case "x86_64":
      return "x86_64";
  }
  return null;
}

/// Reads GitHub's "latest release" answer. [abis] are the phone's supported
/// chip types, best first; the first matching APK is chosen, otherwise any
/// APK (older releases had one APK for every phone).
AvailableUpdate? parseLatestRelease(String body,
    {List<String> abis = const []}) {
  try {
    Map<String, dynamic> release = jsonDecode(body);
    String tag = release["tag_name"] ?? "";
    int? build = int.tryParse(tag.replaceFirst("build-", ""));
    if (build == null) return null;
    List<Map<String, dynamic>> apks = [
      for (dynamic asset in release["assets"] ?? [])
        if ((asset["name"] ?? "").toString().endsWith(".apk"))
          Map<String, dynamic>.from(asset)
    ];
    Map<String, dynamic>? chosen;
    for (String abi in abis) {
      String? suffix = apkSuffixForAbi(abi);
      if (suffix == null) continue;
      for (Map<String, dynamic> apk in apks) {
        if (apk["name"].toString().endsWith("-" + suffix + ".apk")) {
          chosen = apk;
          break;
        }
      }
      if (chosen != null) break;
    }
    if (chosen == null) {
      // An APK for every phone, if there is one
      for (Map<String, dynamic> apk in apks) {
        String name = apk["name"].toString();
        if (!name.endsWith("-arm64.apk") &&
            !name.endsWith("-arm32.apk") &&
            !name.endsWith("-x86_64.apk")) {
          chosen = apk;
          break;
        }
      }
    }
    return AvailableUpdate(
      build: build,
      title: release["name"] ?? tag,
      pageUrl: release["html_url"] ??
          "https://github.com/" + updateRepository + "/releases/latest",
      published:
          DateTime.tryParse(release["published_at"] ?? "") ?? DateTime(0),
      apkUrl: chosen?["browser_download_url"],
      apkName: chosen?["name"],
      notes: releaseNotesFromBody(release["body"]),
    );
  } catch (e) {
    print("Reading the latest release: " + e.toString());
    return null;
  }
}

/// Whether [update] is newer than this app. Builds from GitHub Actions know
/// their build number; other builds compare times (a release published well
/// after this app was built is newer).
bool isUpdateNewer(AvailableUpdate update,
    {int buildNumber = appBuildNumber, int builtAt = appBuiltAt}) {
  if (buildNumber > 0) return update.build > buildNumber;
  if (builtAt > 0)
    return update.published.isAfter(
        DateTime.fromMillisecondsSinceEpoch(builtAt * 1000)
            .add(Duration(minutes: 45)));
  return false;
}

/// "build 63" or the date it was built
String thisAppBuildLabel() {
  if (appBuildNumber > 0) return "build " + appBuildNumber.toString();
  if (appBuiltAt > 0) {
    DateTime time = DateTime.fromMillisecondsSinceEpoch(appBuiltAt * 1000);
    return "built " +
        time.day.toString() +
        "/" +
        time.month.toString() +
        "/" +
        time.year.toString();
  }
  return "local build";
}

Future<List<String>> _phoneAbis() async {
  try {
    AndroidDeviceInfo info = await DeviceInfoPlugin().androidInfo;
    return info.supportedAbis;
  } catch (_) {
    return [];
  }
}

Future<AvailableUpdate?> fetchLatestRelease() async {
  http.Response response = await http.get(
    Uri.parse("https://api.github.com/repos/" +
        updateRepository +
        "/releases/latest"),
    headers: {"Accept": "application/vnd.github+json"},
  ).timeout(Duration(seconds: 15));
  if (response.statusCode != 200) return null;
  return parseLatestRelease(response.body, abis: await _phoneAbis());
}

bool _checkedThisSession = false;

/// On launch (Android): at most once a day, unless turned off in About.
/// [manual]: from the About page; always checks and says when up to date.
Future<void> checkForUpdate({bool manual = false}) async {
  if (kIsWeb || getPlatform() != PlatformOS.isAndroid) {
    if (manual)
      openSnackbar(SnackbarMessage(
        title: "The website updates itself",
        description: "Reload the page to get the newest version",
        icon: Icons.public_rounded,
      ));
    return;
  }
  if (!manual) {
    if (_checkedThisSession ||
        appStateSettings["checkForUpdates"] == false ||
        appStateSettings["previewDemo"] == true) return;
    _checkedThisSession = true;
    int last = appStateSettings["lastUpdateCheck"] ?? 0;
    if (DateTime.now().millisecondsSinceEpoch - last <
        Duration(hours: 20).inMilliseconds) return;
  }
  AvailableUpdate? update;
  try {
    update = await fetchLatestRelease();
  } catch (e) {
    print("Update check: " + e.toString());
  }
  if (!manual)
    await updateSettings(
        "lastUpdateCheck", DateTime.now().millisecondsSinceEpoch,
        updateGlobalState: false);
  BuildContext? context = navigatorKey.currentContext;
  if (context == null) return;
  if (update == null) {
    if (manual)
      openSnackbar(SnackbarMessage(
        title: "Couldn't check for updates",
        description: "Check your internet connection and try again",
        icon: Icons.cloud_off_rounded,
      ));
    return;
  }
  bool newer = isUpdateNewer(update);
  if (!newer ||
      (!manual && appStateSettings["skippedUpdateBuild"] == update.build)) {
    if (manual)
      openSnackbar(SnackbarMessage(
        title: "Kharcha is up to date",
        description:
            "You have the newest version (" + thisAppBuildLabel() + ")",
        icon: Icons.check_circle_rounded,
      ));
    return;
  }
  AvailableUpdate found = update;
  openPopup(
    context,
    icon: Icons.system_update_rounded,
    title: "Update available",
    description: found.title +
        " is ready (you have " +
        thisAppBuildLabel() +
        "). Tap Download, then open the file and choose Update. Your data stays as it is.",
    descriptionWidget: found.notes.isEmpty
        ? null
        : Padding(
            padding: const EdgeInsetsDirectional.only(top: 12),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: 260),
              child: Container(
                decoration: BoxDecoration(
                  color: getColor(context, "lightDarkAccent"),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: SingleChildScrollView(
                  padding: const EdgeInsetsDirectional.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TextFont(
                        text: "What's new",
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                      ),
                      SizedBox(height: 6),
                      for (String line in found.notes)
                        Padding(
                          padding: const EdgeInsetsDirectional.only(bottom: 4),
                          child: TextFont(
                            text: line,
                            fontSize: line.startsWith("•") ? 14 : 13,
                            fontWeight: line.startsWith("•")
                                ? FontWeight.bold
                                : FontWeight.normal,
                            maxLines: 6,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
    onSubmitLabel: "Download",
    onSubmit: () {
      popRoute(context);
      openUrl(found.apkUrl ?? found.pageUrl);
    },
    onCancelLabel: "Later",
    onCancel: () => popRoute(context),
    onExtraLabel: "Skip this version",
    onExtra: () {
      updateSettings("skippedUpdateBuild", found.build,
          updateGlobalState: false);
      popRoute(context);
    },
  );
}
