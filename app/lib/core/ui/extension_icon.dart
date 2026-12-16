import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

/// Names an extension may use for its icon. Symbols must be listed so the
/// release build keeps their glyphs.
const _symbols = <String, IconData>{
  'book': Symbols.book,
  'calendar': Icons.calendar_today_outlined,
  'chat': Symbols.chat_bubble,
  'checklist': Symbols.checklist,
  'code': Symbols.code,
  'dashboard': Symbols.dashboard,
  'favorite': Symbols.favorite,
  'fitness': Symbols.fitness_center,
  'forum': Symbols.forum,
  'home': Symbols.home,
  'movie': Symbols.movie,
  'music': Symbols.music_note,
  'notifications': Symbols.notifications,
  'payments': Symbols.payments,
  'photo': Symbols.photo,
  'restaurant': Symbols.restaurant,
  'school': Symbols.school,
  'shopping': Symbols.shopping_cart,
  'travel': Symbols.flight,
  'trending': Icons.trending_up_rounded,
  'work': Symbols.work,
};

IconData? extensionSymbol(Object? icon) => _symbols[icon];

final _pictures = <String, Uint8List>{};

/// A picture sent inside the extension manifest. Null when [icon] is a symbol
/// name or cannot be decoded.
Uint8List? extensionPicture(Object? icon) {
  const prefix = 'data:image/png;base64,';
  if (icon is! String || !icon.startsWith(prefix)) return null;
  final cached = _pictures[icon];
  if (cached != null) return cached;
  try {
    return _pictures[icon] = base64Decode(icon.substring(prefix.length));
  } on FormatException {
    return null;
  }
}

class ExtensionPicture extends StatelessWidget {
  const ExtensionPicture(this.bytes, {super.key, this.size = 26});
  final Uint8List bytes;
  final double size;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(size * .26),
    child: Image.memory(
      bytes,
      width: size,
      height: size,
      gaplessPlayback: true,
      excludeFromSemantics: true,
      errorBuilder: (_, _, _) => SizedBox.square(dimension: size),
    ),
  );
}
