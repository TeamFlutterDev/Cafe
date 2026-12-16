import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// A rupee amount with its optional sign: "₹95", "−₹1,24,580.50", "₹12K".
final _amount = RegExp(r'([+\-−]?)(₹ ?)(\d[\d,]*(?:\.\d+)?[KLk]?)');

/// Size of an amount inside text of size [base]: a step up, bigger for totals.
double moneyFontSize(double base) {
  if (base < 12) return base + 1.5;
  if (base < 18) return base + 2;
  if (base < 22) return base + 3;
  if (base < 30) return base + 5;
  return base + 3;
}

/// [data] as spans, with every amount larger and extra bold.
/// [base] is the style the surrounding text is drawn in.
List<TextSpan> moneySpans(String data, TextStyle base) {
  final size = moneyFontSize(base.fontSize ?? 14);
  final strong = _extraBold(base).copyWith(
    fontSize: size,
    fontFeatures: const [FontFeature.tabularFigures()],
  );
  final symbol = strong.copyWith(fontSize: size * 0.8);
  final spans = <TextSpan>[];
  var end = 0;
  for (final m in _amount.allMatches(data)) {
    if (m.start > end) {
      spans.add(TextSpan(text: data.substring(end, m.start)));
    }
    if (m[1]!.isNotEmpty) spans.add(TextSpan(text: m[1], style: strong));
    spans.add(TextSpan(text: m[2], style: symbol));
    spans.add(TextSpan(text: m[3], style: strong));
    end = m.end;
  }
  if (end < data.length) spans.add(TextSpan(text: data.substring(end)));
  return spans;
}

/// Google Fonts ship one face per weight, so the bold face is asked for by name.
TextStyle _extraBold(TextStyle style) {
  const weight = FontWeight.w800;
  final load = switch (style.fontFamily?.split('_').first) {
    'Inter' => GoogleFonts.inter,
    'JetBrainsMono' => GoogleFonts.jetBrainsMono,
    'SpaceGrotesk' => GoogleFonts.spaceGrotesk,
    _ => null,
  };
  return load?.call(textStyle: style, fontWeight: weight) ??
      style.copyWith(fontWeight: weight);
}

/// A [Text] that makes the money in it stand out. Text with no amount is
/// drawn exactly like [Text].
class MoneyText extends StatelessWidget {
  final String data;
  final TextStyle? style;
  final TextAlign? textAlign;
  final TextOverflow? overflow;
  final int? maxLines;
  final bool? softWrap;

  /// Shrink to the available width instead of cutting the amount off.
  final bool fit;

  const MoneyText(
    this.data, {
    super.key,
    this.style,
    this.textAlign,
    this.overflow,
    this.maxLines,
    this.softWrap,
    this.fit = false,
  });

  @override
  Widget build(BuildContext context) {
    final text = _amount.hasMatch(data)
        ? Text.rich(
            TextSpan(
              children: moneySpans(
                data,
                DefaultTextStyle.of(context).style.merge(style),
              ),
            ),
            style: style,
            textAlign: textAlign,
            overflow: overflow,
            maxLines: maxLines,
            softWrap: softWrap,
          )
        : Text(
            data,
            style: style,
            textAlign: textAlign,
            overflow: overflow,
            maxLines: maxLines,
            softWrap: softWrap,
          );
    if (!fit) return text;
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: switch (textAlign) {
        TextAlign.right || TextAlign.end => Alignment.centerRight,
        TextAlign.center => Alignment.center,
        _ => Alignment.centerLeft,
      },
      child: text,
    );
  }
}
