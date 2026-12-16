import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:once_simple_azar/main.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    const sal = 'test-salt';
    final hash = sha256.convert(utf8.encode('$sal:1234')).toString();
    SharedPreferences.setMockInitialValues({
      'once_pin_credential': '$sal:$hash',
    });

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method.startsWith('Clipboard.')) return null;
      return null;
    });
  });

  Future<void> desbloquear(WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const CuponOnceApp());
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '1234');
    await tester.tap(find.text('CONTINUAR'));
    await tester.pump(const Duration(seconds: 30));
    await tester.pumpAndSettle();
  }

  testWidgets('copiar guarda la combinación en el dispositivo', (
    tester,
  ) async {
    await desbloquear(tester);

    final estado = tester.state(find.byType(HomeScreen));
    final numero = (estado as dynamic).digitos.join() as String;
    expect(numero, matches(RegExp(r'^\d{5}$')));

    await tester.tap(find.text('COPIAR'));
    await tester.pump();
    await tester.pumpAndSettle();

    expect(find.textContaining('Copiada y guardada'), findsOneWidget);

    final preferencias = await SharedPreferences.getInstance();
    final guardadas = preferencias.getStringList(
      'once_combinaciones_guardadas',
    );
    expect(guardadas, isNotNull);
    expect(guardadas, contains(numero));

    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });

  testWidgets('la combinación guardada sigue tras reiniciar la app', (
    tester,
  ) async {
    await desbloquear(tester);

    final estado = tester.state(find.byType(HomeScreen));
    final numero = (estado as dynamic).digitos.join() as String;

    await tester.tap(find.text('COPIAR'));
    await tester.pump();
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    await tester.pumpWidget(const SizedBox.shrink());
    await desbloquear(tester);

    await tester.tap(find.byIcon(Icons.bookmarks_outlined));
    await tester.pumpAndSettle();

    expect(find.text(numero), findsOneWidget);
  });
}
