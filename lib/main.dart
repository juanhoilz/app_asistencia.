import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http;

import 'dart:convert';

import 'api_config.dart';
import 'attendance_clock.dart';
import 'user_session.dart';
import 'scanner_view.dart';
import 'login_style.dart';
import 'server_setup_screen.dart';

Future<void> _prepararHora(SharedPreferences prefs, http.Client client) async {
  try {
    final sample = await AttendanceClock.deviceSample();
    await AttendanceClock(prefs, client).forScan(sample);
  } on AttendanceTimeUnavailable {
    // Si no hubo conexión, el escáner vuelve a intentarlo al leer el QR.
  }
}

void main() {
  runApp(const MiAppAsistencia());
}

class MiAppAsistencia extends StatelessWidget {
  const MiAppAsistencia({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'App de Asistencia',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.deepPurple),
        useMaterial3: true,
      ),
      home: const SessionStart(),
      routes: {'/login': (_) => const LoginScreen()},
    );
  }
}

class SessionStart extends StatefulWidget {
  const SessionStart({super.key});
  @override
  State<SessionStart> createState() => _SessionStartState();
}

class _SessionStartState extends State<SessionStart> {
  late Future<Widget> destination = _restore();
  void _reload() {
    setState(() {
      destination = _restore();
    });
  }

  Future<Widget> _restore() async {
    final prefs = await SharedPreferences.getInstance();
    if (!ApiConfig.restore(prefs)) {
      return ServerSetupScreen(preferences: prefs, onConfigured: _reload);
    }
    final client = http.Client();
    try {
      final session = await UserSession(prefs, client).restore();
      if (session == null) return const LoginScreen();
      await _prepararHora(prefs, client);
      return const ScannerScreen();
    } finally {
      client.close();
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Widget>(
    future: destination,
    builder: (_, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Scaffold(body: Center(child: CircularProgressIndicator()));
      }
      return snapshot.data ??
          Scaffold(
            body: Center(
              child: TextButton(
                onPressed: _reload,
                child: const Text('No se pudo abrir la app. Reintentar'),
              ),
            ),
          );
    },
  );
}

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  bool _isLoading = false;
  bool _isChangingSite = false;
  bool _obscurePassword = true;
  final http.Client _client = http.Client();

  @override
  void dispose() {
    _client.close();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _changeSite() async {
    if (_isLoading || _isChangingSite) return;
    FocusScope.of(context).unfocus();
    setState(() => _isChangingSite = true);

    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      final navigator = Navigator.of(context);
      await navigator.push<void>(
        MaterialPageRoute(
          builder: (_) => ServerSetupScreen(
            preferences: prefs,
            canCancel: true,
            onConfigured: navigator.pop,
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _isChangingSite = false);
    }
  }

  Future<void> _iniciarSesion() async {
    if (_isLoading || _isChangingSite) return;
    String email = _emailController.text.trim();
    String password = _passwordController.text;

    if (email.isEmpty || password.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Por favor, llena todos los campos')),
      );
      return;
    }

    setState(() => _isLoading = true);

    try {
      final url = authenticationUrl;
      final respuesta = await _client
          .post(
            url,
            headers: {
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: json.encode({'email': email, 'password': password}),
          )
          .timeout(const Duration(seconds: 15));

      if (respuesta.statusCode == 200 || respuesta.statusCode == 201) {
        final datos = json.decode(respuesta.body);

        final prefs = await SharedPreferences.getInstance();
        await UserSession(prefs, _client).save(datos, email: email);
        await _prepararHora(prefs, _client);

        if (mounted) {
          Navigator.pushReplacement(
            context,
            MaterialPageRoute(builder: (context) => const ScannerScreen()),
          );
        }
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(apiError(respuesta, 'No se pudo iniciar sesión')),
            backgroundColor: LoginColors.error,
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            e is ApiException ? e.message : 'No se pudo iniciar sesión. Comprueba la conexión y vuelve a intentar.',
          ),
          backgroundColor: LoginColors.error,
        ),
      );
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final siteName = ApiConfig.siteName;
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: const BorderSide(color: LoginColors.border),
    );
    return Theme(
      data: Theme.of(context).copyWith(
        colorScheme: ColorScheme.fromSeed(
          seedColor: LoginColors.primary,
          primary: LoginColors.primary,
          surface: Colors.white,
          onSurface: LoginColors.graphite,
          error: LoginColors.error,
          brightness: Brightness.light,
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: Colors.white,
          floatingLabelBehavior: FloatingLabelBehavior.always,
          labelStyle: const TextStyle(
            color: LoginColors.secondary,
            fontSize: 16,
          ),
          floatingLabelStyle: const TextStyle(
            color: LoginColors.secondary,
            fontSize: 16,
          ),
          prefixIconColor: LoginColors.secondary,
          suffixIconColor: LoginColors.secondary,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 18,
          ),
          border: border,
          enabledBorder: border,
          disabledBorder: border,
          focusedBorder: border.copyWith(
            borderSide: const BorderSide(color: LoginColors.primary, width: 2),
          ),
        ),
      ),
      child: Scaffold(
        backgroundColor: LoginColors.pearl,
        body: LoginSurface(
          children: [
            Container(
              width: 120,
              height: 120,
              decoration: BoxDecoration(
                color: LoginColors.graphite,
                borderRadius: BorderRadius.circular(24),
              ),
              child: Image.asset(
                'assets/images/icono-qr-logomovil.png',
                fit: BoxFit.contain,
                semanticLabel: 'Logo de la aplicación',
              ),
            ),
            const SizedBox(height: 24),
            const Text(
              'Acceso Empleado',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: LoginColors.graphite,
                fontSize: 28,
                fontWeight: FontWeight.w600,
                height: 1.2,
              ),
            ),
            const SizedBox(height: 36),
            TextField(
              controller: _emailController,
              enabled: !_isLoading,
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              autofillHints: const [AutofillHints.username],
              autocorrect: false,
              style: const TextStyle(fontSize: 16, color: LoginColors.graphite),
              decoration: const InputDecoration(
                labelText: 'Correo electrónico',
                prefixIcon: Icon(Icons.mail_outline),
              ),
            ),
            const SizedBox(height: 24),
            TextField(
              controller: _passwordController,
              enabled: !_isLoading,
              obscureText: _obscurePassword,
              autocorrect: false,
              enableSuggestions: false,
              autofillHints: const [AutofillHints.password],
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _iniciarSesion(),
              style: const TextStyle(fontSize: 16, color: LoginColors.graphite),
              decoration: InputDecoration(
                labelText: 'Contraseña',
                prefixIcon: const Icon(Icons.lock_outline),
                suffixIcon: IconButton(
                  tooltip: _obscurePassword
                      ? 'Mostrar contraseña'
                      : 'Ocultar contraseña',
                  onPressed: _isLoading
                      ? null
                      : () => setState(
                          () => _obscurePassword = !_obscurePassword,
                        ),
                  icon: Icon(
                    _obscurePassword
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 32),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                style: ButtonStyle(
                  minimumSize: const WidgetStatePropertyAll(Size(0, 56)),
                  padding: const WidgetStatePropertyAll(
                    EdgeInsets.symmetric(horizontal: 24, vertical: 16),
                  ),
                  shape: WidgetStatePropertyAll(
                    RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  backgroundColor: WidgetStateProperty.resolveWith((states) {
                    if (states.contains(WidgetState.disabled)) {
                      return LoginColors.primary.withValues(alpha: 0.6);
                    }
                    if (states.contains(WidgetState.pressed)) {
                      return LoginColors.pressed;
                    }
                    return LoginColors.primary;
                  }),
                  foregroundColor: const WidgetStatePropertyAll(Colors.white),
                ),
                onPressed: _isLoading || _isChangingSite
                    ? null
                    : _iniciarSesion,
                child: _isLoading
                    ? const SizedBox(
                        width: 24,
                        height: 24,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                          semanticsLabel: 'Iniciando sesión',
                        ),
                      )
                    : const Text(
                        'Continuar',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
              ),
            ),
            if (siteName != null) ...[
              const SizedBox(height: 8),
              Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                children: [
                  Text(
                    'Sede actual: $siteName',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: LoginColors.secondary),
                  ),
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      foregroundColor: LoginColors.primary,
                      iconColor: LoginColors.primary,
                    ),
                    onPressed: _isLoading || _isChangingSite
                        ? null
                        : _changeSite,
                    icon: const Icon(Icons.qr_code_scanner),
                    label: const Text('Cambiar sede'),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
