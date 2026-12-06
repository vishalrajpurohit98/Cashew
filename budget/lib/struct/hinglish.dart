import 'package:budget/struct/settings.dart';

// Kharcha's own screens were written in English directly rather than through
// the translation files. hing() gives the Hinglish wording for the most
// visible of them when the app language is Hinglish; anything not listed
// stays in English.

bool get appInHinglish => appStateSettings["locale"]?.toString() == "en_Hing";

String hing(String english) {
  if (!appInHinglish) return english;
  return hinglishText[english] ?? english;
}

const Map<String, String> hinglishText = {
  "Spent this month": "Is mahine ka kharcha",
  "Ask AI, or add by typing or speaking":
      "AI se poochho, ya likh ke ya bol ke add karo",
  "Add transactions by typing or speaking":
      "Likh ke ya bol ke transactions add karo",
  "Recurring": "Baar baar wale",
  "Goals & loans": "Goals aur Udhaar",
  "Savings, lent, borrowed": "Bachat, diya, liya",
  "Look": "Dikhawat",
  "App colours": "App ke Colors",
  "Make text, cards and amounts stand out more":
      "Text, cards aur amounts ko aur saaf dikhao",
  "Icon style": "Icon Style",
  "Category icons": "Category ke icons",
  "Money tools": "Paise ke Tools",
  "Auto-capture payments": "Payments apne aap pakdo",
  "Bank SMS and UPI app notifications": "Bank SMS aur UPI app ki notifications",
  "Auto-category rules": "Auto-category ke niyam",
  "Bill splitter": "Bill Splitter",
  "Split a bill; Loans then track who owes you":
      "Bill baanto; phir Udhaar mein dikhega kisko kitna dena hai",
  "Tax saver": "Tax Bachat",
  "Bills from SMS, with reminders before they're due":
      "SMS se bills, due date se pehle reminder ke saath",
  "PDF report": "PDF Report",
  "A month or a year to save or share":
      "Mahine ya saal ki report, save ya share karo",
  "Monthly summary": "Mahine ki Summary",
  "How each month went, compared with the one before":
      "Har mahina kaisa gaya, pichhle mahine se tulna",
  "Investments": "Nivesh",
  "Mutual funds and stocks at today's prices":
      "Mutual funds aur stocks, aaj ke bhaav pe",
  "Bills due": "Due Bills",
  "No bills waiting to be paid": "Koi bill baaki nahi",
  "Bill reminders": "Bill Reminders",
  "3 days before and on the due date, at 9 am":
      "Due date se 3 din pehle aur us din, subah 9 baje",
  "Include every transaction": "Har transaction shaamil karo",
  "A full list at the end of the report": "Report ke end mein poori list",
  "Check for updates": "Updates check karo",
  "Motion and font": "Animation aur Font",
  "Font, app animations, counting numbers":
      "Font, app animations, ginte hue numbers",
  "Vibrate on save and delete": "Save aur delete pe vibrate karo",
  "Quick add with +": "+ se jaldi add karo",
  "Show all transaction types": "Saare transaction types dikhao",
  "Monthly spending limit": "Mahine ki kharcha limit",
  "Set monthly limit": "Mahine ki limit set karo",
  "Set 0 to remove the limit": "Limit hatane ke liye 0 daalo",
  "Colourful backgrounds": "Rang-birange backgrounds",
  "Track your mutual funds and stocks at today's prices":
      "Apne mutual funds aur stocks aaj ke bhaav pe track karo",
  "Looked through the last 60 days of SMS": "Pichhle 60 din ke SMS dekh liye",
  "Theme, Language, CSV Import": "Theme, Bhasha, CSV Import",
  "Automatic sync with your Firebase project":
      "Aapke Firebase project ke saath apne aap sync",
  "Pay": "Pay karo",
};
