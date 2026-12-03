import 'dart:convert';

import 'package:app_asistencia/scanner_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    'Confirma el registro de la tablet y mantiene apagada la cámara',
    (tester) async {
      SharedPreferences.setMockInitialValues({'numero_empleado': '123'});
      final messenger = tester.binding.defaultBinaryMessenger;
      const scannerChannel = MethodChannel(
        'dev.steenbakker.mobile_scanner/scanner/method',
      );
      var inicios = 0;
      var camaraActiva = false;
      var solicitudesDeSalida = 0;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'SystemNavigator.pop') solicitudesDeSalida++;
        return null;
      });
      messenger.setMockMethodCallHandler(scannerChannel, (call) async {
        switch (call.method) {
          case 'state':
            return 1;
          case 'start':
            inicios++;
            camaraActiva = true;
            return {
              'textureId': 1,
              'cameraDirection': 1,
              'handlesCropAndRotation': true,
              'naturalDeviceOrientation': 'PORTRAIT_UP',
              'sensorOrientation': 90,
              'size': {'width': 640.0, 'height': 480.0},
            };
          case 'stop':
            camaraActiva = false;
            return null;
        }
        return null;
      });
      for (final evento in ['event', 'deviceOrientation']) {
        messenger.setMockMethodCallHandler(
          MethodChannel('dev.steenbakker.mobile_scanner/scanner/$evento'),
          (_) async => null,
        );
      }

      final solicitudes = <http.Request>[];
      var status = 400;
      final client = MockClient((request) async {
        solicitudes.add(request);
        return http.Response('{"mensaje":"Registro rechazado"}', status);
      });
      addTearDown(client.close);

      await tester.pumpWidget(const MaterialApp(home: ScannerScreen()));
      await tester.pumpAndSettle();
      expect(inicios, 1);
      expect(camaraActiva, isTrue);

      Future<void> escanear() async {
        final qr = jsonEncode({
          'ip': '192.0.2.1',
          'puerto': 8080,
          'ts': DateTime.now().millisecondsSinceEpoch,
        });
        final scanner = tester.widget<MobileScanner>(
          find.byType(MobileScanner),
        );
        final capture = BarcodeCapture(barcodes: [Barcode(rawValue: qr)]);
        http.runWithClient(() {
          scanner.onDetect!(capture);
          scanner.onDetect!(capture);
        }, () => client);
        await tester.pumpAndSettle();
        expect(find.textContaining('192.0.2.1'), findsNothing);
      }

      await escanear();
      expect(solicitudes, hasLength(1));
      expect(find.text('Registro rechazado'), findsOneWidget);
      expect(find.text('Asistencia registrada'), findsNothing);
      await tester.tap(find.text('Entendido'));
      await tester.pumpAndSettle();
      expect(inicios, 2);
      expect(camaraActiva, isTrue);

      Future<void> confirmarResultado() async {
        await escanear();
        expect(find.text('Asistencia registrada'), findsOneWidget);
        expect(camaraActiva, isFalse);
        await tester.tap(find.text('Aceptar'));
        await tester.pumpAndSettle();
        expect(find.byType(MobileScanner), findsNothing);
        expect(find.text('Salir'), findsOneWidget);
        expect(find.text('Escanear nuevamente'), findsOneWidget);
      }

      status = 200;
      await confirmarResultado();
      expect(solicitudes, hasLength(2));
      final solicitud = solicitudes.last;
      expect(solicitud.method, 'POST');
      expect(solicitud.url, Uri.parse('http://192.0.2.1:8080/registrar'));
      expect(jsonDecode(solicitud.body), {
        'employeeNumber': '123',
        'datetime': matches(r'^\d{4}/\d{2}/\d{2} \d{2}:\d{2}:\d{2}$'),
      });

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(inicios, 2);
      expect(camaraActiva, isFalse);

      await tester.tap(find.text('Escanear nuevamente'));
      await tester.pumpAndSettle();
      expect(inicios, 3);
      expect(camaraActiva, isTrue);

      status = 201;
      await confirmarResultado();
      expect(solicitudes, hasLength(3));
      await tester.tap(find.text('Salir'));
      await tester.pumpAndSettle();
      expect(solicitudesDeSalida, 1);
      expect(camaraActiva, isFalse);
      expect(inicios, 3);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );
}
