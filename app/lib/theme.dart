import 'package:material_ui/material_ui.dart';

/// Every colour in the app. Dark is only for the base of the window and the
/// selected block, so it always marks what the user is acting on.
abstract final class HogColors {
  static const window = Color(0xFFFAFCFE);
  static const border = Color(0xFFDDE6EF);
  static const text = Color(0xFF0F1828);
  static const softText = Color(0xFF5A687D);
  static const headlineGrey = Color(0xFF66758B);
  static const selectedToggle = Color(0xFFE8F0F8);

  static const _blocks = [
    Color(0xFF86B6F6),
    Color(0xFFA3C8F8),
    Color(0xFFBBD7FA),
    Color(0xFFCDE2FB),
    Color(0xFFDBEAFC),
    Color(0xFFE5F0FD),
    Color(0xFFEDF5FE),
  ];

  /// Rank 0 is the heaviest. Ranks past the end share the lightest colour.
  static Color block(int rank) => _blocks[rank.clamp(0, _blocks.length - 1)];

  static const lockedBlock = Color(0xFFEEF2F6);
  static const lockedText = Color(0xFF56647A);

  static const dark = Color(0xFF0F1828);
  static const onDark = Color(0xFFEAF1FA);
  static const quietOnDark = Color(0xFFB7C4D8);
  static const meterOn = Color(0xFF86B6F6);

  /// The floating pig's face and shading as memory fills up. Calm is blue.
  static const sweaty = Color(0xFFFFC94D);
  static const sweatyShade = Color(0xFFE59E1B);
  static const panicked = Color(0xFFFF6464);
  static const panickedShade = Color(0xFFD03E48);

  static const meterOff = Color(0xFF29364D);
  static const meterLabel = Color(0xFF9FB0C8);

  /// Only for buttons that remove something.
  static const remove = Color(0xFFFFB199);
  static const onRemove = Color(0xFF2B120A);
}

abstract final class HogSpace {
  static const window = 28.0;
  static const blockGap = 4.0;
  static const blockRadius = BorderRadius.all(Radius.circular(6));
  static const buttonRadius = BorderRadius.all(Radius.circular(8));
}

abstract final class HogMotion {
  static const duration = Duration(milliseconds: 550);
  static const curve = Cubic(0.2, 0.8, 0.2, 1);
}

abstract final class HogText {
  static const words = 'Geist';
  static const numbers = 'Geist Mono';

  static const headline = TextStyle(
    fontSize: 46,
    fontWeight: FontWeight.w400,
    height: 1.04,
    letterSpacing: -1.8,
    color: HogColors.text,
  );
  static const logo = TextStyle(
    fontSize: 17,
    fontWeight: FontWeight.w500,
    color: HogColors.text,
  );
  static const body = TextStyle(
    fontSize: 14,
    fontWeight: FontWeight.w400,
    color: HogColors.text,
  );
  static const number = TextStyle(
    fontFamily: numbers,
    fontSize: 13,
    fontWeight: FontWeight.w400,
    color: HogColors.text,
  );
}

ThemeData hogTheme() => ThemeData(
  brightness: Brightness.light,
  colorScheme: const ColorScheme.light(
    primary: HogColors.dark,
    onPrimary: HogColors.onDark,
    surface: HogColors.window,
    onSurface: HogColors.text,
  ),
  scaffoldBackgroundColor: HogColors.window,
  fontFamily: HogText.words,
  textTheme: const TextTheme(
    bodyLarge: HogText.body, // text fields
    bodyMedium: HogText.body,
  ).apply(fontFamily: HogText.words),
  // Flat colour only: no ripples or highlights.
  splashFactory: NoSplash.splashFactory,
  highlightColor: Colors.transparent,
  hoverColor: HogColors.dark.withValues(alpha: 0.04),
  focusColor: HogColors.dark.withValues(alpha: 0.12),
  textSelectionTheme: const TextSelectionThemeData(
    cursorColor: HogColors.text,
    selectionColor: Color(0xFFBBD7FA),
  ),
);

/// Text with its numbers in Geist Mono and its words in Geist.
class MixedText extends StatelessWidget {
  const MixedText(this.text, {super.key, this.style = HogText.body});
  final String text;
  final TextStyle style;

  static final _number = RegExp(r'\d[\d.,]*%?');

  @override
  Widget build(BuildContext context) {
    final spans = <TextSpan>[];
    text.splitMapJoin(
      _number,
      onMatch: (m) {
        spans.add(
          TextSpan(
            text: m[0],
            style: const TextStyle(fontFamily: HogText.numbers),
          ),
        );
        return '';
      },
      onNonMatch: (words) {
        if (words.isNotEmpty) spans.add(TextSpan(text: words));
        return '';
      },
    );
    return Text.rich(
      TextSpan(children: spans),
      style: style,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}
