import 'package:budget/struct/updateCheck.dart';
import 'package:budget/widgets/settingsContainers.dart';
import 'package:flutter/foundation.dart';
import 'dart:math';
import 'package:budget/database/tables.dart';
import 'package:budget/functions.dart';
import 'package:budget/main.dart';
import 'package:budget/pages/debugPage.dart';
import 'package:budget/struct/languageMap.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/navigationSidebar.dart';
import 'package:budget/widgets/framework/pageFramework.dart';
import 'package:budget/widgets/tappable.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:budget/colors.dart';

class AboutPage extends StatefulWidget {
  const AboutPage({Key? key}) : super(key: key);

  @override
  State<AboutPage> createState() => AboutPageState();
}

class AboutPageState extends State<AboutPage> {
  static const String sourceUrl =
      "https://github.com/vishalrajpurohit98/Cashew";

  @override
  Widget build(BuildContext context) {
    IconData icon(IconData outlined, IconData rounded) =>
        appStateSettings["outlinedIcons"] ? outlined : rounded;

    Widget header = Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(15, 10, 15, 18),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: Image(
              image: AssetImage("assets/icon/icon-small.png"),
              height: 64,
            ),
          ),
          SizedBox(width: 16),
          Expanded(
            child: Tappable(
              borderRadius: 12,
              color: Colors.transparent,
              onLongPress: () {
                if (allowDebugFlags) pushRoute(context, DebugPage());
              },
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextFont(
                    text: globalAppName,
                    fontWeight: FontWeight.bold,
                    fontSize: 28,
                  ),
                  TextFont(
                    text: "Personal expense tracker · " + getVersionString(),
                    fontSize: 14,
                    maxLines: 2,
                    textColor: softTextColor(context),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );

    List<(IconData, String, String)> details = [
      (
        icon(Icons.person_outline, Icons.person_rounded),
        "Developer",
        "Vishal Purohit"
      ),
      (
        icon(Icons.flag_outlined, Icons.flag_rounded),
        "Purpose",
        "Personal use"
      ),
      (
        icon(Icons.code_outlined, Icons.code_rounded),
        "Built with",
        "Flutter (Dart) · Android app and web app"
      ),
      (
        icon(Icons.storage_outlined, Icons.storage_rounded),
        "Database",
        "Firebase (Authentication and Cloud Firestore, free Spark plan) for sync; data is kept on the device in SQLite (Drift) and synced automatically"
      ),
      (
        icon(Icons.auto_awesome_outlined, Icons.auto_awesome_rounded),
        "AI assistant",
        "Groq (free, default), Google Gemini, OpenRouter, or any OpenAI-compatible service, chosen in AI settings"
      ),
      (
        icon(Icons.mic_none_outlined, Icons.mic_rounded),
        "Voice",
        "The phone's or browser's own speech recognition and text to speech"
      ),
    ];

    Widget detailsCard = Padding(
      padding: const EdgeInsetsDirectional.symmetric(horizontal: 15),
      child: Container(
        decoration: BoxDecoration(
          color: getColor(context, "lightDarkAccentHeavyLight"),
          borderRadius: BorderRadius.circular(18),
          boxShadow: boxShadowCheck(boxShadowGeneral(context)),
        ),
        padding: const EdgeInsetsDirectional.symmetric(vertical: 6),
        child: Column(
          children: [
            for (int i = 0; i < details.length; i++) ...[
              if (i > 0)
                Divider(
                  height: 1,
                  indent: 56,
                  color: getColor(context, "lightDarkAccentHeavy"),
                ),
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 16, 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(details[i].$1,
                        size: 22, color: Theme.of(context).colorScheme.primary),
                    SizedBox(width: 18),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          TextFont(
                            text: details[i].$2,
                            fontSize: 13,
                            textColor: softTextColor(context),
                          ),
                          SizedBox(height: 2),
                          TextFont(
                            text: details[i].$3,
                            fontSize: 16,
                            maxLines: 5,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );

    Widget sourceButton = Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(15, 14, 15, 0),
      child: Tappable(
        color: getColor(context, "lightDarkAccent"),
        borderRadius: 18,
        onTap: () => openUrl(sourceUrl),
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 14, 16, 14),
          child: Row(
            children: [
              Icon(icon(Icons.open_in_new_outlined, Icons.open_in_new_rounded),
                  size: 22, color: Theme.of(context).colorScheme.primary),
              SizedBox(width: 18),
              Expanded(
                child: TextFont(
                  text: "Source code on GitHub",
                  fontSize: 16,
                ),
              ),
            ],
          ),
        ),
      ),
    );

    Widget updatesCard = Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(15, 14, 15, 0),
      child: Column(
        children: [
          Tappable(
            color: getColor(context, "lightDarkAccent"),
            borderRadius: 18,
            onTap: () => checkForUpdate(manual: true),
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(16, 14, 16, 14),
              child: Row(
                children: [
                  Icon(
                      icon(Icons.system_update_outlined,
                          Icons.system_update_rounded),
                      size: 22,
                      color: Theme.of(context).colorScheme.primary),
                  SizedBox(width: 18),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        TextFont(text: "Check for updates", fontSize: 16),
                        TextFont(
                          text: kIsWeb
                              ? "The website updates itself"
                              : appBuildNumber > 0
                                  ? "You have " + thisAppBuildLabel()
                                  : "This copy: " + thisAppBuildLabel(),
                          fontSize: 13,
                          textColor: softTextColor(context),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (!kIsWeb)
            SettingsContainerSwitch(
              title: "Check automatically",
              description: "Once a day, from the GitHub releases",
              icon: icon(Icons.update_outlined, Icons.update_rounded),
              initialValue: appStateSettings["checkForUpdates"] != false,
              onSwitched: (value) async {
                await updateSettings("checkForUpdates", value,
                    updateGlobalState: false);
              },
            ),
        ],
      ),
    );

    // GPL-3.0 asks that the original copyright and license stay visible
    Widget licenseNote = Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(20, 22, 20, 30),
      child: Tappable(
        color: Colors.transparent,
        borderRadius: 10,
        onTap: () => openLicensesPage(context),
        child: TextFont(
          text:
              "Based on the open-source Cashew app by James (dapperappdeveloper). Free software under the GNU GPL v3 license. Tap to see open-source licenses.",
          fontSize: 12,
          maxLines: 5,
          textAlign: TextAlign.center,
          textColor: softTextColor(context),
        ),
      ),
    );

    return PageFramework(
      dragDownToDismiss: true,
      title: "about".tr(),
      getExtraHorizontalPadding: (context) {
        double maxWidth = 700;
        double widthOfScreen = MediaQuery.sizeOf(context).width -
            getWidthNavigationSidebar(context);
        return max(0, (widthOfScreen - maxWidth) / 2);
      },
      listWidgets: [
        header,
        detailsCard,
        updatesCard,
        sourceButton,
        licenseNote,
      ],
    );
  }
}

void openLicensesPage(BuildContext context) {
  showLicensePage(
      context: context,
      applicationVersion: getVersionString(),
      applicationLegalese:
          "THE SOFTWARE IS PROVIDED \"AS IS\", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE." +
              "\n\n" +
              "exchange-rate-notice-description".tr());
}

class AboutDeepLinking extends StatelessWidget {
  const AboutDeepLinking({super.key});

  @override
  Widget build(BuildContext context) {
    return AboutInfoBox(
      title: "deep-linking".tr(),
      showLink: false,
      link:
          "https://github.com/jameskokoska/Cashew?tab=readme-ov-file#app-links",
      list: [
        "deep-linking-description".tr(),
      ],
    );
  }
}

class AboutInfoBox extends StatelessWidget {
  const AboutInfoBox({
    Key? key,
    required this.title,
    this.link,
    this.list,
    this.color,
    this.listTextColor,
    this.padding,
    this.showLink = true,
  }) : super(key: key);

  final String title;
  final String? link;
  final List<String>? list;
  final Color? color;
  final Color? listTextColor;
  final EdgeInsetsGeometry? padding;
  final bool showLink;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding ??
          EdgeInsetsDirectional.symmetric(horizontal: 15, vertical: 5),
      child: Tappable(
        onTap: () async {
          if (link != null) openUrl(link ?? "");
        },
        onLongPress: () {
          if (link != null) copyToClipboard(link ?? "");
        },
        color: color ??
            (appStateSettings["materialYou"]
                ? dynamicPastel(
                    context, Theme.of(context).colorScheme.secondaryContainer,
                    amountLight: 0.2, amountDark: 0.6)
                : getColor(context, "lightDarkAccent")),
        borderRadius: getPlatform() == PlatformOS.isIOS ? 10 : 15,
        child: Padding(
          padding: const EdgeInsetsDirectional.symmetric(
              horizontal: 13, vertical: 15),
          child: Column(
            children: [
              TextFont(
                text: title,
                fontSize: 16,
                fontWeight: FontWeight.bold,
                textAlign: TextAlign.center,
                maxLines: 5,
              ),
              SizedBox(height: 6),
              if (link != null && showLink)
                TextFont(
                  text: link ?? "",
                  fontSize: 14,
                  textAlign: TextAlign.center,
                  textColor: getColor(context, "textLight"),
                  maxLines: 1,
                ),
              for (String item in list ?? [])
                TextFont(
                  text: item,
                  fontSize: 14,
                  textAlign: TextAlign.center,
                  textColor: listTextColor ?? getColor(context, "textLight"),
                  maxLines: 10,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// e.g. "v5.4.3+416, db-v47"
String getVersionString() {
  String version = packageInfoGlobal?.version ?? "";
  String buildNumber = packageInfoGlobal?.buildNumber ?? "";
  return "v" +
      version +
      "+" +
      buildNumber +
      ", db-v" +
      schemaVersionGlobal.toString();
}
