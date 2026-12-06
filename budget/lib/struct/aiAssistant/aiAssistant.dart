import 'package:budget/database/tables.dart';
import 'package:drift/drift.dart' hide Column;
import 'package:budget/pages/addTransactionPage.dart';
import 'package:budget/functions.dart';
import 'package:budget/struct/aiAssistant/aiAnalytics.dart';
import 'package:budget/struct/aiAssistant/aiClient.dart';
import 'package:budget/struct/currencyFunctions.dart';
import 'package:budget/struct/aiAssistant/aiTransactionParser.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/paymentCapture/paymentCapture.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/transactionEntry/transactionEntry.dart';

export 'package:budget/struct/aiAssistant/aiAnalytics.dart';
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
  static const String _replyLanguage = "aiReplyLanguage";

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

  /// "auto" (Hinglish when the app is in Hinglish), "en" or "hinglish"
  static String get replyLanguage =>
      sharedPreferences.getString(_replyLanguage) ?? "auto";
  static Future<void> setReplyLanguage(String value) =>
      sharedPreferences.setString(_replyLanguage, value);

  static bool get repliesInHinglish => aiRepliesInHinglish(
      replyLanguage, appStateSettings["locale"]?.toString() ?? "");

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

  /// Categories to choose from when the AI wasn't sure
  List<TransactionCategory> options = [];

  bool get isPending => status == AiDraftStatus.pending;
  bool get canAdd => category != null && wallet != null;
  bool get needsCategoryChoice => category == null;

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
      ) +
      aiLanguageInstruction(AiSettings.repliesInHinglish);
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

  // Auto-category rules ("Zomato" -> Dining) beat the AI's own guess
  if (category == null && draft.title.trim() != "") {
    String? rulePk = await categoryFromRules(draft.title);
    TransactionCategory? ruled = rulePk == null
        ? null
        : await database.getCategoryInstanceOrNull(rulePk);
    if (ruled?.mainCategoryPk != null) {
      subcategory = ruled;
      category =
          await database.getCategoryInstanceOrNull(ruled!.mainCategoryPk!);
    } else if (ruled != null) {
      category = ruled;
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
  List<TransactionCategory> options = [];
  if (category == null && draft.categoryOptions.isNotEmpty) {
    for (String name in draft.categoryOptions) {
      TransactionCategory? option =
          await database.getRelatingCategory(name, onlySubCategories: false);
      if (option != null &&
          !options.any((o) => o.categoryPk == option.categoryPk))
        options.add(option);
    }
    // Only one of the AI's options exists here: that's the answer
    if (options.length == 1) {
      category = options.first;
      options = [];
    }
  }
  if (category == null && options.isEmpty) {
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
  DateTime date =
      DateTime(day.year, day.month, day.day, now.hour, now.minute, now.second);

  return AiResolvedTransaction(
    draft: draft,
    category: category,
    subcategory: subcategory,
    wallet: wallet,
    date: date,
  )..options = options;
}

class AiTurnResult {
  AiTurnResult(this.message, this.transactions, {this.analytics});
  final String message;
  final List<AiResolvedTransaction> transactions;
  final AiAnalyticsAnswer? analytics;
}

class AiAnalyticsAnswer {
  AiAnalyticsAnswer(this.result, this.transactionsById, {this.note});
  final AnalyticsResult result;
  final Map<String, Transaction> transactionsById;

  /// Something worth telling the user about how the question was read
  final String? note;
}

String _mainCurrencyMoney(AllWallets allWallets, double amount) =>
    convertToMoney(allWallets, amount);

/// Answers a spending question from the database on this device
Future<AiAnalyticsAnswer> runAiQuery(
    AiQuery query, AllWallets allWallets) async {
  List<TransactionCategory> allCategories =
      await database.getAllCategories(includeSubCategories: true);
  Map<String, TransactionCategory> categoryByPk = {
    for (TransactionCategory c in allCategories) c.categoryPk: c
  };

  // Match category names, including every subcategory of a main category
  Set<String> mainPks = {};
  Set<String> subPks = {};
  List<String> unmatched = [];
  for (String name in query.categories) {
    String wanted = name.trim().toLowerCase();
    List<TransactionCategory> found = allCategories
        .where((c) => c.name.trim().toLowerCase() == wanted)
        .toList();
    if (found.isEmpty)
      found = allCategories
          .where((c) =>
              c.name.toLowerCase().contains(wanted) ||
              (c.name.length > 3 && wanted.contains(c.name.toLowerCase())))
          .toList();
    if (found.isEmpty) unmatched.add(name);
    for (TransactionCategory c in found) {
      if (c.mainCategoryPk == null) {
        mainPks.add(c.categoryPk);
      } else {
        subPks.add(c.categoryPk);
      }
    }
  }
  String? search = query.search;
  String? note;
  if (query.categories.isNotEmpty && mainPks.isEmpty && subPks.isEmpty) {
    // No such category: look for the word in titles instead
    search ??= unmatched.first;
    note = "No category is called \"" +
        unmatched.first +
        "\", so this shows payments with it in the title.";
  }

  TransactionWallet? wallet;
  if (query.account != null)
    wallet = await database.getRelatingWallet(query.account!);

  DateTime now = DateTime.now();
  DateTime? from = query.from;
  DateTime? to = query.to;
  if (query.kind == AiQueryKind.analysis && from == null) {
    from = DateTime(now.year, now.month, 1);
    to ??= DateTime(now.year, now.month, now.day);
  }
  ({DateTime from, DateTime to})? previous =
      query.kind == AiQueryKind.analysis ? previousPeriod(from, to) : null;

  Map<String, Transaction> byId = {};
  Future<List<AnalyticsEntry>> load(DateTime? start, DateTime? end) async {
    final select = database.select(database.transactions)
      ..where((t) {
        Expression<bool> condition =
            t.paid.equals(true) & t.categoryFk.equals("0").not();
        if (start != null)
          condition = condition &
              t.dateCreated.isBiggerOrEqualValue(
                  DateTime(start.year, start.month, start.day));
        if (end != null)
          condition = condition &
              t.dateCreated.isSmallerThanValue(
                  DateTime(end.year, end.month, end.day + 1));
        return condition;
      });
    List<Transaction> rows = await select.get();
    List<AnalyticsEntry> entries = [];
    for (Transaction t in rows) {
      // Loans and money lent or borrowed are not spending
      if (t.objectiveLoanFk != null ||
          t.type == TransactionSpecialType.credit ||
          t.type == TransactionSpecialType.debt) continue;
      byId[t.transactionPk] = t;
      TransactionCategory? category = categoryByPk[t.categoryFk];
      TransactionCategory? sub =
          t.subCategoryFk == null ? null : categoryByPk[t.subCategoryFk];
      entries.add(AnalyticsEntry(
        id: t.transactionPk,
        title: t.name.trim() == "" ? (category?.name ?? "") : t.name,
        amount: t.amount *
            amountRatioToPrimaryCurrencyGivenPk(allWallets, t.walletFk),
        date: t.dateCreated,
        categoryPk: t.categoryFk,
        categoryName: category?.name ?? "Other",
        subCategoryPk: t.subCategoryFk,
        subCategoryName: sub?.name,
        walletPk: t.walletFk,
      ));
    }
    return entries;
  }

  List<AnalyticsEntry> entries = await load(from, to);
  List<AnalyticsEntry> previousEntries =
      previous == null ? [] : await load(previous.from, previous.to);

  AnalyticsResult result = runAnalytics(
    query: query,
    filter: AnalyticsFilter(
      mainCategoryPks: mainPks,
      subCategoryPks: subPks,
      search: search,
      walletPk: wallet?.walletPk,
      from: from,
      to: to,
      includeExpenses: query.includeExpenses,
      includeIncome: query.includeIncome,
    ),
    allEntries: entries,
    previousPeriodEntries: previousEntries,
    money: (amount) => _mainCurrencyMoney(allWallets, amount),
  );
  return AiAnalyticsAnswer(result, byId, note: note);
}

/// Sends one message (with the recent conversation for context) to the AI
/// and returns its reply with the drafts matched to your data
Future<AiTurnResult> askAiAssistant({
  required String message,
  required List<AiChatMessage> history,
  required AllWallets allWallets,
}) async {
  if (!AiSettings.isConfigured)
    throw AiException(
        "Set up the AI assistant first: choose a provider, add your API key and pick a model.");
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
  AiAnalyticsAnswer? analytics;
  if (reply.query != null)
    analytics = await runAiQuery(reply.query!, allWallets);
  return AiTurnResult(reply.message, resolved, analytics: analytics);
}

/// Subcategories of [category], for picking one after the category
Future<List<TransactionCategory>> subcategoriesOf(
        TransactionCategory category) =>
    database.getAllSubCategoriesOfMainCategory(category.categoryPk);

Future<List<TransactionCategory>> mainCategoriesFor(
    {required bool income}) async {
  List<TransactionCategory> all = await database.getAllCategories();
  List<TransactionCategory> matching =
      all.where((c) => c.income == income).toList();
  return matching.isEmpty ? all : matching;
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
