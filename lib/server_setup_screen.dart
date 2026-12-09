import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api_config.dart';
import 'login_style.dart';

class ServerSetupScreen extends StatefulWidget {
  const ServerSetupScreen({
    super.key,
    required this.preferences,
    required this.onConfigured,
    this.canCancel = false,
  });

  final SharedPreferences preferences;
  final VoidCallback onConfigured;
  final bool canCancel;

  @override
  State<ServerSetupScreen> createState() => _ServerSetupScreenState();
}

class _ServerSetupScreenState extends State<ServerSetupScreen> {
  SiteConfig? _site;
  String? _error;
  bool _saving = false;
  int _cameraAttempt = 0;

  void _onDetect(BarcodeCapture capture) {
    if (!mounted || _site != null) return;

    for (final barcode in capture.barcodes) {
      if (barcode.format != BarcodeFormat.qrCode) continue;
      final site = ApiConfig.parseSite(barcode.rawValue);
      if (site != null) {
        setState(() {
          _site = site;
          _error = null;
        });
        return;
      }
      _showError('Usa un QR con la URL completa de una API admitida.');
    }
  }

  void _showError(String message) {
    if (mounted && _error != message) setState(() => _error = message);
  }

  Future<void> _confirmServer() async {
    final site = _site;
    if (_saving || site == null) return;

    setState(() {
      _saving = true;
      _error = null;
    });
    var saved = false;
    try {
      saved = await ApiConfig.saveSite(widget.preferences, site);
    } on Exception {
      // Keep the scan available so the user can retry saving it.
    }
    if (!mounted) return;
    if (saved) {
      widget.onConfigured();
      return;
    }
    setState(() {
      _saving = false;
      _error = 'No se pudo guardar el servidor. Inténtalo de nuevo.';
    });
  }

  @override
  Widget build(BuildContext context) =>
      PopScope(canPop: !_saving, child: _buildScreen(context));

  Widget _buildScreen(BuildContext context) {
    final site = _site;
    return Scaffold(
      backgroundColor: LoginColors.pearl,
      appBar: widget.canCancel
          ? AppBar(
              backgroundColor: LoginColors.pearl,
              leading: IconButton(
                tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                icon: const BackButtonIcon(),
                onPressed: _saving ? null : () => Navigator.maybePop(context),
              ),
            )
          : null,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Card(
                color: Colors.white,
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Escanear QR de configuración',
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      const SizedBox(height: 8),
                      if (site == null) ...[
                        const Text(
                          'Coloca el QR de tu sede dentro del recuadro.',
                        ),
                        const SizedBox(height: 16),
                        _cameraPreview(),
                      ] else ...[
                        Text('Sede detectada: ${site.name}'),
                        const SizedBox(height: 8),
                        SelectableText(site.url),
                        const SizedBox(height: 16),
                        FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: LoginColors.primary,
                            foregroundColor: Colors.white,
                          ),
                          onPressed: _saving ? null : _confirmServer,
                          child: Text(
                            _saving ? 'Guardando…' : 'Confirmar servidor',
                          ),
                        ),
                        TextButton(
                          onPressed: _saving
                              ? null
                              : () => setState(() {
                                  _site = null;
                                  _error = null;
                                }),
                          child: const Text('Escanear otro QR'),
                        ),
                      ],
                      if (_error case final error?) ...[
                        const SizedBox(height: 12),
                        Semantics(
                          liveRegion: true,
                          child: Text(
                            error,
                            style: const TextStyle(color: LoginColors.error),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _cameraPreview() => AspectRatio(
    aspectRatio: 4 / 3,
    child: ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = constraints.biggest;
          final side = size.shortestSide * .64;
          final scanWindow = Rect.fromCenter(
            center: size.center(Offset.zero),
            width: side,
            height: side,
          );
          return MobileScanner(
            key: ValueKey(_cameraAttempt),
            scanWindow: scanWindow,
            onDetect: _onDetect,
            onDetectError: (_, _) =>
                _showError('No se pudo leer el QR. Inténtalo de nuevo.'),
            placeholderBuilder: (_) => const ColoredBox(
              color: LoginColors.ice,
              child: Center(child: CircularProgressIndicator()),
            ),
            errorBuilder: (context, error) => ColoredBox(
              color: LoginColors.ice,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        error.errorCode ==
                                MobileScannerErrorCode.permissionDenied
                            ? 'Habilita el permiso de cámara en los ajustes.'
                            : 'No se pudo abrir la cámara.',
                        textAlign: TextAlign.center,
                      ),
                      TextButton(
                        onPressed: () => setState(() {
                          _cameraAttempt++;
                          _error = null;
                        }),
                        child: const Text('Reintentar'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            overlayBuilder: (_, _) => IgnorePointer(
              child: Center(
                child: SizedBox.square(
                  dimension: side,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      border: Border.all(
                        color: LoginColors.turquoise,
                        width: 3,
                      ),
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    ),
  );
}
