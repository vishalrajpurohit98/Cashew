import 'package:budget/colors.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/pages/upcomingOverdueTransactionsPage.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/widgets/framework/popupFramework.dart';
import 'package:budget/widgets/navigationFramework.dart';
import 'package:budget/widgets/openBottomSheet.dart';
import 'package:budget/widgets/periodCyclePicker.dart';
import 'package:budget/widgets/util/keepAliveClientMixin.dart';
import 'package:budget/functions.dart';
import 'package:budget/widgets/tappable.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:timer_builder/timer_builder.dart';

// One slim row: "Upcoming ₹X (n) · Overdue ₹Y (m)", hidden when nothing
// is due. Tap a side to open that list; hold for the period settings.
class HomePageUpcomingTransactions extends StatelessWidget {
  const HomePageUpcomingTransactions({super.key});

  Stream<TotalWithCount?> stream(BuildContext context, bool overdue) {
    return database.watchTotalWithCountOfUpcomingOverdue(
      allWallets: Provider.of<AllWallets>(context),
      isOverdueTransactions: overdue,
      followCustomPeriodCycle: true,
      cycleSettingsExtension: "OverdueUpcoming",
    );
  }

  @override
  Widget build(BuildContext context) {
    return KeepAliveClientMixin(
      // The query uses DateTime.now(), so refresh every so often
      child: TimerBuilder.periodic(Duration(seconds: 30), builder: (context) {
        return StreamBuilder<TotalWithCount?>(
          stream: stream(context, false),
          builder: (context, upcoming) {
            return StreamBuilder<TotalWithCount?>(
              stream: stream(context, true),
              builder: (context, overdue) {
                int upcomingCount = upcoming.data?.count ?? 0;
                int overdueCount = overdue.data?.count ?? 0;
                if (upcomingCount == 0 && overdueCount == 0)
                  return SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsetsDirectional.only(
                      bottom: 13, start: 13, end: 13),
                  child: Tappable(
                    color: getColor(context, "lightDarkAccentHeavyLight"),
                    borderRadius: 18,
                    onLongPress: () async {
                      await openOverdueUpcomingSettings(context);
                      homePageStateKey.currentState?.refreshState();
                    },
                    child: Row(
                      children: [
                        if (upcomingCount > 0)
                          Expanded(
                            child: _UpcomingHalf(
                              label: "upcoming".tr(),
                              data: upcoming.data,
                              color: getColor(context, "unPaidUpcoming"),
                              icon: Icons.event_rounded,
                              openPage: UpcomingOverdueTransactions(
                                  overdueTransactions: false),
                            ),
                          ),
                        if (upcomingCount > 0 && overdueCount > 0)
                          Container(
                            width: 1,
                            height: 26,
                            color: getColor(context, "dividerColor"),
                          ),
                        if (overdueCount > 0)
                          Expanded(
                            child: _UpcomingHalf(
                              label: "overdue".tr(),
                              data: overdue.data,
                              color: getColor(context, "unPaidOverdue"),
                              icon: Icons.error_outline_rounded,
                              openPage: UpcomingOverdueTransactions(
                                  overdueTransactions: true),
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              },
            );
          },
        );
      }),
    );
  }
}

class _UpcomingHalf extends StatelessWidget {
  const _UpcomingHalf({
    required this.label,
    required this.data,
    required this.color,
    required this.icon,
    required this.openPage,
  });
  final String label;
  final TotalWithCount? data;
  final Color color;
  final IconData icon;
  final Widget openPage;

  @override
  Widget build(BuildContext context) {
    int count = data?.count ?? 0;
    return Tappable(
      color: Colors.transparent,
      borderRadius: 18,
      onTap: () => pushRoute(context, openPage),
      child: Padding(
        padding:
            const EdgeInsetsDirectional.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Icon(icon, size: 20, color: color),
            SizedBox(width: 8),
            Expanded(
              child: TextFont(
                text: label +
                    " · " +
                    count.toString() +
                    "  " +
                    convertToMoney(Provider.of<AllWallets>(context),
                        (data?.total ?? 0).abs()),
                fontSize: 14.5,
                fontWeight: FontWeight.bold,
                textColor: color,
                maxLines: 1,
              ),
            ),
            Icon(Icons.chevron_right_rounded,
                size: 18, color: getColor(context, "textLight")),
          ],
        ),
      ),
    );
  }
}

Future openOverdueUpcomingSettings(BuildContext context) {
  return openBottomSheet(
    context,
    PopupFramework(
      title: "overdue-and-upcoming".tr(),
      subtitle: "applies-to-homepage".tr(),
      child: PeriodCyclePicker(cycleSettingsExtension: "OverdueUpcoming"),
    ),
  );
}
