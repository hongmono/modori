import 'package:flutter/material.dart';

import 'package:modori/core/ui/mac_controls.dart';
import 'package:modori/core/ui/theme.dart';

/// One destination in the sidebar. Rows with a picture share one slot, so their names line up.
class SidebarRow extends StatelessWidget {
  const SidebarRow({
    super.key,
    required this.title,
    required this.active,
    required this.compact,
    this.glyph,
    this.bold = false,
    this.unread = 0,
    this.counted = true,
    this.trailing,
    this.onTap,
    this.onLongPress,
  });

  final String title;

  /// Size it to [slot]. Without one the name starts where the section heading does.
  final Widget? glyph;
  final bool active, compact, bold;
  final int unread;

  /// Show how many are unread instead of a dot.
  final bool counted;

  /// Replaces the unread mark at the end of the row.
  final Widget? trailing;
  final VoidCallback? onTap, onLongPress;

  static double get slot => isMac ? 18 : 22;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final glyph = this.glyph;
    Widget badge(Widget? child) => Badge(
      isLabelVisible: unread > 0,
      label: counted ? Text(unread > 99 ? '99+' : '$unread') : null,
      backgroundColor: isMac ? p.link : p.accent,
      // Leave most of a small picture uncovered.
      offset: child != null && counted ? Offset(isMac ? 4 : 7, -8) : null,
      child: child,
    );
    final ShapeBorder shape = isMac
        ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))
        : const StadiumBorder();
    return Material(
      color: active ? p.selected : Colors.transparent,
      shape: shape,
      child: ListTile(
        shape: shape,
        dense: compact,
        minTileHeight: isMac
            ? 34
            : compact
            ? 44
            : 58,
        minVerticalPadding: compact ? 2 : null,
        contentPadding: glyph == null
            ? EdgeInsets.symmetric(horizontal: isMac ? 10 : 12)
            : isMac
            ? null
            : const EdgeInsetsDirectional.only(start: 17, end: 25),
        leading: glyph == null ? null : badge(glyph),
        trailing: trailing ?? (glyph == null && unread > 0 ? badge(null) : null),
        minLeadingWidth: slot,
        horizontalTitleGap: isMac ? 9 : 12,
        title: Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.bodyLarge!
              .copyWith(fontSize: isMac ? 13.5 : 17, fontWeight: active || bold ? FontWeight.w700 : FontWeight.w400),
        ),
        onTap: onTap,
        onLongPress: onLongPress,
      ),
    );
  }
}
