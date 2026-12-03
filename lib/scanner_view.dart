import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http;

import 'dart:convert';

import 'attendance_confirmation_dialog.dart';

class ScannerScreen extends StatefulWidget {
  const ScannerScreen({super.key});

  @override
  State<ScannerScreen> createState() => _ScannerScreenState();
}

class _ScannerScreenState extends State<ScannerScreen> {
  bool _estaProcesando = false;
  bool _mostrarResultado = false;
  final MobileScannerController cameraController = MobileScannerController();

  @override
  void dispose() {
    cameraController.dispose();
    super.dispose();
  }

  // --- 1. PROCESAMIENTO DEL QR (App Empleado) ---
  Future<void> _procesarQR(String qrData) async {
    if (_estaProcesando || _mostrarResultado || !mounted) return;
    setState(() => _estaProcesando = true);

    try {
      await cameraController.stop();
      if (!mounted) return;
      print('--- LECTURA CRUDA DEL QR ---');
      print(qrData);

      // 1. Desempaquetar el JSON
      final Map<String, dynamic> datosDelQR = json.decode(qrData);

      final String ipTablet = datosDelQR['ip'] ?? '';
      final int puertoTablet = datosDelQR['puerto'] ?? 8080;
      final int timestampQR = datosDelQR['ts'] ?? 0;

      if (ipTablet.isEmpty || timestampQR == 0) {
        await _mostrarMensaje('Error', 'Formato de QR inválido.', Colors.red);
        return;
      }

      // 2. Validación de tiempo (Relajada para pruebas)
      final int tiempoActualMs = DateTime.now().millisecondsSinceEpoch;
      final int diferenciaMs = tiempoActualMs - timestampQR;

      print('--- Diferencia de tiempo: $diferenciaMs milisegundos ---');

      // ⚠️ Ampliado a 60,000 ms (1 minuto) por si los relojes están desincronizados
      if (diferenciaMs > 60000 || diferenciaMs < -60000) {
        print('❌ BARRERA ACTIVA: El código expiró');
        await _mostrarMensaje(
          'QR Expirado',
          'El código ha caducado. Diferencia: ${diferenciaMs}ms',
          Colors.red,
        );
        return;
      }

      // 3. Tomar credenciales
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      final numeroEmpleado = prefs.getString('numero_empleado') ?? '';

      print('--- Número de empleado en memoria: "$numeroEmpleado" ---');

      if (numeroEmpleado.isEmpty) {
        print('❌ BARRERA ACTIVA: Sesión vacía');
        await _mostrarMensaje(
          'Sesión Inválida',
          'No hay sesión activa. Vuelve a iniciar sesión.',
          Colors.red,
        );
        return;
      }

      _mostrarMensajeCarga();

      // 4. Enviar los datos
      await _validarRegistroConTablet(numeroEmpleado, ipTablet, puertoTablet);
    } on FormatException {
      await _mostrarMensaje(
        'QR Inválido',
        'Este código no pertenece al sistema.',
        Colors.red,
      );
    } catch (e) {
      await _mostrarMensaje(
        'Error',
        'Ocurrió un problema al leer el QR.',
        Colors.red,
      );
    } finally {
      if (mounted) {
        setState(() => _estaProcesando = false);
        if (!_mostrarResultado) {
          await cameraController.start();
        }
      }
    }
  }

  // --- 2. COMUNICACIÓN LAN CON LA TABLET ---
  Future<void> _validarRegistroConTablet(
    String numEmpleado,
    String ip,
    int puerto,
  ) async {
    // 🚀 ATENCIÓN: Apuntamos a la Tablet en la red Wi-Fi local.
    final urlLocalTablet = Uri.parse('http://$ip:$puerto/registrar');

    print('--- Enviando asistencia a la Tablet: $urlLocalTablet ---');

    try {
      String fechaHoraFormateada = DateTime.now()
          .toString()
          .split('.')
          .first
          .replaceAll('-', '/');

      // Solo mandamos lo que la Tablet necesita para armar el paquete final
      final http.Response respuestaTablet;
      try {
        respuestaTablet = await http
            .post(
              urlLocalTablet,
              headers: {
                'Content-Type': 'application/json',
                'Accept': 'application/json',
              },
              body: json.encode({
                'datetime': fechaHoraFormateada,
                'employeeNumber': numEmpleado,
              }),
            )
            .timeout(
              const Duration(seconds: 5),
            ); // Timeout corto por si usa datos móviles
      } finally {
        if (mounted) Navigator.pop(context); // Quitamos diálogo de carga.
      }
      if (!mounted) return;

      if (respuestaTablet.statusCode == 200 ||
          respuestaTablet.statusCode == 201) {
        print("--- LA TABLET ACEPTÓ EL REGISTRO ---");

        await showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (context) => const AttendanceConfirmationDialog(),
        );
        if (mounted) setState(() => _mostrarResultado = true);
      } else {
        // La tablet rechazó el registro o el servidor de internet falló
        final errorDecode = json.decode(respuestaTablet.body);
        await _mostrarMensaje(
          'Error de Registro',
          errorDecode['mensaje'] ?? 'La tablet rechazó el registro.',
          Colors.orange,
        );
      }
    } catch (e) {
      // Si el empleado usa datos móviles, la petición caerá aquí por "Timeout"
      await _mostrarMensaje(
        'Fallo de Red Wi-Fi',
        'No se pudo encontrar la Tablet. Asegúrate de estar conectado a la misma red Wi-Fi de la oficina y no usar datos móviles.',
        Colors.red,
      );
      print("Excepción Local: $e");
    }
  }

  // --- MENSAJES DE UTILIDAD ---
  void _mostrarMensajeCarga() {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => const AlertDialog(
        content: Row(
          children: [
            CircularProgressIndicator(),
            SizedBox(width: 20),
            Text("Conectando con la Tablet..."),
          ],
        ),
      ),
    );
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
      appBar: AppBar(title: const Text('Escáner de Asistencia')),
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
      ],
    );
  }
}
