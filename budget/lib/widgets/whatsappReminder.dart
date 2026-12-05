import 'package:budget/colors.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/button.dart';
import 'package:budget/widgets/framework/popupFramework.dart';
import 'package:budget/widgets/openBottomSheet.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

/// The reminder text: who, how much, what for, and your UPI ID if you have
/// one saved
String whatsAppReminderText({
  required String name,
  required String amount,
  String? forWhat,
  String? upiId,
}) {
  String greeting = name.trim().isEmpty ? "Hi" : "Hi " + name.trim();
  String text = greeting +
      ", a gentle reminder: " +
      amount +
      " is pending from you" +
      (forWhat != null && forWhat.trim().isNotEmpty && forWhat != name
          ? " for " + forWhat.trim()
          : "") +
      ".";
  if (upiId != null && upiId.trim().isNotEmpty)
    text += " You can pay me on UPI: " + upiId.trim();
  return text + " Thanks!";
}

/// Opens WhatsApp with the reminder ready; you pick the contact there
Future<void> openWhatsAppReminder(
  BuildContext context, {
  required String name,
  required String amount,
  String? forWhat,
}) async {
  TextEditingController upi =
      TextEditingController(text: appStateSettings["myUpiId"] ?? "");
  TextEditingController message = TextEditingController(
      text: whatsAppReminderText(
          name: name, amount: amount, forWhat: forWhat, upiId: upi.text));
  upi.addListener(() {
    message.text = whatsAppReminderText(
        name: name, amount: amount, forWhat: forWhat, upiId: upi.text);
  });
  InputDecoration field(String hint, IconData icon) => InputDecoration(
        hintText: hint,
        prefixIcon: Icon(icon, size: 20),
        filled: true,
        fillColor: getColor(context, "canvasContainer"),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
      );
  await openBottomSheet(
    context,
    PopupFramework(
      title: "Remind on WhatsApp",
      subtitle: name + " owes you " + amount,
      child: Column(
        children: [
          TextField(
            controller: message,
            minLines: 3,
            maxLines: 6,
            textCapitalization: TextCapitalization.sentences,
            decoration: field("Message", Icons.chat_outlined),
          ),
          SizedBox(height: 10),
          TextField(
            controller: upi,
            keyboardType: TextInputType.emailAddress,
            decoration: field("Your UPI ID (optional), e.g. name@okhdfc",
                Icons.qr_code_rounded),
          ),
          SizedBox(height: 14),
          Button(
            label: "Open WhatsApp",
            icon: Icons.send_rounded,
            expandedLayout: true,
            onTap: () async {
              await updateSettings("myUpiId", upi.text.trim(),
                  updateGlobalState: false);
              Uri url = Uri.parse("https://wa.me/?text=" +
                  Uri.encodeComponent(message.text.trim()));
              await launchUrl(url, mode: LaunchMode.externalApplication);
              if (context.mounted) Navigator.of(context).pop();
            },
          ),
        ],
      ),
    ),
  );
}
