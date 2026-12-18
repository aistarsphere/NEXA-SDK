import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_ui/star_sphere_ui.dart';

void main() {
  test("Glass's own colour is AMEER's (the logo's mocha bronze)", () {
    expect(StarSphereSkin.glassDark.accent, const Color(0xFFBD9075));
    expect(StarSphereSkin.glassLight.accent, const Color(0xFF7B5A49));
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
