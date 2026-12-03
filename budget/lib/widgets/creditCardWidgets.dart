import 'package:budget/colors.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/functions.dart';
import 'package:budget/pages/addTransactionPage.dart';
import 'package:budget/pages/editWalletsPage.dart';
import 'package:budget/pages/walletDetailsPage.dart';
import 'package:budget/struct/creditCards.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/button.dart';
import 'package:budget/widgets/framework/popupFramework.dart';
import 'package:budget/widgets/globalSnackbar.dart';
import 'package:budget/widgets/openBottomSheet.dart';
import 'package:budget/widgets/openSnackbar.dart';
import 'package:budget/widgets/selectAmount.dart';
import 'package:budget/widgets/settingsContainers.dart';
import 'package:budget/widgets/tappable.dart';
import 'package:budget/widgets/tappableTextEntry.dart';
import 'package:budget/widgets/textInput.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:budget/pages/settingsPage.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

// Screens for credit card accounts. The logic is in struct/creditCards.dart.

String _money(BuildContext context, TransactionWallet card, double amount,
    {bool listen = true}) {
  return convertToMoney(
    Provider.of<AllWallets>(context, listen: listen),
    amount,
    currencyKey: card.currency,
    decimals: card.decimals,
  );
}

String _date(DateTime date) {
  bool otherYear = date.year != DateTime.now().year;
  return getWordedDateShort(date, includeYear: otherYear);
}

IconData _icon(IconData outlined, IconData rounded) =>
    appStateSettings["outlinedIcons"] ? outlined : rounded;

// ---------------------------------------------------------------------------
// Summary of one card: bill due, unbilled, available limit, Pay bill
// ---------------------------------------------------------------------------

class CreditCardSummary extends StatefulWidget {
  const CreditCardSummary({
    required this.card,
    this.showName = false,
    this.openAccountOnTap = false,
    super.key,
  });

  final TransactionWallet card;
  final bool showName;
  final bool openAccountOnTap;

  @override
  State<CreditCardSummary> createState() => _CreditCardSummaryState();
}

class _CreditCardSummaryState extends State<CreditCardSummary> {
  // Kept between rebuilds so the summary does not flicker
  late Stream<CreditCardStatus> statusStream =
      watchCreditCardStatus(widget.card);

  TransactionWallet get card => widget.card;
  bool get showName => widget.showName;
  bool get openAccountOnTap => widget.openAccountOnTap;

  @override
  void didUpdateWidget(covariant CreditCardSummary oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.card != widget.card) {
      statusStream = watchCreditCardStatus(widget.card);
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<CreditCardStatus>(
      stream: statusStream,
      builder: (context, snapshot) {
        if (!snapshot.hasData) return SizedBox(height: 120);
        return _buildCard(context, snapshot.data!);
      },
    );
  }

  Widget _stat(BuildContext context, String label, String value,
      {Color? color}) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextFont(
            text: label,
            fontSize: 13,
            textColor: getColor(context, "textLight"),
          ),
          SizedBox(height: 2),
          TextFont(
            text: value,
            fontSize: 16,
            fontWeight: FontWeight.bold,
            textColor: color,
            maxLines: 1,
            autoSizeText: true,
            minFontSize: 10,
          ),
        ],
      ),
    );
  }

  Widget _buildCard(BuildContext context, CreditCardStatus status) {
    ColorScheme scheme = Theme.of(context).colorScheme;
    Color base = HexColor(card.colour, defaultColor: scheme.primary);
    HSLColor hsl = HSLColor.fromColor(base);
    Color top =
        hsl.withLightness((hsl.lightness * 0.85).clamp(0.22, 0.5)).toColor();
    Color bottom =
        hsl.withLightness((hsl.lightness * 0.5).clamp(0.12, 0.32)).toColor();
    Color onCard = Colors.white;
    Color onCardSoft = Colors.white.withOpacity(0.75);

    Color dueColor = status.isOverdue
        ? getColor(context, "unPaidOverdue")
        : getColor(context, "unPaidUpcoming");
    bool hasBill = status.billedDue > 0;
    String countdown = !hasBill
        ? "Nothing to pay"
        : status.isOverdue
            ? "Overdue"
            : status.daysUntilDue == 0
                ? "Due today"
                : status.daysUntilDue == 1
                    ? "Due tomorrow"
                    : "Due in " + status.daysUntilDue.toString() + " days";

    // The card itself, like a bank app
    Widget plastic = Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: LinearGradient(
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
          colors: [top, bottom],
        ),
      ),
      padding: const EdgeInsetsDirectional.fromSTEB(18, 16, 18, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: TextFont(
                  text: showName ? card.name : "Credit card",
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  maxLines: 1,
                  textColor: onCard,
                ),
              ),
              Icon(
                _icon(Icons.credit_card_outlined, Icons.credit_card_rounded),
                color: onCardSoft,
              ),
              if (openAccountOnTap)
                Icon(
                  _icon(Icons.chevron_right_outlined,
                      Icons.chevron_right_rounded),
                  color: onCardSoft,
                ),
            ],
          ),
          SizedBox(height: 14),
          TextFont(
            text: "Available",
            fontSize: 12.5,
            textColor: onCardSoft,
          ),
          TextFont(
            text: _money(context, card, status.availableLimit),
            fontSize: 28,
            fontWeight: FontWeight.bold,
            textColor: status.availableLimit < 0 ? Color(0xFFFFB4AB) : onCard,
            maxLines: 1,
            autoSizeText: true,
            minFontSize: 16,
          ),
          SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: LinearProgressIndicator(
              value: status.usedFraction,
              minHeight: 6,
              backgroundColor: Colors.white.withOpacity(0.22),
              color:
                  status.usedFraction >= 0.9 ? Color(0xFFFFB4AB) : Colors.white,
            ),
          ),
          SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: TextFont(
                  text: "Used " + _money(context, card, status.totalOwed),
                  fontSize: 12,
                  textColor: onCardSoft,
                ),
              ),
              TextFont(
                text: "Limit " + _money(context, card, status.creditLimit),
                fontSize: 12,
                textColor: onCardSoft,
              ),
            ],
          ),
        ],
      ),
    );

    Widget billTile({
      required String label,
      required String amount,
      required String line1,
      String? pill,
      Color? pillColor,
      Color? amountColor,
    }) {
      return Expanded(
        child: Container(
          padding: const EdgeInsetsDirectional.fromSTEB(14, 12, 12, 12),
          decoration: BoxDecoration(
            color: getColor(context, "lightDarkAccentHeavyLight"),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextFont(
                text: label,
                fontSize: 12.5,
                textColor: softTextColor(context),
              ),
              SizedBox(height: 2),
              // FittedBox rather than auto-size text, so the two tiles can
              // be measured to the same height
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: TextFont(
                  text: amount,
                  fontSize: 19,
                  fontWeight: FontWeight.bold,
                  textColor: amountColor,
                  maxLines: 1,
                ),
              ),
              SizedBox(height: 4),
              TextFont(
                text: line1,
                fontSize: 12,
                maxLines: 2,
                textColor: softTextColor(context),
              ),
              if (pill != null) ...[
                SizedBox(height: 6),
                Container(
                  padding: const EdgeInsetsDirectional.symmetric(
                      horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: (pillColor ?? scheme.primary).withOpacity(0.15),
                    borderRadius: BorderRadius.circular(100),
                  ),
                  child: TextFont(
                    text: pill,
                    fontSize: 11.5,
                    fontWeight: FontWeight.bold,
                    textColor: pillColor ?? scheme.primary,
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    }

    Widget content = Padding(
      padding: const EdgeInsetsDirectional.all(8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          plastic,
          SizedBox(height: 8),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                billTile(
                  label: "Current bill",
                  amount: hasBill
                      ? _money(context, card, status.billedDue)
                      : "Paid",
                  amountColor: hasBill ? dueColor : null,
                  line1: hasBill
                      ? "Billed " +
                          _date(status.lastBillDate) +
                          ", due " +
                          _date(status.lastBillDueDate)
                      : "Billed " + _date(status.lastBillDate),
                  pill: countdown,
                  pillColor: !hasBill
                      ? getColor(context, "incomeAmount")
                      : status.isOverdue || status.daysUntilDue <= 3
                          ? getColor(context, "unPaidOverdue")
                          : dueColor,
                ),
                SizedBox(width: 8),
                billTile(
                  label: "Next bill so far",
                  amount: _money(context, card, status.unbilled),
                  line1: "Bills " +
                      _date(status.nextBillDate) +
                      ", due " +
                      _date(status.nextBillDueDate),
                ),
              ],
            ),
          ),
          if (status.creditBalance > 0)
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(6, 8, 6, 0),
              child: TextFont(
                text: _money(context, card, status.creditBalance) +
                    " paid in extra; it will go towards the next bill",
                fontSize: 12,
                maxLines: 2,
                textColor: softTextColor(context),
              ),
            ),
          SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Button(
                  label: hasBill
                      ? "Pay bill · " + _money(context, card, status.billedDue)
                      : "Pay bill",
                  icon: _icon(Icons.payments_outlined, Icons.payments_rounded),
                  expandedLayout: true,
                  onTap: () => openPayCardBillPopup(context, card),
                ),
              ),
            ],
          ),
        ],
      ),
    );

    return Tappable(
      color: getColor(context, "lightDarkAccent"),
      borderRadius: 24,
      onTap: openAccountOnTap
          ? () => pushRoute(context, WalletDetailsPage(wallet: card))
          : null,
      child: content,
    );
  }
}

// ---------------------------------------------------------------------------
// "Credit card bills" section, shown at the top of Upcoming
// ---------------------------------------------------------------------------

class CreditCardBillsSection extends StatelessWidget {
  const CreditCardBillsSection({this.padding, super.key});
  final EdgeInsetsDirectional? padding;

  @override
  Widget build(BuildContext context) {
    List<TransactionWallet> cards = Provider.of<AllWallets>(context)
        .list
        .where((wallet) => isCreditCard(wallet))
        .toList();
    if (cards.isEmpty) return SizedBox.shrink();
    return Padding(
      padding: padding ?? EdgeInsetsDirectional.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 5, bottom: 8),
            child: TextFont(
              text: "Credit card bills",
              fontSize: 17,
              fontWeight: FontWeight.bold,
            ),
          ),
          for (TransactionWallet card in cards)
            Padding(
              padding: const EdgeInsetsDirectional.only(bottom: 10),
              child: CreditCardSummary(
                key: ValueKey(card.walletPk),
                card: card,
                showName: true,
                openAccountOnTap: true,
              ),
            ),
          SizedBox(height: 6),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Pay bill
// ---------------------------------------------------------------------------

Future openPayCardBillPopup(
    BuildContext context, TransactionWallet card) async {
  CreditCardStatus status = await watchCreditCardStatus(card).first;
  return await openBottomSheet(
    context,
    fullSnap: true,
    popupWithKeyboard: false,
    PayCardBillPopup(card: card, status: status),
  );
}

class PayCardBillPopup extends StatefulWidget {
  const PayCardBillPopup({required this.card, required this.status, super.key});
  final TransactionWallet card;
  final CreditCardStatus status;

  @override
  State<PayCardBillPopup> createState() => _PayCardBillPopupState();
}

class _PayCardBillPopupState extends State<PayCardBillPopup> {
  late double amount = widget.status.billedDue > 0
      ? widget.status.billedDue
      : widget.status.totalOwed;
  bool paidBySomeoneElse = false;
  TransactionWallet? fromWallet;
  String paidBy = "";
  bool recordAsLoan = false;
  DateTime date = DateTime.now();
  bool saving = false;

  TransactionWallet get card => widget.card;

  void _enterAmount() {
    openBottomSheet(
      context,
      fullSnap: true,
      PopupFramework(
        title: "Amount paid",
        hasPadding: false,
        underTitleSpace: false,
        child: SelectAmount(
          padding: EdgeInsetsDirectional.symmetric(horizontal: 18),
          onlyShowCurrencyIcon: true,
          amountPassed: amount.toString(),
          currencyKey: card.currency,
          decimals: card.decimals == 2 ? null : card.decimals,
          setSelectedAmount: (value, _) {
            setState(() {
              amount = value.abs();
            });
          },
          next: () => popRoute(context),
          nextLabel: "set-amount".tr(),
        ),
      ),
    );
  }

  Future<void> _chooseAccount() async {
    TransactionWallet? result = await selectWalletPopup(
      context,
      selectedWallet: fromWallet,
      allowEditWallet: false,
      removeWalletPks: [card.walletPk],
      title: "Pay from",
    );
    if (result != null)
      setState(() {
        fromWallet = result;
      });
  }

  void _error(Object error) {
    openSnackbar(
      SnackbarMessage(
        title: "an-error-occured".tr(),
        description: error.toString(),
        icon: _icon(Icons.warning_outlined, Icons.warning_rounded),
      ),
    );
  }

  Future<void> _save() async {
    if (saving) return;
    if (amount <= 0) return _error("Enter the amount paid");
    if (!paidBySomeoneElse && fromWallet == null) {
      await _chooseAccount();
      if (fromWallet == null) return;
    }
    setState(() {
      saving = true;
    });
    try {
      if (paidBySomeoneElse) {
        await payCardBillBySomeoneElse(
          card: card,
          amount: amount,
          date: date,
          paidBy: paidBy,
          recordAsLoan: recordAsLoan,
        );
      } else {
        await payCardBillFromAccount(
          allWallets: Provider.of<AllWallets>(context, listen: false),
          card: card,
          fromWallet: fromWallet!,
          amount: amount,
          date: date,
        );
      }
      savingHapticFeedback();
      openSnackbar(
        SnackbarMessage(
          title: "Payment recorded",
          description: _money(context, card, amount, listen: false) +
              " paid on " +
              card.name +
              (paidBySomeoneElse && recordAsLoan
                  ? ", added to Loans as borrowed from " + paidBy.trim()
                  : ""),
          icon: _icon(Icons.check_circle_outlined, Icons.check_circle_rounded),
        ),
      );
      popRoute(context, true);
    } catch (e) {
      setState(() {
        saving = false;
      });
      _error(e);
    }
  }

  Widget _quickAmount(String label, double value) {
    bool selected = (amount - value).abs() < 0.0001;
    return Padding(
      padding: const EdgeInsetsDirectional.symmetric(horizontal: 4),
      child: Tappable(
        borderRadius: 12,
        color: selected
            ? Theme.of(context).colorScheme.secondaryContainer
            : getColor(context, "lightDarkAccent"),
        onTap: () => setState(() {
          amount = value;
        }),
        child: Padding(
          padding: const EdgeInsetsDirectional.symmetric(
              horizontal: 12, vertical: 8),
          child: TextFont(
            text: label + " " + _money(context, card, value),
            fontSize: 13,
          ),
        ),
      ),
    );
  }

  Widget _sourceOption(
      String label, IconData icon, bool selected, VoidCallback onTap) {
    return Expanded(
      child: Tappable(
        borderRadius: 14,
        color: selected
            ? Theme.of(context).colorScheme.secondaryContainer
            : getColor(context, "lightDarkAccent"),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsetsDirectional.symmetric(
              horizontal: 10, vertical: 12),
          child: Column(
            children: [
              Icon(icon,
                  color: selected
                      ? Theme.of(context).colorScheme.onSecondaryContainer
                      : null),
              SizedBox(height: 4),
              TextFont(
                text: label,
                fontSize: 14,
                textAlign: TextAlign.center,
                maxLines: 2,
                fontWeight: selected ? FontWeight.bold : FontWeight.normal,
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    CreditCardStatus status = widget.status;
    return PopupFramework(
      title: "Pay bill",
      subtitle: card.name +
          (status.billedDue > 0
              ? " · due " + _date(status.lastBillDueDate)
              : ""),
      child: Column(
        children: [
          TappableTextEntry(
            title: _money(context, card, amount),
            placeholder: _money(context, card, 0),
            onTap: _enterAmount,
            fontSize: 34,
            fontWeight: FontWeight.bold,
            internalPadding:
                EdgeInsetsDirectional.symmetric(vertical: 4, horizontal: 6),
            padding: EdgeInsetsDirectional.only(bottom: 8),
          ),
          Wrap(
            alignment: WrapAlignment.center,
            runSpacing: 6,
            children: [
              if (status.billedDue > 0) _quickAmount("Bill", status.billedDue),
              if (status.totalOwed > 0 &&
                  (status.totalOwed - status.billedDue).abs() > 0.0001)
                _quickAmount("All owed", status.totalOwed),
            ],
          ),
          SizedBox(height: 16),
          Row(
            children: [
              _sourceOption(
                "From my account",
                _icon(Icons.account_balance_outlined,
                    Icons.account_balance_rounded),
                !paidBySomeoneElse,
                () => setState(() {
                  paidBySomeoneElse = false;
                }),
              ),
              SizedBox(width: 10),
              _sourceOption(
                "Paid by someone else",
                _icon(Icons.person_outlined, Icons.person_rounded),
                paidBySomeoneElse,
                () => setState(() {
                  paidBySomeoneElse = true;
                }),
              ),
            ],
          ),
          SizedBox(height: 12),
          if (!paidBySomeoneElse)
            SettingsContainer(
              isOutlined: true,
              title: fromWallet == null ? "Choose account" : fromWallet!.name,
              description: "The money comes out of this account",
              icon: _icon(Icons.account_balance_wallet_outlined,
                  Icons.account_balance_wallet_rounded),
              onTap: _chooseAccount,
              horizontalPadding: 0,
            ),
          if (paidBySomeoneElse) ...[
            TextInput(
              labelText: "Who paid? (for example, Dad)",
              initialValue: paidBy,
              icon: _icon(Icons.person_outlined, Icons.person_rounded),
              padding: EdgeInsetsDirectional.zero,
              onChanged: (text) {
                setState(() {
                  paidBy = text;
                });
              },
            ),
            SizedBox(height: 6),
            SettingsContainerSwitch(
              title: "I owe them this money",
              description: recordAsLoan
                  ? "Also added under Loans as borrowed from them, so you can record repaying it"
                  : "Only records the payment. None of your accounts change",
              initialValue: recordAsLoan,
              onSwitched: (value) {
                setState(() {
                  recordAsLoan = value;
                });
              },
              icon: _icon(Icons.handshake_outlined, Icons.handshake_rounded),
              horizontalPadding: 0,
            ),
          ],
          SizedBox(height: 10),
          DateButton(
            internalPadding: EdgeInsetsDirectional.only(end: 5),
            initialSelectedDate: date,
            initialSelectedTime:
                TimeOfDay(hour: date.hour, minute: date.minute),
            setSelectedDate: (value) {
              date = value.copyWith(hour: date.hour, minute: date.minute);
            },
            setSelectedTime: (time) {
              date = date.copyWith(hour: time.hour, minute: time.minute);
            },
          ),
          SizedBox(height: 16),
          Button(
            label: saving ? "Saving..." : "Record payment",
            expandedLayout: true,
            disabled: saving || amount <= 0,
            onTap: _save,
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Card settings on the add/edit account page
// ---------------------------------------------------------------------------

class CreditCardSettingsEditor extends StatelessWidget {
  const CreditCardSettingsEditor({
    required this.enabled,
    required this.creditLimit,
    required this.billDay,
    required this.bufferDays,
    required this.currencyKey,
    required this.decimals,
    required this.onChanged,
    super.key,
  });

  final bool enabled;
  final double creditLimit;
  final int billDay;
  final int bufferDays;
  final String? currencyKey;
  final int decimals;
  final void Function(
      bool enabled, double creditLimit, int billDay, int bufferDays) onChanged;

  String _ordinal(int day) {
    if (day >= 11 && day <= 13) return day.toString() + "th";
    switch (day % 10) {
      case 1:
        return day.toString() + "st";
      case 2:
        return day.toString() + "nd";
      case 3:
        return day.toString() + "rd";
    }
    return day.toString() + "th";
  }

  void _enterLimit(BuildContext context) {
    openBottomSheet(
      context,
      fullSnap: true,
      PopupFramework(
        title: "Credit limit",
        hasPadding: false,
        underTitleSpace: false,
        child: SelectAmount(
          padding: EdgeInsetsDirectional.symmetric(horizontal: 18),
          onlyShowCurrencyIcon: true,
          amountPassed: creditLimit == 0 ? "" : creditLimit.toString(),
          currencyKey: currencyKey,
          decimals: decimals == 2 ? null : decimals,
          setSelectedAmount: (value, _) {
            onChanged(enabled, value.abs(), billDay, bufferDays);
          },
          next: () => popRoute(context),
          nextLabel: "set-amount".tr(),
        ),
      ),
    );
  }

  void _enterNumber(BuildContext context,
      {required String title,
      required String subtitle,
      required int current,
      required int minimum,
      required int maximum,
      required void Function(int) onSet}) {
    openBottomSheet(
      context,
      PopupFramework(
        title: title,
        subtitle: subtitle,
        child: SelectAmountValue(
          enableDecimal: false,
          amountPassed: current.toString(),
          setSelectedAmount: (value, text) {
            if (text == "") return;
            onSet(value.toInt().clamp(minimum, maximum));
          },
          next: () => popRoute(context),
          nextLabel: "Done",
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        SettingsContainerSwitch(
          title: "Credit card",
          description: "Track bills, due dates and the available limit",
          initialValue: enabled,
          isOutlined: true,
          onSwitched: (value) {
            onChanged(value, creditLimit, billDay, bufferDays);
          },
          icon: _icon(Icons.credit_card_outlined, Icons.credit_card_rounded),
        ),
        if (enabled) ...[
          SizedBox(height: 8),
          SettingsContainer(
            isOutlined: true,
            title: "Credit limit",
            description: creditLimit <= 0
                ? "Not set"
                : convertToMoney(
                    Provider.of<AllWallets>(context),
                    creditLimit,
                    currencyKey: currencyKey,
                    decimals: decimals,
                  ),
            icon: _icon(Icons.speed_outlined, Icons.speed_rounded),
            onTap: () => _enterLimit(context),
          ),
          SizedBox(height: 8),
          SettingsContainer(
            isOutlined: true,
            title: "Bill date",
            description: "The " +
                _ordinal(billDay) +
                " of every month. Purchases up to and on this day are on that bill",
            icon: _icon(Icons.event_outlined, Icons.event_rounded),
            onTap: () => _enterNumber(
              context,
              title: "Bill date",
              subtitle:
                  "Day of the month the bill is generated (1 to 31). In shorter months, the last day is used.",
              current: billDay,
              minimum: 1,
              maximum: 31,
              onSet: (value) =>
                  onChanged(enabled, creditLimit, value, bufferDays),
            ),
          ),
          SizedBox(height: 8),
          SettingsContainer(
            isOutlined: true,
            title: "Buffer days",
            description: bufferDays.toString() +
                (bufferDays == 1 ? " day" : " days") +
                " after the bill date the payment is due",
            icon: _icon(Icons.hourglass_bottom_outlined,
                Icons.hourglass_bottom_rounded),
            onTap: () => _enterNumber(
              context,
              title: "Buffer days",
              subtitle: "How many days after the bill date the bill is due.",
              current: bufferDays,
              minimum: 0,
              maximum: 365,
              onSet: (value) => onChanged(enabled, creditLimit, billDay, value),
            ),
          ),
        ],
      ],
    );
  }
}
