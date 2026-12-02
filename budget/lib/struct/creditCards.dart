import 'package:budget/database/tables.dart';
import 'package:budget/functions.dart';
import 'package:budget/pages/addWalletPage.dart';
import 'package:budget/struct/creditCardBilling.dart';
import 'package:budget/struct/currencyFunctions.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:drift/drift.dart' hide Column;

export 'package:budget/struct/creditCardBilling.dart';

// Credit card accounts: an account becomes a credit card when it has a bill
// day. Purchases are ordinary expenses on that account; paying the bill
// brings money into it. The bill maths is in creditCardBilling.dart.

bool isCreditCard(TransactionWallet? wallet) =>
    wallet != null && wallet.billDay != null;

int cardBufferDays(TransactionWallet wallet) => wallet.billBufferDays ?? 0;

double cardCreditLimit(TransactionWallet wallet) => wallet.creditLimit ?? 0;

CreditCardStatus creditCardStatusFor(
  TransactionWallet card,
  List<Transaction> transactions, {
  DateTime? today,
}) {
  return calculateCreditCardStatus(
    entries: [
      for (Transaction transaction in transactions)
        CardEntry(transaction.dateCreated, transaction.amount),
    ],
    creditLimit: cardCreditLimit(card),
    billDay: card.billDay ?? 1,
    bufferDays: cardBufferDays(card),
    today: today ?? DateTime.now(),
    decimals: card.decimals,
  );
}

Stream<CreditCardStatus> watchCreditCardStatus(TransactionWallet card) {
  return database
      .watchCreditCardEntries(card.walletPk)
      .map((transactions) => creditCardStatusFor(card, transactions));
}

String cardBillPaymentTitle(TransactionWallet card) =>
    card.name + " bill payment";

// Pays [amount] (in the card's currency) into the card from another account
// of yours. Recorded as a transfer, so it is not counted as spending.
Future<void> payCardBillFromAccount({
  required AllWallets allWallets,
  required TransactionWallet card,
  required TransactionWallet fromWallet,
  required double amount,
  required DateTime date,
}) async {
  if (amount <= 0) throw ("Enter an amount to pay");
  if (fromWallet.walletPk == card.walletPk)
    throw ("Choose a different account to pay from");

  double ratio = 1;
  if ((card.currency ?? "") != "" &&
      (fromWallet.currency ?? "") != "" &&
      card.currency != fromWallet.currency) {
    ratio =
        amountRatioFromToCurrency(card.currency!, fromWallet.currency!) ?? 1;
  }
  String note = cardBillPaymentTitle(card) +
      "\n" +
      getWalletStringName(allWallets, fromWallet) +
      " → " +
      getWalletStringName(allWallets, card);

  // Same pairing as the app's own transfers (see TransferBalancePopup)
  String? cardSidePk = await createCorrectionTransaction(
    amount.abs(),
    card,
    note: note,
    dateTime: date.add(Duration(seconds: 1)),
    title: cardBillPaymentTitle(card),
  );
  await createCorrectionTransaction(
    amount.abs() * ratio * -1,
    fromWallet,
    pairedTransactionFk: cardSidePk,
    note: note,
    dateTime: date,
    title: cardBillPaymentTitle(card),
  );
}

// Records that someone else paid [amount] of the card bill, from money that is
// not in the app. The card's balance goes down, none of your accounts change,
// and it is not counted as income.
//
// If [recordAsLoan] is true, it is also added under Loans as money you
// borrowed from [paidBy] (a long-term loan, so you can record repayments
// against it later). An open borrowed loan with the same name is reused.
Future<void> payCardBillBySomeoneElse({
  required TransactionWallet card,
  required double amount,
  required DateTime date,
  required String paidBy,
  required bool recordAsLoan,
}) async {
  if (amount <= 0) throw ("Enter an amount to pay");
  String name = paidBy.trim();
  if (recordAsLoan && name == "")
    throw ("Enter who paid, so the loan can be recorded under their name");

  String title = name == ""
      ? cardBillPaymentTitle(card)
      : card.name + " bill paid by " + name;
  String? loanPk;
  if (recordAsLoan) {
    loanPk = (await findOrCreateBorrowedLoan(name, card)).objectivePk;
  }

  await createCorrectionTransaction(
    amount.abs(),
    card,
    note: recordAsLoan ? "Borrowed from " + name : "Paid outside the app",
    dateTime: date,
    title: title,
    objectiveLoanPk: loanPk,
  );
}

Future<Objective> findOrCreateBorrowedLoan(
    String personName, TransactionWallet card) async {
  String wanted = personName.trim().toLowerCase();
  List<Objective> loans = await database.getAllObjectives(
    objectiveType: ObjectiveType.loan,
    isArchived: false,
  );
  for (Objective loan in loans) {
    // income == false is a loan you borrowed
    if (loan.income == false &&
        loan.amount >= 0 &&
        loan.name.trim().toLowerCase() == wanted) {
      return loan;
    }
  }
  int count = (await database.getTotalCountOfObjectives(
          objectiveType: ObjectiveType.loan))[0] ??
      0;
  int rowId = await database.createOrUpdateObjective(
    insert: true,
    Objective(
      objectivePk: "-1",
      type: ObjectiveType.loan,
      name: personName.trim(),
      amount: 0,
      order: count,
      colour: null,
      dateCreated: DateTime.now(),
      endDate: null,
      dateTimeModified: null,
      iconName: "coin.png",
      emojiIconName: null,
      income: false,
      pinned: true,
      archived: false,
      walletFk: card.walletPk,
    ),
  );
  return await database.getObjectiveFromRowId(rowId);
}

// Keeps whatever else is stored on [wallet] and changes only its card settings
TransactionWallet withCardSettings(
  TransactionWallet wallet, {
  required bool enabled,
  double? creditLimit,
  int? billDay,
  int? bufferDays,
}) {
  if (!enabled) {
    return wallet.copyWith(
      creditLimit: const Value(null),
      billDay: const Value(null),
      billBufferDays: const Value(null),
    );
  }
  return wallet.copyWith(
    creditLimit: Value(creditLimit ?? 0),
    billDay: Value((billDay ?? 1).clamp(1, 31)),
    billBufferDays: Value((bufferDays ?? 0).clamp(0, 365)),
  );
}
