import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:app_asistencia/main.dart';
import 'package:app_asistencia/scanner_view.dart';
import 'package:app_asistencia/api_config.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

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
        const MethodChannel('app_asistencia/clock'), (_) async => null,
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
  testWidgets('Required fields and password visibility', (tester) async {
    await tester.pumpWidget(const MiAppAsistencia());
    await tester.pumpAndSettle();
    expect(find.text('Acceso Administrativo'), findsOneWidget);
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
            home: const LoginScreen(),
          ),
        );
        await tester.pumpAndSettle();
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
