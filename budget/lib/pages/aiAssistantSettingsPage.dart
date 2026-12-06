import 'package:budget/colors.dart';
import 'package:budget/functions.dart';
import 'package:budget/struct/aiAssistant/aiAssistant.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/button.dart';
import 'package:budget/widgets/framework/pageFramework.dart';
import 'package:budget/widgets/globalSnackbar.dart';
import 'package:budget/widgets/openSnackbar.dart';
import 'package:budget/widgets/settingsContainers.dart';
import 'package:budget/widgets/tappable.dart';
import 'package:budget/widgets/textInput.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:budget/widgets/viewAllTransactionsButton.dart';
import 'package:flutter/material.dart';

// Choose the AI provider, enter the API key and pick a model from the
// provider's current list. Everything here stays on this device.
class AiAssistantSettingsPage extends StatefulWidget {
  const AiAssistantSettingsPage({super.key});

  @override
  State<AiAssistantSettingsPage> createState() =>
      _AiAssistantSettingsPageState();
}

class _AiAssistantSettingsPageState extends State<AiAssistantSettingsPage> {
  late AiProvider provider = AiSettings.provider;
  late TextEditingController keyController =
      TextEditingController(text: AiSettings.apiKeyFor(provider.id));
  late TextEditingController urlController =
      TextEditingController(text: AiSettings.customBaseUrl);
  late String model = AiSettings.modelFor(provider);
  List<AiModel>? models;
  bool loadingModels = false;
  bool onlyFree = true;
  String? modelError;
  bool showKey = false;

  @override
  void initState() {
    super.initState();
    if (AiSettings.apiKeyFor(provider.id) != "") _loadModels(quiet: true);
  }

  @override
  void dispose() {
    keyController.dispose();
    urlController.dispose();
    super.dispose();
  }

  IconData _icon(IconData outlined, IconData rounded) =>
      appStateSettings["outlinedIcons"] ? outlined : rounded;

  Future<void> _chooseProvider(AiProvider chosen) async {
    await AiSettings.setProvider(chosen.id);
    setState(() {
      provider = chosen;
      keyController.text = AiSettings.apiKeyFor(chosen.id);
      model = AiSettings.modelFor(chosen);
      models = null;
      modelError = null;
    });
    if (keyController.text != "") _loadModels(quiet: true);
  }

  Future<void> _saveKey(String value) async {
    await AiSettings.setApiKey(provider.id, value);
  }

  Future<void> _loadModels({bool quiet = false}) async {
    await _saveKey(keyController.text);
    if (provider.isCustom)
      await AiSettings.setCustomBaseUrl(urlController.text);
    setState(() {
      loadingModels = true;
      modelError = null;
    });
    try {
      List<AiModel> loaded = await AiSettings.client(
              forProvider: provider, apiKey: keyController.text)
          .listModels();
      if (!mounted) return;
      setState(() {
        models = loaded;
        loadingModels = false;
      });
      // Pick a model automatically if none is chosen or it no longer exists
      if (loaded.isNotEmpty && !loaded.any((m) => m.id == model)) {
        AiModel? preferred =
            loaded.where((m) => m.id == provider.defaultModel).firstOrNull ??
                loaded.where((m) => m.isFree).firstOrNull ??
                loaded.first;
        await _chooseModel(preferred.id);
      }
      if (!quiet)
        openSnackbar(SnackbarMessage(
          title: "Connected to " + provider.name,
          description: loaded.length.toString() + " models available",
          icon: _icon(Icons.check_circle_outlined, Icons.check_circle_rounded),
        ));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        loadingModels = false;
        modelError = e.toString();
      });
    }
  }

  Future<void> _chooseModel(String id) async {
    await AiSettings.setModel(provider.id, id);
    setState(() {
      model = id;
    });
  }

  Widget _sectionTitle(String text) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(
          start: 20, end: 20, top: 22, bottom: 8),
      child: TextFont(text: text, fontSize: 16, fontWeight: FontWeight.bold),
    );
  }

  Widget _providerTile(AiProvider option) {
    bool selected = option.id == provider.id;
    return SettingsContainer(
      title: option.name,
      description: option.description,
      icon: selected
          ? _icon(Icons.radio_button_checked_outlined,
              Icons.radio_button_checked_rounded)
          : _icon(Icons.radio_button_unchecked_outlined,
              Icons.radio_button_unchecked_rounded),
      onTap: () => _chooseProvider(option),
    );
  }

  Widget _modelTile(AiModel option) {
    bool selected = option.id == model;
    return Tappable(
      color: selected
          ? Theme.of(context).colorScheme.secondaryContainer
          : Colors.transparent,
      borderRadius: 12,
      onTap: () => _chooseModel(option.id),
      child: Padding(
        padding:
            const EdgeInsetsDirectional.symmetric(horizontal: 14, vertical: 11),
        child: Row(
          children: [
            Icon(
              selected
                  ? _icon(
                      Icons.check_circle_outlined, Icons.check_circle_rounded)
                  : _icon(Icons.circle_outlined, Icons.circle_outlined),
              size: 20,
              color: selected
                  ? Theme.of(context).colorScheme.primary
                  : getColor(context, "textLight"),
            ),
            SizedBox(width: 12),
            Expanded(
              child: TextFont(
                text: option.displayName,
                fontSize: 15,
                maxLines: 2,
                fontWeight: selected ? FontWeight.bold : FontWeight.normal,
              ),
            ),
            if (option.isFree)
              Container(
                padding: const EdgeInsetsDirectional.symmetric(
                    horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: getColor(context, "incomeAmount").withOpacity(0.15),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: TextFont(
                  text: "Free",
                  fontSize: 12,
                  textColor: getColor(context, "incomeAmount"),
                  fontWeight: FontWeight.bold,
                ),
              ),
          ],
        ),
      ),
    );
  }

  List<Widget> _modelSection() {
    List<AiModel> shown = models ?? [];
    bool hasFreeMarkers = shown.any((m) => m.isFree);
    if (onlyFree && hasFreeMarkers)
      shown = shown.where((m) => m.isFree).toList();
    return [
      _sectionTitle("Model"),
      if (model != "" && models == null)
        Padding(
          padding: const EdgeInsetsDirectional.symmetric(horizontal: 20),
          child: TextFont(
            text: "Selected: " + model.replaceFirst("models/", ""),
            fontSize: 14,
            textColor: getColor(context, "textLight"),
          ),
        ),
      if (modelError != null)
        Padding(
          padding: const EdgeInsetsDirectional.symmetric(
              horizontal: 20, vertical: 4),
          child: TextFont(
            text: modelError!,
            fontSize: 14,
            maxLines: 5,
            textColor: getColor(context, "expenseAmount"),
          ),
        ),
      Padding(
        padding:
            const EdgeInsetsDirectional.symmetric(horizontal: 18, vertical: 8),
        child: Button(
          label: loadingModels
              ? "Loading models..."
              : models == null
                  ? "Connect and load models"
                  : "Refresh model list",
          icon: _icon(Icons.sync_outlined, Icons.sync_rounded),
          expandedLayout: true,
          disabled: loadingModels,
          onTap: () => _loadModels(),
        ),
      ),
      if (hasFreeMarkers)
        SettingsContainerSwitch(
          title: "Only free models",
          initialValue: onlyFree,
          onSwitched: (value) {
            setState(() {
              onlyFree = value;
            });
          },
          icon: _icon(Icons.savings_outlined, Icons.savings_rounded),
        ),
      if (models != null && shown.isEmpty)
        Padding(
          padding: const EdgeInsetsDirectional.symmetric(horizontal: 20),
          child: TextFont(
            text: "No chat models were found for this key.",
            fontSize: 14,
            textColor: getColor(context, "textLight"),
          ),
        ),
      for (AiModel option in shown)
        Padding(
          padding: const EdgeInsetsDirectional.symmetric(
              horizontal: 12, vertical: 1),
          child: _modelTile(option),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    String locale = AiSettings.voiceLocale;
    return PageFramework(
      title: "AI Settings",
      dragDownToDismiss: true,
      horizontalPaddingConstrained: true,
      listWidgets: [
        Padding(
          padding: const EdgeInsetsDirectional.symmetric(horizontal: 20),
          child: TextFont(
            text:
                "Your key and settings stay on this phone. What you type or say, and your category and account names, are sent to the provider you choose.",
            fontSize: 14,
            maxLines: 6,
            textColor: getColor(context, "textLight"),
          ),
        ),
        _sectionTitle("Provider"),
        for (AiProvider option in aiProviders) _providerTile(option),
        _sectionTitle("API key"),
        if (provider.isCustom) ...[
          TextInput(
            labelText: "API address, e.g. https://example.com/v1",
            controller: urlController,
            keyboardType: TextInputType.url,
            autocorrect: false,
            icon: _icon(Icons.link_outlined, Icons.link_rounded),
            onChanged: (value) => AiSettings.setCustomBaseUrl(value),
          ),
          SizedBox(height: 10),
        ],
        TextInput(
          labelText: provider.name + " API key",
          controller: keyController,
          obscureText: !showKey,
          autocorrect: false,
          icon: _icon(Icons.key_outlined, Icons.key_rounded),
          onChanged: _saveKey,
        ),
        Padding(
          padding: const EdgeInsetsDirectional.symmetric(horizontal: 12),
          child: Wrap(
            children: [
              LowKeyButton(
                onTap: () => setState(() {
                  showKey = !showKey;
                }),
                text: showKey ? "Hide key" : "Show key",
              ),
              if (provider.keyUrl != "")
                LowKeyButton(
                  onTap: () => openUrl(provider.keyUrl),
                  text: "Get a " + provider.name + " key",
                ),
            ],
          ),
        ),
        ..._modelSection(),
        _sectionTitle("Reply language"),
        for (List<String> option in [
          [
            "auto",
            "Same as the app",
            "Hinglish when the app is set to Hinglish, otherwise English"
          ],
          ["en", "English", ""],
          ["hinglish", "Hinglish", "\"Is mahine Zomato pe ₹2,340 kharch hue\""],
        ])
          SettingsContainer(
            title: option[1],
            description: option[2] == "" ? null : option[2],
            icon: AiSettings.replyLanguage == option[0]
                ? _icon(Icons.radio_button_checked_outlined,
                    Icons.radio_button_checked_rounded)
                : _icon(Icons.radio_button_unchecked_outlined,
                    Icons.radio_button_unchecked_rounded),
            onTap: () async {
              await AiSettings.setReplyLanguage(option[0]);
              setState(() {});
            },
          ),
        _sectionTitle("Voice"),
        SettingsContainer(
          title: "English and Hinglish",
          description: "Best for mixed English and Hindi",
          icon: locale == "en_IN"
              ? _icon(Icons.radio_button_checked_outlined,
                  Icons.radio_button_checked_rounded)
              : _icon(Icons.radio_button_unchecked_outlined,
                  Icons.radio_button_unchecked_rounded),
          onTap: () async {
            await AiSettings.setVoiceLocale("en_IN");
            setState(() {});
          },
        ),
        SettingsContainer(
          title: "Hindi",
          description: "For speaking mostly in Hindi",
          icon: locale == "hi_IN"
              ? _icon(Icons.radio_button_checked_outlined,
                  Icons.radio_button_checked_rounded)
              : _icon(Icons.radio_button_unchecked_outlined,
                  Icons.radio_button_unchecked_rounded),
          onTap: () async {
            await AiSettings.setVoiceLocale("hi_IN");
            setState(() {});
          },
        ),
        SettingsContainer(
          title: "Phone's language",
          icon: locale == ""
              ? _icon(Icons.radio_button_checked_outlined,
                  Icons.radio_button_checked_rounded)
              : _icon(Icons.radio_button_unchecked_outlined,
                  Icons.radio_button_unchecked_rounded),
          onTap: () async {
            await AiSettings.setVoiceLocale("");
            setState(() {});
          },
        ),
        SettingsContainerSwitch(
          title: "Ask for confirmation out loud",
          description:
              "After voice input, read the entry back and listen for yes or no",
          initialValue: AiSettings.speakReplies,
          onSwitched: (value) => AiSettings.setSpeakReplies(value),
          icon: _icon(Icons.record_voice_over_outlined,
              Icons.record_voice_over_rounded),
        ),
        SizedBox(height: 40),
      ],
    );
  }
}
