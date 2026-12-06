import 'package:budget/colors.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/functions.dart';
import 'package:budget/pages/addTransactionPage.dart';
import 'package:budget/pages/editWalletsPage.dart';
import 'package:budget/pages/trustedPayeesPage.dart';
import 'package:budget/pages/settingsPage.dart';
import 'package:budget/pages/editAssociatedTitlesPage.dart';
import 'package:budget/struct/paymentCapture/captureParser.dart';
import 'package:budget/struct/paymentCapture/paymentCapture.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/navigationFramework.dart';
import 'package:budget/widgets/openBottomSheet.dart';
import 'package:budget/widgets/framework/popupFramework.dart';
import 'package:budget/widgets/button.dart';
import 'package:budget/widgets/categoryIcon.dart';
import 'package:budget/widgets/framework/pageFramework.dart';
import 'package:budget/widgets/globalSnackbar.dart';
import 'package:budget/widgets/openSnackbar.dart';
import 'package:budget/widgets/settingsContainers.dart';
import 'package:budget/widgets/tappable.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

// Settings > Auto-capture payments: turn on bank SMS and UPI notification
// capture, then confirm each payment found (or dismiss it).

IconData _icon(IconData outlined, IconData rounded) =>
    appStateSettings["outlinedIcons"] ? outlined : rounded;

bool _reviewPageOpen = false;

/// Opens the review page, unless it is already on screen
void openDetectedPaymentsPage(BuildContext context) {
  if (_reviewPageOpen) return;
  pushRoute(context, DetectedPaymentsPage());
}

/// A payment arrived while the app is open: ask about it right away. One
/// payment gets a popup to add or ignore it; several open the review page.
/// Trusted payees' payments were added while the app is open: say so, with
/// Undo for a single one
Future<void> showAutoAddedPayments(List<AddedPayment> added) async {
  if (added.isEmpty) return;
  if (added.length == 1) {
    AddedPayment one = added.first;
    String who = one.payment.merchant ?? one.payment.source;
    openSnackbar(SnackbarMessage(
      title: "Added ₹" +
          (one.payment.amount == one.payment.amount.roundToDouble()
              ? one.payment.amount.toStringAsFixed(0)
              : one.payment.amount.toStringAsFixed(2)) +
          " · " +
          who,
      description: one.categoryName + " · trusted payee",
      icon: Icons.verified_rounded,
      actionLabel: "Undo",
      timeout: Duration(seconds: 6),
      onTap: () => undoAddedPayment(one.payment, one.transactionPk),
    ));
  } else {
    openSnackbar(SnackbarMessage(
      title:
          "Added " + added.length.toString() + " payments from trusted payees",
      description: "Check them in Transactions",
      icon: Icons.verified_rounded,
    ));
  }
}

Future<void> offerDetectedPayments(List<DetectedPayment> found) async {
  BuildContext? context = navigatorKey.currentContext;
  if (context == null || found.isEmpty || _reviewPageOpen) return;
  if (found.length > 1) {
    openDetectedPaymentsPage(context);
    return;
  }
  await openBottomSheet(
    context,
    PopupFramework(
      title: "Payment detected",
      subtitle: "Add it to Kharcha?",
      child: _PopupPayment(payment: found.first),
    ),
  );
}

/// The payment card in a popup, which closes once the payment is added or
/// ignored
class _PopupPayment extends StatefulWidget {
  const _PopupPayment({required this.payment});
  final DetectedPayment payment;

  @override
  State<_PopupPayment> createState() => _PopupPaymentState();
}

class _PopupPaymentState extends State<_PopupPayment> {
  bool closed = false;

  @override
  void initState() {
    super.initState();
    pendingPayments.addListener(check);
  }

  @override
  void dispose() {
    pendingPayments.removeListener(check);
    super.dispose();
  }

  void check() {
    if (closed || !mounted) return;
    if (!pendingPayments.value.any((p) => p.id == widget.payment.id)) {
      closed = true;
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return _DetectedPaymentCard(
      payment: widget.payment,
      onChanged: (_) {},
    );
  }
}

class DetectedPaymentsPage extends StatefulWidget {
  const DetectedPaymentsPage({super.key});

  @override
  State<DetectedPaymentsPage> createState() => _DetectedPaymentsPageState();
}

class _DetectedPaymentsPageState extends State<DetectedPaymentsPage>
    with WidgetsBindingObserver {
  bool smsAllowed = false;
  bool notificationsAllowed = false;
  bool scanning = false;
  // What each card is set to, for "Add all"
  final Map<String, _Choice> choices = {};

  @override
  void initState() {
    super.initState();
    _reviewPageOpen = true;
    WidgetsBinding.instance.addObserver(this);
    refreshAccess();
    scan();
  }

  @override
  void dispose() {
    _reviewPageOpen = false;
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Back from the notification access screen
    if (state == AppLifecycleState.resumed) refreshAccess();
  }

  Future<void> refreshAccess() async {
    bool sms = await hasSmsPermission();
    bool notifications = await hasNotificationAccess();
    if (mounted)
      setState(() {
        smsAllowed = sms;
        notificationsAllowed = notifications;
      });
  }

  Future<void> scan() async {
    if (!paymentCaptureSupported) return;
    setState(() => scanning = true);
    int found = await scanForPayments();
    if (!mounted) return;
    setState(() => scanning = false);
    if (found > 0)
      openSnackbar(SnackbarMessage(
        title: found.toString() +
            (found == 1 ? " new payment found" : " new payments found"),
        icon: _icon(Icons.sms_outlined, Icons.sms_rounded),
      ));
  }

  Future<void> addAllReady() async {
    // Refunds are applied one by one, to the right payment
    List<DetectedPayment> ready = pendingPayments.value
        .where((p) => choices[p.id]?.ready == true && !p.isRefund)
        .toList();
    for (DetectedPayment payment in ready) {
      _Choice choice = choices[payment.id]!;
      await addDetectedPayment(payment,
          title: choice.title,
          category: choice.category!,
          wallet: choice.wallet!,
          rememberRule: choice.rememberRule);
    }
    savingHapticFeedback();
    openSnackbar(SnackbarMessage(
      title: "Added " + ready.length.toString() + " transactions",
      icon: _icon(Icons.check_circle_outlined, Icons.check_circle_rounded),
    ));
  }

  Widget setupCard() {
    if (!paymentCaptureSupported) {
      return Padding(
        padding: const EdgeInsetsDirectional.symmetric(horizontal: 18),
        child: TextFont(
          text:
              "Payment capture reads bank SMS and UPI app notifications, so it works in the Android app, not in a browser.",
          fontSize: 15,
          maxLines: 5,
          textColor: softTextColor(context),
        ),
      );
    }
    return Column(
      children: [
        SettingsContainerSwitch(
          title: "Bank SMS",
          description: smsAllowed || !captureSmsEnabled
              ? "Debit and credit SMS from your banks and cards"
              : "Allow SMS access to use this",
          icon: _icon(Icons.sms_outlined, Icons.sms_rounded),
          initialValue: captureSmsEnabled,
          onSwitched: (value) async {
            if (value) {
              bool allowed = await requestSmsPermission();
              if (!allowed) {
                openSnackbar(SnackbarMessage(
                  title: "SMS access not allowed",
                  description:
                      "Allow it in Android Settings > Apps > Kharcha > Permissions",
                  icon: _icon(
                      Icons.sms_failed_outlined, Icons.sms_failed_rounded),
                ));
                await updateSettings("captureSms", false,
                    updateGlobalState: false);
                setState(() {});
                return false;
              }
            }
            await updateSettings("captureSms", value, updateGlobalState: false);
            await syncCaptureOptions();
            await refreshAccess();
            if (value) scan();
          },
        ),
        SettingsContainerSwitch(
          title: "UPI app notifications",
          description: captureNotificationsEnabled && !notificationsAllowed
              ? "Turn on \"Kharcha payment capture\" in the list that opens"
              : "Google Pay, PhonePe, Paytm, BHIM, CRED and bank apps",
          icon:
              _icon(Icons.notifications_outlined, Icons.notifications_rounded),
          initialValue: captureNotificationsEnabled,
          onSwitched: (value) async {
            await updateSettings("captureNotifications", value,
                updateGlobalState: false);
            if (value && !notificationsAllowed)
              await openNotificationAccessSettings();
            setState(() {});
          },
        ),
        SettingsContainerSwitch(
          title: "Ask me right away",
          description:
              "A popup when the app is open, otherwise a notification with Review and Ignore",
          icon: _icon(
              Icons.notification_add_outlined, Icons.notification_add_rounded),
          initialValue: captureAlertsEnabled,
          onSwitched: (value) async {
            await updateSettings("captureAlerts", value,
                updateGlobalState: false);
            await syncCaptureOptions();
          },
        ),
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(18, 4, 18, 0),
          child: TextFont(
            text:
                "Messages are read on your phone only; nothing is sent anywhere. Payments wait here until you add them. Categories come from your auto-category rules and past entries.\n\nIf Android won't let you turn a switch on (\"restricted setting\"), open Android Settings > Apps > Kharcha, tap ⋮ > Allow restricted settings, then try again.",
            fontSize: 12.5,
            maxLines: 10,
            textColor: softTextColor(context),
          ),
        ),
        SettingsContainerOpenPage(
          openPage: TrustedPayeesPage(),
          title: "Trusted payees",
          description:
              "Added automatically after two adds to the same category",
          icon: Icons.verified_rounded,
        ),
        SettingsContainerOpenPage(
          openPage: EditAssociatedTitlesPage(),
          title: "Auto-category rules",
          description: "Words like \"Zomato\" that pick a category",
          icon: _icon(Icons.rule_outlined, Icons.rule_rounded),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return PageFramework(
      dragDownToDismiss: true,
      title: "Detected payments",
      actions: [
        if (paymentCaptureSupported)
          IconButton(
            tooltip: "Scan now",
            onPressed: scanning ? null : scan,
            icon: scanning
                ? SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : Icon(_icon(Icons.refresh_outlined, Icons.refresh_rounded)),
          ),
      ],
      listWidgets: [
        setupCard(),
        SizedBox(height: 10),
        ValueListenableBuilder<List<DetectedPayment>>(
          valueListenable: pendingPayments,
          builder: (context, payments, _) {
            if (payments.isEmpty) {
              if (!paymentCaptureSupported) return SizedBox.shrink();
              return Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(18, 20, 18, 20),
                child: Column(
                  children: [
                    Icon(_icon(Icons.inbox_outlined, Icons.inbox_rounded),
                        size: 44, color: softTextColor(context)),
                    SizedBox(height: 8),
                    TextFont(
                      text: captureSmsEnabled || captureNotificationsEnabled
                          ? "No new payments. New ones appear here when you open the app."
                          : "Turn on Bank SMS or UPI app notifications above.",
                      fontSize: 15,
                      maxLines: 3,
                      textAlign: TextAlign.center,
                      textColor: softTextColor(context),
                    ),
                  ],
                ),
              );
            }
            int ready =
                payments.where((p) => choices[p.id]?.ready == true).length;
            return Column(
              children: [
                Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(18, 0, 18, 6),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextFont(
                          text: payments.length.toString() +
                              (payments.length == 1
                                  ? " payment to review"
                                  : " payments to review"),
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      if (ready > 1)
                        Button(
                          label: "Add " + ready.toString(),
                          icon: _icon(
                              Icons.done_all_outlined, Icons.done_all_rounded),
                          onTap: addAllReady,
                        ),
                    ],
                  ),
                ),
                for (DetectedPayment payment in payments)
                  _DetectedPaymentCard(
                    key: ValueKey(payment.id),
                    payment: payment,
                    onChanged: (choice) =>
                        setState(() => choices[payment.id] = choice),
                  ),
                Padding(
                  padding: const EdgeInsetsDirectional.only(top: 4, bottom: 20),
                  child: TextButton(
                    onPressed: () => dismissAllPayments(),
                    child: Text("Dismiss all"),
                  ),
                ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _Choice {
  _Choice(this.title, this.category, this.wallet, this.rememberRule);
  final String title;
  final TransactionCategory? category;
  final TransactionWallet? wallet;
  final bool rememberRule;
  bool get ready => category != null && wallet != null;
}

class _DetectedPaymentCard extends StatefulWidget {
  const _DetectedPaymentCard(
      {required this.payment, required this.onChanged, super.key});
  final DetectedPayment payment;
  final void Function(_Choice) onChanged;

  @override
  State<_DetectedPaymentCard> createState() => _DetectedPaymentCardState();
}

class _DetectedPaymentCardState extends State<_DetectedPaymentCard> {
  late final TextEditingController title =
      TextEditingController(text: widget.payment.merchant ?? "");
  TransactionCategory? category;
  TransactionWallet? wallet;
  bool pickedCategory = false;
  bool rememberRule = false;
  bool showMessage = false;
  bool adding = false;
  // Refunds and cashback: the payment they belong to, and whether to add
  // them as income instead
  Transaction? refundOriginal;
  bool refundAsIncome = false;

  @override
  void initState() {
    super.initState();
    title.addListener(report);
    Future.delayed(Duration.zero, suggest);
  }

  @override
  void dispose() {
    title.dispose();
    super.dispose();
  }

  void report() =>
      widget.onChanged(_Choice(title.text, category, wallet, rememberRule));

  Future<void> suggest() async {
    List<TransactionWallet> wallets =
        Provider.of<AllWallets>(context, listen: false).list;
    TransactionWallet? suggestedWallet =
        suggestWallet(widget.payment, wallets) ??
            Provider.of<AllWallets>(context, listen: false)
                .indexedByPk[appStateSettings["selectedWalletPk"]];
    TransactionCategory? suggestedCategory =
        await suggestCategory(widget.payment.merchant);
    Transaction? original = widget.payment.isRefund
        ? await findRefundOriginal(widget.payment)
        : null;
    if (!mounted) return;
    setState(() {
      wallet = suggestedWallet;
      if (!pickedCategory) category = suggestedCategory;
      refundOriginal = original;
    });
    report();
  }

  Future<void> applyThisRefund() async {
    if (refundOriginal == null || adding) return;
    setState(() => adding = true);
    await applyRefund(widget.payment, refundOriginal!);
    savingHapticFeedback();
    openSnackbar(SnackbarMessage(
      title: (widget.payment.kind == "cashback" ? "Cashback" : "Refund") +
          " taken off " +
          (refundOriginal!.name.trim().isEmpty
              ? "the payment"
              : refundOriginal!.name.trim()),
      description: "It won't count as income",
      icon: Icons.undo_rounded,
    ));
  }

  Widget refundBox(AllWallets allWallets) {
    Transaction original = refundOriginal!;
    return Container(
      margin: const EdgeInsetsDirectional.only(top: 6),
      padding: const EdgeInsetsDirectional.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.secondaryContainer,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(Icons.undo_rounded,
              size: 20,
              color: Theme.of(context).colorScheme.onSecondaryContainer),
          SizedBox(width: 10),
          Expanded(
            child: TextFont(
              text: (widget.payment.kind == "cashback"
                      ? "Cashback on "
                      : "Refund for ") +
                  (original.name.trim().isEmpty
                      ? "a payment"
                      : original.name.trim()) +
                  " · " +
                  convertToMoney(allWallets, original.amount.abs()) +
                  " on " +
                  getWordedDateShort(original.dateCreated) +
                  ". Applying it lowers that payment instead of counting as income.",
              fontSize: 13.5,
              maxLines: 4,
              textColor: Theme.of(context).colorScheme.onSecondaryContainer,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> pickCategory() async {
    MainAndSubcategory picked = await selectCategorySequence(
      context,
      selectedCategory: category,
      setSelectedCategory: (_) {},
      selectedSubCategory: null,
      setSelectedSubCategory: (_) {},
      selectedIncomeInitial: !widget.payment.isDebit,
      allowReorder: false,
    );
    if (picked.main == null || !mounted) return;
    setState(() {
      category = picked.sub ?? picked.main;
      pickedCategory = true;
      // Remember this payee next time, unless there's no name to match
      rememberRule = title.text.trim().length >= 2;
    });
    report();
  }

  Future<void> pickWallet() async {
    TransactionWallet? picked = await selectWalletPopup(context,
        selectedWallet: wallet, allowEditWallet: false);
    // Cancelling the picker keeps the current account
    if (mounted && (picked as dynamic) is TransactionWallet) {
      setState(() => wallet = picked);
      report();
    }
  }

  Future<void> add() async {
    if (category == null || wallet == null || adding) return;
    setState(() => adding = true);
    String name = title.text.trim();
    AddedPayment added = await addDetectedPayment(widget.payment,
        title: name,
        category: category!,
        wallet: wallet!,
        rememberRule: rememberRule);
    savingHapticFeedback();
    openSnackbar(SnackbarMessage(
      title: "Added " +
          convertToMoney(Provider.of<AllWallets>(context, listen: false),
              widget.payment.amount,
              currencyKey: wallet!.currency, decimals: wallet!.decimals),
      description: added.becameTrusted
          ? (widget.payment.merchant ?? name) +
              " is now trusted: next time it's added to " +
              category!.name +
              " automatically"
          : name == ""
              ? category!.name
              : name,
      icon: _icon(Icons.check_circle_outlined, Icons.check_circle_rounded),
      timeout: Duration(milliseconds: added.becameTrusted ? 6000 : 3500),
    ));
  }

  Widget chip(
      {required Widget leading,
      required String label,
      required VoidCallback onTap,
      bool warn = false}) {
    ColorScheme scheme = Theme.of(context).colorScheme;
    return Tappable(
      color: warn
          ? getColor(context, "warningOrange").withOpacity(0.16)
          : getColor(context, "lightDarkAccent"),
      borderRadius: 100,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(6, 4, 12, 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            leading,
            SizedBox(width: 6),
            Flexible(
              child: TextFont(
                text: label,
                fontSize: 13.5,
                maxLines: 1,
                textColor: warn
                    ? getColor(context, "warningOrange")
                    : scheme.onSurface,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    DetectedPayment payment = widget.payment;
    AllWallets allWallets = Provider.of<AllWallets>(context);
    Color amountColor = payment.isDebit
        ? getColor(context, "expenseAmount")
        : getColor(context, "incomeAmount");
    String where = payment.source +
        (payment.bank != null && payment.source == "SMS"
            ? " · " + payment.bank!
            : "") +
        (payment.accountDigits != null ? " ••" + payment.accountDigits! : "") +
        " · " +
        getWordedDateShort(payment.time,
            includeYear: payment.time.year != DateTime.now().year) +
        ", " +
        getWordedTime(null, payment.time);
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(14, 0, 14, 10),
      child: Container(
        decoration: BoxDecoration(
          color: getColor(context, "lightDarkAccentHeavyLight"),
          borderRadius: BorderRadius.circular(18),
          boxShadow: boxShadowCheck(boxShadowGeneral(context)),
        ),
        padding: const EdgeInsetsDirectional.fromSTEB(14, 12, 14, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: title,
                    textCapitalization: TextCapitalization.words,
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                    decoration: InputDecoration(
                      isDense: true,
                      border: InputBorder.none,
                      hintText: payment.isDebit ? "Paid to…" : "Received from…",
                    ),
                  ),
                ),
                TextFont(
                  text: (payment.isDebit ? "−" : "+") +
                      convertToMoney(allWallets, payment.amount,
                          currencyKey: wallet?.currency,
                          decimals: wallet?.decimals),
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  textColor: amountColor,
                ),
              ],
            ),
            Tappable(
              color: Colors.transparent,
              borderRadius: 8,
              onTap: () => setState(() => showMessage = !showMessage),
              child: Padding(
                padding: const EdgeInsetsDirectional.symmetric(vertical: 2),
                child: TextFont(
                  text: where + (showMessage ? "" : "  ·  Show message"),
                  fontSize: 12.5,
                  maxLines: 2,
                  textColor: softTextColor(context),
                ),
              ),
            ),
            if (showMessage)
              Padding(
                padding: const EdgeInsetsDirectional.only(top: 4, bottom: 4),
                child: TextFont(
                  text: payment.text,
                  fontSize: 12.5,
                  maxLines: 10,
                  textColor: softTextColor(context),
                ),
              ),
            if (payment.isRefund &&
                refundOriginal != null &&
                !refundAsIncome) ...[
              refundBox(allWallets),
              SizedBox(height: 6),
              Row(
                children: [
                  TextButton(
                    onPressed: () => dismissPayment(payment),
                    child: Text("Dismiss"),
                  ),
                  TextButton(
                    onPressed: () => setState(() => refundAsIncome = true),
                    child: Text("Add as income"),
                  ),
                  Spacer(),
                  Button(
                    label: "Apply refund",
                    icon: Icons.undo_rounded,
                    disabled: adding,
                    onTap: applyThisRefund,
                  ),
                ],
              ),
            ] else ...[
              if (payment.isRefund && refundOriginal == null)
                Padding(
                  padding: const EdgeInsetsDirectional.only(top: 4),
                  child: TextFont(
                    text: "No matching payment found for this " +
                        (payment.kind ?? "refund") +
                        ". Add it as income, or dismiss it.",
                    fontSize: 12.5,
                    maxLines: 3,
                    textColor: getColor(context, "warningOrange"),
                  ),
                ),
              SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  chip(
                    leading: category == null
                        ? Icon(Icons.help_outline_rounded,
                            size: 22, color: getColor(context, "warningOrange"))
                        : CategoryIcon(
                            category: category,
                            categoryPk: category!.categoryPk,
                            size: 16,
                            sizePadding: 6,
                            margin: EdgeInsetsDirectional.zero,
                            borderRadius: 100,
                            canEditByLongPress: false,
                          ),
                    label: category?.name ?? "Choose category",
                    onTap: pickCategory,
                    warn: category == null,
                  ),
                  chip(
                    leading: Icon(
                        _icon(Icons.account_balance_wallet_outlined,
                            Icons.account_balance_wallet_rounded),
                        size: 20),
                    label: wallet?.name ?? "Choose account",
                    onTap: pickWallet,
                    warn: wallet == null,
                  ),
                ],
              ),
              if (pickedCategory && category != null && title.text.trim() != "")
                CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsetsDirectional.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: rememberRule,
                  onChanged: (value) {
                    setState(() => rememberRule = value == true);
                    report();
                  },
                  title: Text("Always use " +
                      category!.name +
                      " for \"" +
                      title.text.trim() +
                      "\""),
                ),
              SizedBox(height: 6),
              Row(
                children: [
                  TextButton(
                    onPressed: () => dismissPayment(payment),
                    child: Text("Dismiss"),
                  ),
                  Spacer(),
                  Button(
                    label: payment.isDebit ? "Add expense" : "Add income",
                    icon: _icon(Icons.add_outlined, Icons.add_rounded),
                    disabled: category == null || wallet == null || adding,
                    onTap: add,
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
