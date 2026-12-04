import 'package:flutter/material.dart';

import 'login_style.dart';

const _registeredTitle = 'Asistencia registrada';

class AttendanceConfirmationDialog extends StatelessWidget {
  const AttendanceConfirmationDialog({super.key});

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.white.withValues(alpha: 0.98),
      surfaceTintColor: Colors.transparent,
      elevation: 8,
      shadowColor: LoginColors.graphite.withValues(alpha: 0.16),
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: const BorderSide(color: Colors.white),
      ),
      child: SingleChildScrollView(
        child: _AttendanceResultContent(
          title: _registeredTitle,
          message: 'Tu asistencia se envió correctamente.',
          icon: Icons.check_rounded,
          primaryLabel: 'Aceptar',
          onPrimary: () => Navigator.of(context).pop(),
          isDialog: true,
        ),
      ),
    );
  }
}

class AttendanceResultView extends StatelessWidget {
  const AttendanceResultView({
    super.key,
    required this.onScanAgain,
    required this.onExit,
  });

  final VoidCallback onScanAgain;
  final VoidCallback onExit;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: LoginColors.pearl,
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Card(
            margin: EdgeInsets.zero,
            color: Colors.white,
            surfaceTintColor: Colors.transparent,
            elevation: 8,
            shadowColor: LoginColors.graphite.withValues(alpha: 0.16),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24),
            ),
            child: _AttendanceResultContent(
              title: _registeredTitle,
              icon: Icons.qr_code_scanner_rounded,
              primaryLabel: 'Escanear nuevamente',
              onPrimary: onScanAgain,
              secondaryAction: OutlinedButton(
                onPressed: onExit,
                style: OutlinedButton.styleFrom(
                  foregroundColor: LoginColors.primary,
                  backgroundColor: Colors.white,
                  minimumSize: const Size(0, 52),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                  side: const BorderSide(color: LoginColors.primary),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                  textStyle: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                child: const Text('Salir'),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AttendanceResultContent extends StatelessWidget {
  const _AttendanceResultContent({
    required this.title,
    required this.icon,
    required this.primaryLabel,
    required this.onPrimary,
    this.message,
    this.secondaryAction,
    this.isDialog = false,
  });

  final String title;
  final IconData icon;
  final String primaryLabel;
  final VoidCallback onPrimary;
  final String? message;
  final Widget? secondaryAction;
  final bool isDialog;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 372),
        child: DefaultTextStyle.merge(
          textAlign: TextAlign.center,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ExcludeSemantics(
                child: Container(
                  width: 88,
                  height: 88,
                  decoration: BoxDecoration(
                    color: LoginColors.turquoise,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(icon, size: 48, color: LoginColors.primary),
                ),
              ),
              const SizedBox(height: 24),
              Semantics(
                namesRoute: isDialog,
                header: true,
                child: Text(
                  title,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w600,
                    color: LoginColors.graphite,
                  ),
                ),
              ),
              if (message case final text?) ...[
                const SizedBox(height: 30),
                Text(
                  text,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 16,
                    height: 1.4,
                    color: LoginColors.secondary,
                  ),
                ),
              ],
              const SizedBox(height: 32),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: onPrimary,
                  style: ButtonStyle(
                    minimumSize: const WidgetStatePropertyAll(Size(0, 52)),
                    padding: const WidgetStatePropertyAll(
                      EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                    ),
                    backgroundColor: WidgetStateProperty.resolveWith((states) {
                      if (states.contains(WidgetState.disabled)) return null;
                      return states.contains(WidgetState.pressed)
                          ? LoginColors.pressed
                          : LoginColors.primary;
                    }),
                    foregroundColor: WidgetStateProperty.resolveWith(
                      (states) => states.contains(WidgetState.disabled)
                          ? null
                          : Colors.white,
                    ),
                    textStyle: const WidgetStatePropertyAll(
                      TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                    ),
                    shape: WidgetStatePropertyAll(
                      RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                  ),
                  child: Text(primaryLabel, textAlign: TextAlign.center),
                ),
              ),
              if (secondaryAction case final action?) ...[
                const SizedBox(height: 16),
                SizedBox(width: double.infinity, child: action),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
