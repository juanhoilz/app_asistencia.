import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:app_asistencia/main.dart';
import 'package:app_asistencia/scanner_view.dart';
import 'package:app_asistencia/api_config.dart';
import 'package:app_asistencia/user_session.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'dart:async';
import 'dart:convert';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({
      'configured_api_url': 'https://controldeasistenciastec.com/2sis/web/api',
    });
    FlutterSecureStorage.setMockInitialValues({});
  });
  const server = 'https://controldeasistenciastec.com/2sis/web/api';
  for (final sameServer in [true, false]) {
    testWidgets('Configurar QR con sesión previa, misma sede: $sameServer', (
      tester,
    ) async {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('app_asistencia/clock'),
        (_) async => null,
      );
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({
        'attendance_session_v1': jsonEncode({
          'api': '$server/',
          'email': 'empleado@example.com',
          'numero_empleado': '123',
          'access_token': 'prueba',
        }),
      });
      await tester.pumpWidget(const MiAppAsistencia());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      final scanner = tester.widget<MobileScanner>(find.byType(MobileScanner));
      void scan(String value) => scanner.onDetect!(
        BarcodeCapture(
          barcodes: [Barcode(format: BarcodeFormat.qrCode, rawValue: value)],
        ),
      );
      scan('qr de asistencia');
      await tester.pump();
      expect(find.text('Confirmar servidor'), findsNothing);
      final chosen = sameServer ? server : server.replaceFirst('2sis', 'otra');
      scan('$chosen/');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey('configured_api_url'), isFalse);
      await tester.tap(find.text('Confirmar servidor'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(prefs.getString('configured_api_url'), chosen);
      // Las sesiones anteriores usan esta barra final.
      expect(apiEndpoint('').toString(), '$chosen/');
      expect(
        find.byType(sameServer ? ScannerScreen : LoginScreen),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    });
  }

  testWidgets('Cambiar sede permite cancelar, confirmar y restaurar', (
    tester,
  ) async {
    const other = 'https://controldeasistenciastec.com/otra/web/api';
    const local = 'http://192.168.1.16/horaexactaapp/web/api';
    final changeSite = find.widgetWithText(TextButton, 'Cambiar sede');
    final confirm = find.text('Confirmar servidor');
    final response = Completer<http.Response>();
    http.Request? loginRequest;

    Future<void> openScanner() async {
      await tester.ensureVisible(changeSite);
      await tester.tap(changeSite);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }

    Future<void> scan(String value) async {
      tester.widget<MobileScanner>(find.byType(MobileScanner)).onDetect!(
        BarcodeCapture(
          barcodes: [Barcode(format: BarcodeFormat.qrCode, rawValue: value)],
        ),
      );
      await tester.pump();
    }

    await http.runWithClient(
      () async {
        await tester.pumpWidget(const MiAppAsistencia());
        await tester.pumpAndSettle();
      },
      () => MockClient((request) {
        loginRequest = request;
        return response.future;
      }),
    );
    expect(find.text('Sede actual: 2sis'), findsOneWidget);
    await UserSession.vault.write(
      key: UserSession.key,
      value: jsonEncode({'api': '$server/', 'numero_empleado': '123'}),
    );
    final prefs = await SharedPreferences.getInstance();

    await openScanner();
    await scan(
      jsonEncode({'url': 'https://example.com/api', 'name': 'Inválida'}),
    );
    expect(
      find.text('Usa un QR con la URL completa de una API admitida.'),
      findsOneWidget,
    );
    expect(confirm, findsNothing);
    await scan(other);
    expect(find.text('Nombre de la empresa: otra'), findsOneWidget);
    expect(prefs.getString('configured_api_url'), server);
    await tester.tap(find.byType(BackButtonIcon));
    await tester.pumpAndSettle();
    expect(find.text('Sede actual: 2sis'), findsOneWidget);
    expect(authenticationUrl.toString(), '$server/users/authentication');
    expect(prefs.getString('configured_api_url'), server);

    await openScanner();
    await scan(local);
    expect(find.text('Nombre de la empresa: Hora Exacta'), findsOneWidget);
    await tester.tap(find.text('Escanear otro QR'));
    await tester.pump();
    await scan(jsonEncode({'url': '$other/', 'name': ' Sede Norte '}));
    expect(find.text('Nombre de la empresa: Sede Norte'), findsOneWidget);
    expect(find.text(other, findRichText: true), findsNothing);
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(find.text('Sede actual: Sede Norte'), findsOneWidget);
    expect(authenticationUrl.toString(), '$other/users/authentication');

    await tester.enterText(
      find.byType(TextField).first,
      'empleado@example.com',
    );
    await tester.enterText(find.byType(TextField).last, 'contraseña de prueba');
    await tester.ensureVisible(find.text('Continuar'));
    await tester.tap(find.text('Continuar'));
    await tester.pump();
    expect(loginRequest?.method, 'POST');
    expect(loginRequest?.url.toString(), '$other/users/authentication');
    expect(tester.widget<TextButton>(changeSite).onPressed, isNull);
    response.complete(http.Response('{}', 401));
    await tester.pumpAndSettle();
    expect(tester.widget<TextButton>(changeSite).onPressed, isNotNull);

    await tester.pumpWidget(const SizedBox.shrink());
    SharedPreferences.resetStatic();
    await tester.pumpWidget(const MiAppAsistencia());
    await tester.pumpAndSettle();
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(find.byType(ScannerScreen), findsNothing);
    expect(find.text('Sede actual: Sede Norte'), findsOneWidget);
    expect(authenticationUrl.toString(), '$other/users/authentication');
  });

  testWidgets('Required fields and password visibility', (tester) async {
    await tester.pumpWidget(const MiAppAsistencia());
    await tester.pumpAndSettle();
    expect(find.text('Acceso Empleado'), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);
    final password = find.byType(TextField).last;
    expect(tester.widget<TextField>(password).obscureText, isTrue);
    await tester.tap(find.byTooltip('Mostrar contraseña'));
    await tester.pump();
    expect(tester.widget<TextField>(password).obscureText, isFalse);
    await tester.ensureVisible(find.text('Continuar'));
    await tester.tap(find.text('Continuar'));
    await tester.pump();
    expect(find.text('Por favor, llena todos los campos'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final size in [
    const Size(320, 568),
    const Size(412, 915),
    const Size(800, 1280),
  ]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('Fits $size at text scale $scale with keyboard', (
        tester,
      ) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetViewInsets);
        await tester.pumpWidget(
          MaterialApp(
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
            home: const SessionStart(),
          ),
        );
        await tester.pumpAndSettle();
        final site = find.text('Sede actual: 2sis');
        final changeSite = find.text('Cambiar sede');
        expect(site, findsOneWidget);
        expect(changeSite, findsOneWidget);
        if (size.width == 320 && scale == 2.0) {
          expect(
            tester.getTopLeft(changeSite).dy,
            greaterThanOrEqualTo(tester.getBottomLeft(site).dy),
          );
        }
        expect(tester.takeException(), isNull);
        await tester.ensureVisible(find.byType(TextField).first);
        await tester.tap(find.byType(TextField).first);
        tester.view.viewInsets = const FakeViewPadding(bottom: 280);
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Continuar'));
        await tester.pumpAndSettle();
        expect(find.text('Continuar').hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
