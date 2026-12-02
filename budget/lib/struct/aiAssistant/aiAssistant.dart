import 'package:budget/database/tables.dart';
import 'package:budget/pages/addTransactionPage.dart';
import 'package:budget/struct/aiAssistant/aiClient.dart';
import 'package:budget/struct/aiAssistant/aiTransactionParser.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/transactionEntry/transactionEntry.dart';

export 'package:budget/struct/aiAssistant/aiClient.dart';
export 'package:budget/struct/aiAssistant/aiTransactionParser.dart';

// The AI assistant: settings, turning a message into draft transactions that
// match your categories and accounts, and saving them once confirmed.
//
// The API key and AI settings are kept on this device only (not in the
// synced database and not in settings exports).

class AiSettings {
  static const String _provider = "aiProvider";
  static String _keyFor(String provider) => "aiApiKey_" + provider;
  static String _modelFor(String provider) => "aiModel_" + provider;
  static const String _customBaseUrl = "aiCustomBaseUrl";
  static const String _voiceLocale = "aiVoiceLocale";
  static const String _speakReplies = "aiSpeakReplies";

  static AiProvider get provider =>
      aiProviderById(sharedPreferences.getString(_provider));
  static Future<void> setProvider(String id) =>
      sharedPreferences.setString(_provider, id);

  static String apiKeyFor(String provider) =>
      sharedPreferences.getString(_keyFor(provider)) ?? "";
  static Future<void> setApiKey(String provider, String key) =>
      sharedPreferences.setString(_keyFor(provider), key.trim());

  static String modelFor(AiProvider provider) =>
      sharedPreferences.getString(_modelFor(provider.id)) ??
      provider.defaultModel ??
      "";
  static Future<void> setModel(String provider, String model) =>
      sharedPreferences.setString(_modelFor(provider), model);

  static String get customBaseUrl =>
      sharedPreferences.getString(_customBaseUrl) ?? "";
  static Future<void> setCustomBaseUrl(String url) =>
      sharedPreferences.setString(_customBaseUrl, url.trim());

  static String baseUrlFor(AiProvider provider) =>
      provider.isCustom ? customBaseUrl : provider.baseUrl;

  /// "en_IN" (English and Hinglish), "hi_IN" (Hindi) or "" (phone's language)
  static String get voiceLocale =>
      sharedPreferences.getString(_voiceLocale) ?? "en_IN";
  static Future<void> setVoiceLocale(String locale) =>
      sharedPreferences.setString(_voiceLocale, locale);

  static bool get speakReplies =>
      sharedPreferences.getBool(_speakReplies) ?? true;
  static Future<void> setSpeakReplies(bool value) =>
      sharedPreferences.setBool(_speakReplies, value);

  static bool get isConfigured {
    AiProvider current = provider;
    return apiKeyFor(current.id) != "" &&
        modelFor(current) != "" &&
        baseUrlFor(current) != "";
  }

  static AiClient client({AiProvider? forProvider, String? apiKey}) {
    AiProvider current = forProvider ?? provider;
    return AiClient(
      baseUrl: baseUrlFor(current),
      apiKey: apiKey ?? apiKeyFor(current.id),
    );
  }
}

enum AiDraftStatus { pending, adding, added, cancelled, edited }

class AiResolvedTransaction {
  AiResolvedTransaction({
    required this.draft,
    required this.category,
    required this.subcategory,
    required this.wallet,
    required this.date,
  });

  final AiDraftTransaction draft;
  TransactionCategory? category;
  TransactionCategory? subcategory;
  TransactionWallet? wallet;
  DateTime date;
  AiDraftStatus status = AiDraftStatus.pending;
  Transaction? added;

  bool get isPending => status == AiDraftStatus.pending;
  bool get canAdd => category != null && wallet != null;

  String get categoryLabel {
    if (category == null) return "No category";
    if (subcategory == null) return category!.name;
    return category!.name + " › " + subcategory!.name;
  }
}

Future<String> _buildSystemPrompt(AllWallets allWallets) async {
  List<TransactionCategory> all =
      await database.getAllCategories(includeSubCategories: true);
  Map<String, TransactionCategory> byPk = {
    for (TransactionCategory category in all) category.categoryPk: category
  };
  List<AiCategoryInfo> categories = [
    for (TransactionCategory category in all)
      AiCategoryInfo(
        category.name,
        isIncome: category.income,
        parent: category.mainCategoryPk == null
            ? null
            : byPk[category.mainCategoryPk]?.name,
      ),
  ];
  List<AiAccountInfo> accounts = [
    for (TransactionWallet wallet in allWallets.list)
      AiAccountInfo(
        wallet.name,
        currency: wallet.currency ?? "",
        isCreditCard: wallet.billDay != null,
      ),
  ];
  TransactionWallet? selected =
      allWallets.indexedByPk[appStateSettings["selectedWalletPk"]];
  return buildAiSystemPrompt(
    categories: categories,
    accounts: accounts,
    defaultAccount: selected?.name ?? allWallets.list.first.name,
    today: DateTime.now(),
  );
}

Future<TransactionCategory?> _categoryFromTitle(String title,
    {required bool exactOnly}) async {
  if (title.trim() == "") return null;
  List<TransactionAssociatedTitleWithCategory> found =
      await database.getSimilarAssociatedTitles(title: title, limit: 3);
  for (TransactionAssociatedTitleWithCategory match in found) {
    bool exact =
        match.title.title.trim().toLowerCase() == title.trim().toLowerCase();
    if (!exactOnly || exact) return match.category;
  }
  return null;
}

/// Matches a draft to real categories and accounts. Learned title matches
/// (Zomato → the category you used last time) win over the AI's guess.
Future<AiResolvedTransaction> resolveDraft(
    AiDraftTransaction draft, AllWallets allWallets) async {
  TransactionCategory? category;
  TransactionCategory? subcategory;

  TransactionCategory? learned =
      await _categoryFromTitle(draft.title, exactOnly: true);
  if (learned != null) {
    if (learned.mainCategoryPk != null) {
      subcategory = learned;
      category =
          await database.getCategoryInstanceOrNull(learned.mainCategoryPk!);
    } else {
      category = learned;
    }
  }

  if (category == null && draft.category != null) {
    category = await database.getRelatingCategory(draft.category!,
        onlySubCategories: false);
    if (category == null) {
      // The AI may have named a subcategory as the category
      TransactionCategory? sub = await database
          .getRelatingCategory(draft.category!, onlySubCategories: true);
      if (sub?.mainCategoryPk != null) {
        subcategory = sub;
        category =
            await database.getCategoryInstanceOrNull(sub!.mainCategoryPk!);
      }
    }
  }
  if (category != null && subcategory == null && draft.subcategory != null) {
    subcategory = await database.getRelatingCategory(draft.subcategory!,
        onlySubCategories: true, mainCategoryPkMustBe: category.categoryPk);
  }
  if (category == null) {
    TransactionCategory? similar =
        await _categoryFromTitle(draft.title, exactOnly: false);
    if (similar?.mainCategoryPk != null) {
      subcategory = similar;
      category =
          await database.getCategoryInstanceOrNull(similar!.mainCategoryPk!);
    } else {
      category = similar;
    }
  }

  TransactionWallet? wallet;
  if (draft.account != null) {
    wallet = await database.getRelatingWallet(draft.account!);
  }
  wallet ??= allWallets.indexedByPk[appStateSettings["selectedWalletPk"]] ??
      (allWallets.list.isEmpty ? null : allWallets.list.first);

  DateTime now = DateTime.now();
  DateTime day = draft.date ?? now;
  DateTime date = DateTime(day.year, day.month, day.day, now.hour, now.minute,
      now.second);

  return AiResolvedTransaction(
    draft: draft,
    category: category,
    subcategory: subcategory,
    wallet: wallet,
    date: date,
  );
}

class AiTurnResult {
  AiTurnResult(this.message, this.transactions);
  final String message;
  final List<AiResolvedTransaction> transactions;
}

/// Sends one message (with the recent conversation for context) to the AI
/// and returns its reply with the drafts matched to your data
Future<AiTurnResult> askAiAssistant({
  required String message,
  required List<AiChatMessage> history,
  required AllWallets allWallets,
}) async {
  if (!AiSettings.isConfigured)
    throw AiException("Set up the AI assistant first: choose a provider, add your API key and pick a model.");
  if (allWallets.list.isEmpty) throw AiException("Add an account first");

  AiProvider provider = AiSettings.provider;
  String content = await AiSettings.client().chat(
    model: AiSettings.modelFor(provider),
    messages: [
      AiChatMessage("system", await _buildSystemPrompt(allWallets)),
      ...history,
      AiChatMessage("user", message),
    ],
  );
  AiAssistantReply reply = parseAiReply(content, today: DateTime.now());
  List<AiResolvedTransaction> resolved = [
    for (AiDraftTransaction draft in reply.transactions)
      await resolveDraft(draft, allWallets),
  ];
  return AiTurnResult(reply.message, resolved);
}

/// Saves a confirmed draft as a transaction
Future<Transaction?> addAiTransaction(AiResolvedTransaction item) async {
  if (item.category == null) throw AiException("Choose a category first");
  if (item.wallet == null) throw AiException("Add an account first");
  AiDraftTransaction draft = item.draft;
  double amount = draft.amount.abs() * (draft.isIncome ? 1 : -1);

  int? rowId = await database.createOrUpdateTransaction(
    Transaction(
      transactionPk: "-1",
      name: draft.title,
      amount: amount,
      note: draft.note ?? "",
      categoryFk: item.category!.categoryPk,
      subCategoryFk: item.subcategory?.categoryPk,
      walletFk: item.wallet!.walletPk,
      dateCreated: item.date,
      income: draft.isIncome,
      paid: true,
      skipPaid: false,
    ),
    insert: true,
  );
  if (draft.title.trim() != "") {
    // Remember the title so the same payee goes to the same category next time
    await addAssociatedTitles(draft.title, item.subcategory ?? item.category!);
  }
  if (rowId == null) return null;
  Transaction added = await database.getTransactionFromRowId(rowId);
  flashTransaction(added.transactionPk);
  return added;
}

Future<void> undoAiTransaction(AiResolvedTransaction item) async {
  if (item.added == null) return;
  await database.deleteTransaction(item.added!.transactionPk);
}
