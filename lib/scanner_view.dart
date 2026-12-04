import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http;

import 'dart:convert';

import 'attendance_clock.dart';
import 'attendance_confirmation_dialog.dart';
import 'user_session.dart';

class ScannerScreen extends StatefulWidget {
  const ScannerScreen({super.key});

  @override
  State<ScannerScreen> createState() => _ScannerScreenState();
}

class _ScannerScreenState extends State<ScannerScreen> {
  bool _estaProcesando = false;
  bool _enviando = false;
  bool _mostrarResultado = false;
  final MobileScannerController cameraController = MobileScannerController();

  @override
  void dispose() {
    cameraController.dispose();
    super.dispose();
  }

  Future<void> _cerrarSesion() async {
    if (_estaProcesando) return;
    setState(() => _estaProcesando = true);
    final client = http.Client();
    try {
      final prefs = await SharedPreferences.getInstance();
      await UserSession(prefs, client).clear();
      if (mounted) _volverAlLogin();
    } catch (_) {
      await _mostrarMensaje(
        'Error',
        'No se pudo cerrar la sesión. Vuelve a intentar.',
        Colors.red,
      );
      if (mounted) setState(() => _estaProcesando = false);
    } finally {
      client.close();
    }
  }

  void _volverAlLogin() {
    Navigator.of(context).pushNamedAndRemoveUntil('/login', (_) => false);
  }

  Future<void> _procesarQR(String qrData) async {
    if (_estaProcesando || _mostrarResultado || !mounted) return;
    setState(() => _estaProcesando = true);
    final client = http.Client();
    var sesionVencida = false;

    try {
      final muestra = await AttendanceClock.deviceSample();
      if (!mounted) return;
      await cameraController.stop();
      if (!mounted) return;
      final datos = jsonDecode(qrData);
      if (datos is! Map) throw const FormatException();
      final ip = datos['ip'];
      final puerto = datos['puerto'] ?? 8080;
      final timestamp = datos['ts'];
      if (ip is! String ||
          ip.trim().isEmpty ||
          puerto is! int ||
          puerto < 1 ||
          puerto > 65535 ||
          timestamp is! int ||
          timestamp <= 0) {
        throw const FormatException();
      }

      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      final horaEscaneo = await AttendanceClock(prefs, client).forScan(muestra);
      if (!mounted) return;
      final diferencia = horaEscaneo.utc.millisecondsSinceEpoch - timestamp;
      if (diferencia.abs() > const Duration(minutes: 1).inMilliseconds) {
        await _mostrarMensaje(
          'QR Expirado',
          'El código ha caducado. Vuelve a escanear el QR de la tablet.',
          Colors.red,
        );
        return;
      }

      final url = Uri(
        scheme: 'http',
        host: ip.trim(),
        port: puerto,
        path: '/registrar',
      );
      final empleado = await UserSession(
        prefs,
        client,
      ).employeeForAttendance(horaEscaneo.utc);
      if (!mounted) return;
      await _enviarATablet(client, url, empleado, horaEscaneo.office);
    } on AttendanceTimeUnavailable {
      await _mostrarMensaje(
        'No se pudo verificar la hora',
        'Comprueba tu conexión a Internet y vuelve a escanear para registrar la checada.',
        Colors.red,
      );
    } on SessionExpiredException catch (e) {
      sesionVencida = true;
      await _mostrarMensaje('Sesión vencida', e.message, Colors.red);
      if (mounted) _volverAlLogin();
    } on ApiException catch (e) {
      await _mostrarMensaje('Error de sesión', e.message, Colors.red);
    } on FormatException {
      await _mostrarMensaje(
        'QR Inválido',
        'Este código no pertenece al sistema.',
        Colors.red,
      );
    } catch (_) {
      await _mostrarMensaje(
        'Error de sesión',
        'No se pudo verificar la sesión. Comprueba tu conexión y vuelve a escanear.',
        Colors.red,
      );
    } finally {
      client.close();
      if (mounted && !sesionVencida) {
        setState(() => _estaProcesando = false);
        if (!_mostrarResultado) {
          await cameraController.start();
        }
      }
    }
  }

  Future<void> _enviarATablet(
    http.Client client,
    Uri url,
    String empleado,
    DateTime horaEscaneo,
  ) async {
    setState(() => _enviando = true);
    http.Response? respuesta;
    try {
      final fechaHora = horaEscaneo
          .toString()
          .split('.')
          .first
          .replaceAll('-', '/');
      respuesta = await client
          .post(
            url,
            headers: {
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: jsonEncode({
              'datetime': fechaHora,
              'employeeNumber': empleado,
            }),
          )
          .timeout(const Duration(seconds: 5));
    } catch (_) {
      // La tablet puede estar fuera de alcance en la red local.
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
    if (!mounted) return;

    if (respuesta == null) {
      await _mostrarMensaje(
        'Fallo de Red Wi-Fi',
        'No se pudo conectar con la tablet. Verifica que el celular esté en la misma red Wi-Fi.',
        Colors.red,
      );
      return;
    }

    if (respuesta.statusCode == 200 || respuesta.statusCode == 201) {
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (context) => const AttendanceConfirmationDialog(),
      );
      if (mounted) setState(() => _mostrarResultado = true);
      return;
    }

    var mensaje = 'La tablet rechazó el registro.';
    try {
      final datos = jsonDecode(respuesta.body);
      if (datos case {'mensaje': final String detalle}) {
        mensaje = detalle;
      }
    } on FormatException {
      // Una respuesta sin JSON conserva el mensaje predeterminado.
    }
    await _mostrarMensaje('Error de Registro', mensaje, Colors.orange);
  }

  Future<void> _mostrarMensaje(
    String titulo,
    String mensaje,
    Color color,
  ) async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: Text(
          titulo,
          style: TextStyle(color: color, fontWeight: FontWeight.bold),
        ),
        content: Text(mensaje),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Entendido'),
          ),
        ],
      ),
    );
  }

  // --- INTERFAZ GRÁFICA ---
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Escáner de Asistencia'),
        actions: [
          IconButton(
            tooltip: 'Cerrar sesión',
            onPressed: _estaProcesando ? null : _cerrarSesion,
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      body: _mostrarResultado
          ? AttendanceResultView(
              onScanAgain: () => setState(() => _mostrarResultado = false),
              onExit: SystemNavigator.pop,
            )
          : _escaner(),
    );
  }

  Widget _escaner() {
    return Stack(
      children: [
        MobileScanner(
          controller: cameraController,
          onDetect: (capture) {
            final List<Barcode> barcodes = capture.barcodes;
            for (final barcode in barcodes) {
              if (barcode.rawValue != null) {
                _procesarQR(barcode.rawValue!);
                break;
              }
            }
          },
        ),
        Center(
          child: Container(
            width: 250,
            height: 250,
            decoration: BoxDecoration(
              border: Border.all(color: Colors.green, width: 4),
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        ),
        if (_enviando)
          const Positioned.fill(
            child: ColoredBox(
              color: Colors.black54,
              child: Center(
                child: Card(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CircularProgressIndicator(),
                        SizedBox(height: 16),
                        Text('Conectando con la tablet…'),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
