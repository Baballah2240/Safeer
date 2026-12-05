import 'package:flutter/material.dart';

/// Warm Safeer colours from src/tokens.css, shared by Passenger and Driver.
/// Status colours follow the Driver dashboard; every status also has an icon and a label.
class SafeerBrand {
  static const green = Color(0xFF123A2D);
  static const support = Color(0xFF1F5D49);
  static const orange = Color(0xFFE8772A);
  static const forest = Color(0xFF0E2A20);
  /// Burnt orange for filled actions, with white text (4.88:1).
  static const action = Color(0xFFB9530F);
}

@immutable
class SafeerPalette extends ThemeExtension<SafeerPalette> {
  const SafeerPalette({
    required this.page,
    required this.paper,
    required this.raised,
    required this.ink,
    required this.muted,
    required this.accent,
    required this.border,
    required this.glass,
    required this.glassEdge,
    required this.warning,
    required this.successBg,
    required this.successInk,
    required this.warningBg,
    required this.warningInk,
    required this.errorBg,
    required this.errorInk,
    required this.infoBg,
    required this.infoInk,
    required this.seatFree,
    required this.seatTaken,
    required this.seatTakenInk,
  });

  final Color page, paper, raised, ink, muted, accent, border, glass, glassEdge, warning;
  final Color successBg, successInk, warningBg, warningInk, errorBg, errorInk, infoBg, infoInk;
  final Color seatFree, seatTaken, seatTakenInk;

  static const dark = SafeerPalette(
    page: Color(0xFF0E1311),
    paper: Color(0xFF161D1A),
    raised: Color(0xFF1F2A25),
    ink: Color(0xFFF2ECE2),
    muted: Color(0xFFB3BCB5),
    accent: Color(0xFFF4A261),
    border: Color(0xFF2E3B35),
    glass: Color(0xB8161D1A),
    glassEdge: Color(0x47E8D9BF),
    warning: Color(0xFFF2C14E),
    successBg: Color(0xFF163027),
    successInk: Color(0xFF9BE6C8),
    warningBg: Color(0xFF3C3016),
    warningInk: Color(0xFFFFE0A2),
    errorBg: Color(0xFF401E2B),
    errorInk: Color(0xFFFFD1DC),
    infoBg: Color(0xFF161D1A),
    infoInk: Color(0xFFC5D6CC),
    seatFree: Color(0xFF161D1A),
    seatTaken: Color(0xFF26362F),
    seatTakenInk: Color(0xFFB3BCB5),
  );

  static const light = SafeerPalette(
    page: Color(0xFFFAF5EC),
    paper: Color(0xFFFCF9F3),
    raised: Color(0xFFF3E9D8),
    ink: Color(0xFF1D211F),
    muted: Color(0xFF4E5651),
    accent: Color(0xFF123A2D),
    border: Color(0xFFE2D5BE),
    glass: Color(0xD9FCF9F3),
    glassEdge: Color(0xA6FCF9F3),
    warning: Color(0xFF8A5A00),
    successBg: Color(0xFFE6F6EF),
    successInk: Color(0xFF0D5C43),
    warningBg: Color(0xFFFFF2CD),
    warningInk: Color(0xFF4D3500),
    errorBg: Color(0xFFFFF0F2),
    errorInk: Color(0xFF8C1933),
    infoBg: Color(0xFFE2EEE7),
    infoInk: Color(0xFF123A2D),
    seatFree: Color(0xFFFCF9F3),
    seatTaken: Color(0xFFE8D9BF),
    seatTakenInk: Color(0xFF4E5651),
  );

  static SafeerPalette of(BuildContext context) => Theme.of(context).extension<SafeerPalette>()!;

  @override
  SafeerPalette copyWith() => this;

  @override
  SafeerPalette lerp(ThemeExtension<SafeerPalette>? other, double t) => t < 0.5 || other is! SafeerPalette ? this : other;
}
