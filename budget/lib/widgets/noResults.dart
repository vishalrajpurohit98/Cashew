import 'package:budget/colors.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/fadeIn.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:budget/widgets/tappable.dart';
import 'package:flutter/material.dart';

class NoResults extends StatelessWidget {
  const NoResults({
    Key? key,
    required this.message,
    this.tintColor,
    this.padding,
    this.noSearchResultsVariation = false,
    this.actionLabel,
    this.actionIcon,
    this.onAction,
  }) : super(key: key);
  // An optional next step under the message, e.g. "Add a subscription"
  final String? actionLabel;
  final IconData? actionIcon;
  final VoidCallback? onAction;
  final String message;
  final Color? tintColor;
  final EdgeInsetsDirectional? padding;
  final bool noSearchResultsVariation;

  @override
  Widget build(BuildContext context) {
    return FadeIn(
      duration: Duration(milliseconds: 200),
      child: Opacity(
        opacity: Theme.of(context).brightness == Brightness.light ? 1 : 0.8,
        child: Center(
          child: Padding(
            padding: padding ??
                EdgeInsetsDirectional.only(
                  top: MediaQuery.sizeOf(context).height * 0.4 > 400 ? 100 : 35,
                  end: 30,
                  start: 30,
                ),
            child: Column(
              children: [
                Container(
                  constraints: BoxConstraints(
                      maxWidth: MediaQuery.sizeOf(context).height <=
                              MediaQuery.sizeOf(context).width
                          ? MediaQuery.sizeOf(context).height * 0.4 > 400
                              ? 400
                              : MediaQuery.sizeOf(context).height * 0.4
                          : 270),
                  child: appStateSettings["materialYou"]
                      ? ColorFiltered(
                          colorFilter: ColorFilter.mode(
                            !appStateSettings["materialYou"]
                                ? getColor(context, "black").withOpacity(0.1)
                                : tintColor == null
                                    ? Theme.of(context)
                                        .colorScheme
                                        .primary
                                        .withOpacity(0.7)
                                    : tintColor!.withOpacity(0.7),
                            BlendMode.srcATop,
                          ),
                          child: ColorFiltered(
                            colorFilter: greyScale,
                            child: Opacity(
                              opacity: 1,
                              child: Image(
                                image: noSearchResultsVariation
                                    ? AssetImage(
                                        "assets/images/no-search-filter.png")
                                    : AssetImage(
                                        "assets/images/empty-filter.png"),
                              ),
                            ),
                          ),
                        )
                      : Image(
                          image: noSearchResultsVariation
                              ? AssetImage("assets/images/no-search.png")
                              : AssetImage("assets/images/empty.png"),
                        ),
                ),
                SizedBox(height: 30),
                TextFont(
                  maxLines: 4,
                  fontSize: 15,
                  text: message,
                  textAlign: TextAlign.center,
                  textColor: getColor(context, "textLight"),
                ),
                if (actionLabel != null && onAction != null)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(top: 16),
                    child: EmptyStateAction(
                      label: actionLabel!,
                      icon: actionIcon,
                      onTap: onAction!,
                    ),
                  ),
                // Lottie.asset('assets/animations/search-animation.json'),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class EmptyStateAction extends StatelessWidget {
  const EmptyStateAction(
      {required this.label, required this.onTap, this.icon, super.key});
  final String label;
  final IconData? icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    ColorScheme scheme = Theme.of(context).colorScheme;
    return Tappable(
      color: scheme.primary,
      borderRadius: 100,
      onTap: onTap,
      child: Padding(
        padding:
            const EdgeInsetsDirectional.symmetric(horizontal: 20, vertical: 12),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon ?? Icons.add_rounded, size: 20, color: scheme.onPrimary),
            SizedBox(width: 8),
            TextFont(
              text: label,
              fontSize: 15,
              fontWeight: FontWeight.bold,
              textColor: scheme.onPrimary,
            ),
          ],
        ),
      ),
    );
  }
}
