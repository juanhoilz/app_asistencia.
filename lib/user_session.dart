import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'api_config.dart';

class ApiException implements Exception {
  const ApiException(this.message, [this.status]);
  final String message;
  final int? status;
}

class SessionExpiredException extends ApiException {
  const SessionExpiredException() : super('Inicia sesión nuevamente.');
}

String apiError(http.Response response, String fallback) {
  try {
    final data = jsonDecode(response.body);
    if (data is Map && data['errorMessage'] is String) {
      return data['errorMessage'] as String;
    }
  } on FormatException {
    // Un proxy puede responder HTML en lugar de JSON.
  }
  return '$fallback (HTTP ${response.statusCode}).';
}

class UserSession {
  UserSession(this.preferences, this.client);
  final SharedPreferences preferences;
  final http.Client client;
  static const vault = FlutterSecureStorage();
  static const key = 'attendance_session_v1';

  Future<Map<String, dynamic>?> restore() async {
    final raw = await vault.read(key: key);
    if (raw != null) {
      try {
        final saved = jsonDecode(raw);
        if (saved is Map<String, dynamic> &&
            saved['api'] == sessionApiUrl.toString()) {
          return saved;
        }
      } on FormatException {
        return null;
      }
      return null;
    }
    if (preferences.getString('session_api') != sessionApiUrl.toString()) {
      return null;
    }
    final legacy = {
      for (final k in [
        'numero_empleado',
        'access_token',
        'refresh_token',
        'expires_at',
      ])
        k: preferences.get(k),
    };
    try {
      await save(legacy, email: preferences.getString('logged_email'));
    } on ApiException {
      return null;
    }
    return restore();
  }

  static String? _employee(dynamic value) {
    if (value is! String && value is! int) return null;
    final employee = value.toString().trim();
    if (employee.isEmpty ||
        employee.toLowerCase() == 'null' ||
        employee.toLowerCase() == 'admin') {
      return null;
    }
    return employee;
  }

  Future<void> save(dynamic data, {String? email}) async {
    if (data is! Map) {
      throw const ApiException('La respuesta de sesión no es válida.');
    }
    final employee = _employee(data['numero_empleado']);
    final access = data['access_token'];
    final refresh = data['refresh_token'];
    final expires = data['expires_at'];
    if (employee == null ||
        access is! String ||
        access.trim().isEmpty ||
        refresh is! String ||
        refresh.trim().isEmpty ||
        expires is! int ||
        expires <= 0) {
      throw const ApiException('La sesión recibida está incompleta.');
    }
    await vault.write(
      key: key,
      value: jsonEncode({
        'api': sessionApiUrl.toString(),
        'email': email?.trim().toLowerCase(),
        'numero_empleado': employee,
        'access_token': access,
        'refresh_token': refresh,
        'expires_at': expires,
      }),
    );
    await _clearLegacy();
  }

  Future<void> clear() async {
    await _clearLegacy();
    await vault.delete(key: key);
  }

  Future<void> _clearLegacy() async {
    for (final key in [
      'numero_empleado',
      'access_token',
      'refresh_token',
      'expires_at',
      'session_api',
      'logged_email',
    ]) {
      await preferences.remove(key);
    }
  }

  Future<String> employeeForAttendance(DateTime verifiedUtc) async {
    final saved = await restore();
    final employee = _employee(saved?['numero_empleado']);
    final expires = saved?['expires_at'];
    if (saved == null || employee == null || expires is! int || expires <= 0) {
      throw const SessionExpiredException();
    }
    if (expires > verifiedUtc.millisecondsSinceEpoch ~/ 1000 + 30) {
      return employee;
    }

    final http.Response response;
    try {
      response = await client
          .post(
            refreshTokenUrl,
            headers: {
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: jsonEncode({'refresh_token': saved['refresh_token']}),
          )
          .timeout(const Duration(seconds: 5));
    } on TimeoutException {
      return employee;
    } on SocketException {
      return employee;
    } on http.ClientException {
      return employee;
    }

    if (response.statusCode >= 500 && response.statusCode < 600) {
      return employee;
    }
    if (response.statusCode == 401 || response.statusCode == 403) {
      await clear();
      throw const SessionExpiredException();
    }
    if (response.statusCode != 200) {
      throw ApiException(
        apiError(response, 'No se pudo renovar la sesión'),
        response.statusCode,
      );
    }
    final renewed = jsonDecode(response.body);
    await save(renewed, email: saved['email'] as String?);
    return _employee(renewed['numero_empleado'])!;
  }
}
