import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:once_simple_azar/main.dart';

class _FailHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    return _FailHttpClient();
  }
}

class _FailHttpClient extends Fake implements HttpClient {
  @override
  Future<HttpClientRequest> getUrl(Uri url) {
    return Future.error(const SocketException('No internet connection in tests'));
  }

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) {
    return Future.error(const SocketException('No internet connection in tests'));
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    HttpOverrides.global = _FailHttpOverrides();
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

    await tester.pumpWidget(const CuponOnceApp());
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.enterText(find.byType(TextField), '1234');
    await tester.tap(find.text('CONTINUAR'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('copiar guarda la combinación en el dispositivo', (
    tester,
  ) async {
    await desbloquear(tester);
    await tester.tap(find.text('GENERAR'));
    await tester.pump();

    final estado = tester.state(find.byType(HomeScreen));
    final numero = (estado as dynamic).digitos.join() as String;
    expect(numero, matches(RegExp(r'^\d{5}$')));

    await tester.tap(find.text('COPIAR'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.textContaining('Copiada y guardada'), findsOneWidget);

    final preferencias = await SharedPreferences.getInstance();
    final guardadas = preferencias.getStringList(
      'once_combinaciones_guardadas',
    );
    expect(guardadas, isNotNull);
    final guardada = guardadas!
        .map((valor) => jsonDecode(valor) as Map<String, dynamic>)
        .firstWhere((valor) => valor['numero'] == numero);
    expect(guardada['fechaGuardado'], isNotNull);

    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('la combinación guardada sigue tras reiniciar la app', (
    tester,
  ) async {
    await desbloquear(tester);
    await tester.tap(find.text('GENERAR'));
    await tester.pump();

    final estado = tester.state(find.byType(HomeScreen));
    final numero = (estado as dynamic).digitos.join() as String;

    await tester.tap(find.text('COPIAR'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(seconds: 5));

    await tester.pumpWidget(const SizedBox.shrink());
    await desbloquear(tester);

    await tester.tap(find.byIcon(Icons.bookmarks_outlined));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text(numero), findsOneWidget);
  });

  testWidgets('no genera un número hasta pulsar GENERAR', (tester) async {
    await desbloquear(tester);

    expect(
      find.text('Pulsa GENERAR para crear tu combinación.'),
      findsOneWidget,
    );
    await tester.tap(find.text('GENERAR'));
    await tester.pump();
    expect(
      find.text('Pulsa GENERAR para crear tu combinación.'),
      findsNothing,
    );
  });

  testWidgets('muestra coincidencias desde la fecha de guardado', (
    tester,
  ) async {
    final guardada = CombinacionGuardada(
      numero: '12345',
      fechaGuardado: DateTime(2026, 1, 1),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: CombinacionesGuardadasScreen(
          combinaciones: [guardada],
          historial: [
            Sorteo(DateTime(2025, 12, 31), '12345'),
            Sorteo(DateTime(2026, 1, 2), '12345', tipo: 'Cuponazo'),
            Sorteo(DateTime(2026, 1, 3), '99999'),
          ],
          onEliminar: (_) async {},
        ),
      ),
    );

    expect(find.text('12345'), findsOneWidget);
    await tester.tap(find.text('12345'));
    await tester.pumpAndSettle();
    expect(find.textContaining('02/01/2026'), findsOneWidget);
    expect(find.textContaining('31/12/2025'), findsNothing);
  });
}
