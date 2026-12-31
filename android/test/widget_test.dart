import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:midoarcadia/main.dart';

void main() {
  testWidgets('App startet und zeigt MidoArcadia (Splash -> Shell)', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const MidoArcadiaApp());

    // Splash erscheint zuerst
    expect(find.text('Your World. Your Games.'), findsWidgets);

    // Boot-Vorgang (Katalog-Fallback aus Assets) mit gezielten Pumps abwarten.
    // Bewusst KEIN pumpAndSettle: Hero-Timer (5 s) + Emulator-Tab würden nie "settlen".
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }

    // AppBar-Titel + Bottom-Navigation der Shell sind da
    expect(find.textContaining('MidoArcadia'), findsWidgets);
    expect(find.byType(NavigationBar), findsOneWidget);
  });
}
