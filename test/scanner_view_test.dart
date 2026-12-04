import 'dart:convert';
import 'dart:io';

import 'package:app_asistencia/api_config.dart';
import 'package:app_asistencia/attendance_clock.dart';
import 'package:app_asistencia/scanner_view.dart';
import 'package:app_asistencia/user_session.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    'Verifica la hora, renueva la sesión y registra en la tablet por LAN',
    (tester) async {
      final utcVerificada = DateTime.utc(2040, 2, 10, 18);
      SharedPreferences.setMockInitialValues({'configured_api_url': 'http://192.168.1.16/horaexactaapp/web/api'});
      ApiConfig.restore(await SharedPreferences.getInstance());
      FlutterSecureStorage.setMockInitialValues({
        UserSession.key: jsonEncode({
          'api': sessionApiUrl.toString(),
          'numero_empleado': '456',
          'access_token': 'expired',
          'refresh_token': 'old-refresh',
          'expires_at': utcVerificada.millisecondsSinceEpoch ~/ 1000 + 20,
        }),
      });
      final messenger = tester.binding.defaultBinaryMessenger;
      var tiempoTranscurrido = 50000;
      messenger.setMockMethodCallHandler(
        const MethodChannel('app_asistencia/clock'),
        (call) async => switch (call.method) {
          'sample' => [1, tiempoTranscurrido],
          'officeOffset' => -const Duration(hours: 6).inMilliseconds,
          _ => throw MissingPluginException(),
        },
      );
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
      final renovaciones = <http.Request>[];
      final consultasDeHora = <Uri>[];
      var fuenteDisponible = false;
      var status = 400;
      var servidorDisponible = false;
      final client = MockClient((request) async {
        if (request.url == AttendanceClock.primary) {
          consultasDeHora.add(request.url);
          throw const HandshakeException('Fallo de TLS simulado');
        }
        if (request.url == AttendanceClock.backup) {
          consultasDeHora.add(request.url);
          if (!fuenteDisponible) return http.Response('', 503);
          return http.Response(
            jsonEncode({
              'timezone': 'America/Mexico_City',
              'utc_datetime': utcVerificada.toIso8601String(),
            }),
            200,
          );
        }
        if (request.url == refreshTokenUrl) {
          renovaciones.add(request);
          if (!servidorDisponible) return http.Response('', 503);
          return http.Response(
            jsonEncode({
              'numero_empleado': '123',
              'access_token': 'access',
              'refresh_token': 'new-refresh',
              'expires_at':
                  utcVerificada
                      .add(const Duration(hours: 1))
                      .millisecondsSinceEpoch ~/
                  1000,
            }),
            200,
          );
        }
        solicitudes.add(request);
        return http.Response('{"mensaje":"Registro rechazado"}', status);
      });
      addTearDown(client.close);

      await tester.pumpWidget(const MaterialApp(home: ScannerScreen()));
      await tester.pumpAndSettle();
      expect(inicios, 1);
      expect(camaraActiva, isTrue);

      Future<void> escanear({DateTime? horaQr}) async {
        final qr = jsonEncode({
          'ip': '192.0.2.1',
          'puerto': 8080,
          'ts': (horaQr ?? utcVerificada).millisecondsSinceEpoch,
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
      expect(find.text('No se pudo verificar la hora'), findsOneWidget);
      expect(solicitudes, isEmpty);
      expect(renovaciones, isEmpty);
      await tester.tap(find.text('Entendido'));
      await tester.pumpAndSettle();

      fuenteDisponible = true;
      await escanear(
        horaQr: utcVerificada.subtract(const Duration(minutes: 2)),
      );
      expect(find.text('QR Expirado'), findsOneWidget);
      expect(solicitudes, isEmpty);
      expect(renovaciones, isEmpty);
      await tester.tap(find.text('Entendido'));
      await tester.pumpAndSettle();
      fuenteDisponible = false;

      await escanear();
      expect(solicitudes, hasLength(1));
      expect(jsonDecode(solicitudes.single.body)['employeeNumber'], '456');
      expect(find.text('Registro rechazado'), findsOneWidget);
      expect(find.text('Asistencia registrada'), findsNothing);
      await tester.tap(find.text('Entendido'));
      await tester.pumpAndSettle();
      expect(inicios, 4);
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

      servidorDisponible = true;
      tiempoTranscurrido += 2000;
      status = 200;
      await confirmarResultado();
      expect(solicitudes, hasLength(2));
      final solicitud = solicitudes.last;
      expect(solicitud.method, 'POST');
      expect(solicitud.url, Uri.parse('http://192.0.2.1:8080/registrar'));
      expect(jsonDecode(solicitud.body), {
        'employeeNumber': '123',
        'datetime': '2040/02/10 12:00:02',
      });

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(inicios, 4);
      expect(camaraActiva, isFalse);

      await tester.tap(find.text('Escanear nuevamente'));
      await tester.pumpAndSettle();
      expect(inicios, 5);
      expect(camaraActiva, isTrue);

      status = 201;
      await confirmarResultado();
      expect(solicitudes, hasLength(3));
      expect(consultasDeHora, [
        AttendanceClock.primary,
        AttendanceClock.backup,
        AttendanceClock.primary,
        AttendanceClock.backup,
      ]);
      expect(renovaciones, hasLength(2));
      expect(jsonDecode(renovaciones.last.body), {
        'refresh_token': 'old-refresh',
      });
      await tester.tap(find.text('Salir'));
      await tester.pumpAndSettle();
      expect(solicitudesDeSalida, 1);
      expect(camaraActiva, isFalse);
      expect(inicios, 5);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );
}
