import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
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
  });

  testWidgets('historial permite filtrar sorteos por mes', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const CuponOnceApp());
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    await tester.enterText(find.byType(TextField), '1234');
    await tester.tap(find.text('CONTINUAR'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 9));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Historial'));
    await tester.pumpAndSettle();
    expect(
      find.text('Fija hasta 3 números con el candado y genera el resto:'),
      findsNothing,
    );

    final filtros = find.byType(DropdownButtonFormField<String>);
    expect(filtros, findsNWidgets(2));
    await tester.tap(filtros.last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('noviembre 2026').last);
    await tester.pumpAndSettle();

    expect(find.text('94343'), findsOneWidget);
    expect(find.text('42289'), findsNothing);

    await tester.tap(filtros.last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('septiembre 2026').last);
    await tester.pumpAndSettle();

    expect(find.text('42048'), findsOneWidget);
    expect(find.text('94343'), findsNothing);
  });
}
