import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

class SiteConfig {
  const SiteConfig._(this.url, this._name);

  final String url;
  final String? _name;

  String get name {
    final identifier = Uri.parse(url).pathSegments.first;
    return _name ?? ApiConfig._knownSiteNames[identifier] ?? identifier;
  }

  String get _storedValue =>
      _name == null ? url : jsonEncode({'url': url, 'name': _name});
}

class ApiConfig {
  static const _storageKey = 'configured_api_url';
  static const _localTestUrl = 'http://192.168.1.16/horaexactaapp/web/api';
  static const _knownSiteNames = {'horaexactaapp': 'Hora Exacta'};
  static final _serverPattern = RegExp(
    r'^https://controldeasistenciastec\.com/[a-zA-Z0-9_-]+/web/api$',
  );
  static SiteConfig? _site;

  static String get baseUrl =>
      _site?.url ?? (throw StateError('Escanea el QR de configuración.'));
  static String? get siteName => _site?.name;

  static String? parseServerUrl(String? value) {
    final url = value?.trim();
    if (url == null) return null;
    final base = url.endsWith('/') ? url.substring(0, url.length - 1) : url;
    return base == _localTestUrl || _serverPattern.hasMatch(base) ? base : null;
  }

  static bool restore(SharedPreferences preferences) {
    final saved = preferences.get(_storageKey);
    _site = parseSite(saved is String ? saved : null);
    return _site != null;
  }

  static SiteConfig? parseSite(String? value) {
    final url = parseServerUrl(value);
    if (url != null) return SiteConfig._(url, null);
    if (value == null || !value.trimLeft().startsWith('{')) return null;

    try {
      final data = jsonDecode(value);
      if (data is! Map<String, dynamic> || data['url'] is! String) return null;
      final url = parseServerUrl(data['url'] as String);
      if (url == null) return null;
      final name = data['name'];
      final trimmedName = name is String ? name.trim() : '';
      return SiteConfig._(url, trimmedName.isEmpty ? null : trimmedName);
    } on FormatException {
      return null;
    }
  }

  static Future<bool> save(SharedPreferences preferences, String value) async {
    final site = parseSite(value);
    return site != null && await saveSite(preferences, site);
  }

  static Future<bool> saveSite(
    SharedPreferences preferences,
    SiteConfig site,
  ) async {
    if (!await preferences.setString(_storageKey, site._storedValue)) {
      return false;
    }
    _site = site;
    return true;
  }

  static Uri endpoint(String path) => Uri.parse('$baseUrl/$path');
}

Uri apiEndpoint(String path) => ApiConfig.endpoint(path);

Uri get authenticationUrl => apiEndpoint('users/authentication');
Uri get refreshTokenUrl => apiEndpoint('users/authentication/refresh-token');
Uri get sessionApiUrl => apiEndpoint('');
