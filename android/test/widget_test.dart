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

    // Boot-Vorgang (Katalog-Fallback aus Assets) abwarten
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle(const Duration(seconds: 5));

    // AppBar-Titel + Bottom-Navigation
    expect(find.textContaining('MidoArcadia'), findsWidgets);
    expect(find.byType(NavigationBar), findsOneWidget);
  });
}
