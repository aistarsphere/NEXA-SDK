import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_ui/star_sphere_ui.dart';

void main() {
  test("Glass's own colour is AMEER's logo copper, its fill the gradient", () {
    expect(StarSphereSkin.glassDark.accent, const Color(0xFFDFA47D));
    expect(StarSphereSkin.glassLight.accent, const Color(0xFFC98560));
    expect(StarSphereSkin.glassDark.accentGradient, const [
      Color(0xFFEDB489),
      Color(0xFFD29671),
      Color(0xFFA96A4B),
    ]);
    expect(StarSphereSkin.pastelDark.accentFill, isNull);
  });

  test('the gradient, top light and rim follow the chosen colour', () {
    const ocean = Color(0xFF2F6F9F);
    final s = StarSphereSkin.glassDark.withAccent(ocean);
    expect(s.accentGradient, hasLength(3));
    expect(s.accentGradient[1], s.accent);
    expect(s.topGlow.withValues(alpha: 1), s.accent);
    expect(s.rimAccent.withValues(alpha: 1), s.accent);
  });

  test('the page glow follows the chosen colour; Pastel keeps none', () {
    const pink = Color(0xFFFBD1EA);
    for (final skin in [StarSphereSkin.glassDark, StarSphereSkin.glassLight]) {
      final chosen = skin.withAccent(pink);
      expect(chosen.glow, hasLength(3));
      expect(chosen.glow.first.withValues(alpha: 1), chosen.accent);
      expect(chosen.glow.last.a, 0);
      final other = skin.withAccentOf(StarSphereSkin.pastelDark);
      expect(other.glow.first.withValues(alpha: 1), other.accent);
    }
    expect(StarSphereSkin.pastelDark.withAccent(pink).glow, isEmpty);
  });
}
