import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;

/// Sem internet ou servidor fora do ar: os dados seguem salvos no aparelho.
class CloudOffline implements Exception {}

/// A conta precisa entrar de novo.
class CloudSignedOut implements Exception {}

class CloudFailure implements Exception {
  CloudFailure(this.message);
  final String message;
  @override
  String toString() => message;
}

class CloudSession {
  CloudSession({
    required this.user,
    required this.email,
    required this.access,
    required this.refresh,
    required this.expires,
  });
  final String user, email, access, refresh;
  final DateTime expires;

  factory CloudSession.fromJson(Map<String, dynamic> m) => CloudSession(
    user: m['user'] as String,
    email: m['email'] as String,
    access: m['access'] as String,
    refresh: m['refresh'] as String,
    expires: DateTime.parse(m['expires'] as String),
  );
  Map<String, dynamic> toJson() => {
    'user': user,
    'email': email,
    'access': access,
    'refresh': refresh,
    'expires': expires.toUtc().toIso8601String(),
  };
}

/// Conversa com o Supabase: entrar, trocar registros e guardar fotos.
class CloudApi {
  CloudApi(this.url, this.key, [http.Client? client])
    : _http = client ?? http.Client();

  static const _url = String.fromEnvironment('MS_CLOUD_URL'),
      _key = String.fromEnvironment('MS_CLOUD_KEY');

  /// Endereço e chave pública vêm de config.local.json. Sem eles, o app
  /// funciona só no aparelho.
  static CloudApi? fromEnvironment() =>
      _url.isEmpty || _key.isEmpty ? null : CloudApi(_url, _key);

  final String url, key;
  final http.Client _http;

  Future<http.Response> _send(
    String method,
    String path, {
    String? access,
    Object? json,
    Uint8List? bytes,
    String? type,
  }) async {
    final request = http.Request(method, Uri.parse('$url$path'))
      ..headers['apikey'] = key;
    if (access != null) request.headers['Authorization'] = 'Bearer $access';
    if (json != null) {
      request
        ..headers['Content-Type'] = 'application/json'
        ..body = jsonEncode(json);
    } else if (bytes != null) {
      request
        ..headers['Content-Type'] = type!
        ..bodyBytes = bytes;
    }
    final http.Response response;
    try {
      response = await http.Response.fromStream(
        await _http.send(request),
      ).timeout(const Duration(seconds: 40));
    } on Exception {
      throw CloudOffline();
    }
    // Projeto pausado, em manutenção ou sobrecarregado.
    if (response.statusCode >= 500) throw CloudOffline();
    return response;
  }

  static Map<String, dynamic> _map(http.Response r) {
    try {
      final v = jsonDecode(utf8.decode(r.bodyBytes));
      if (v is Map<String, dynamic>) return v;
    } catch (_) {}
    return {};
  }

  CloudSession _session(http.Response r) {
    final m = _map(r), user = m['user'];
    if (m['access_token'] is! String || user is! Map) {
      throw CloudFailure('O servidor respondeu de um jeito inesperado.');
    }
    return CloudSession(
      user: user['id'] as String,
      email: user['email'] as String? ?? '',
      access: m['access_token'] as String,
      refresh: m['refresh_token'] as String,
      expires: DateTime.now().add(
        Duration(seconds: (m['expires_in'] as num?)?.round() ?? 3600),
      ),
    );
  }

  Future<CloudSession> signIn(String email, String password) async {
    final r = await _send(
      'POST',
      '/auth/v1/token?grant_type=password',
      json: {'email': email, 'password': password},
    );
    if (r.statusCode == 200) return _session(r);
    throw CloudFailure(switch (_map(r)['error_code']) {
      'invalid_credentials' => 'E-mail ou senha não conferem.',
      'email_not_confirmed' => 'Esse e-mail ainda não foi confirmado.',
      _ when r.statusCode == 429 =>
        'Muitas tentativas seguidas. Espere um minuto e tente de novo.',
      _ => 'Não consegui entrar. Tente de novo.',
    });
  }

  Future<CloudSession> refresh(CloudSession s) async {
    final r = await _send(
      'POST',
      '/auth/v1/token?grant_type=refresh_token',
      json: {'refresh_token': s.refresh},
    );
    if (r.statusCode == 200) return _session(r);
    if (r.statusCode == 429) throw CloudOffline();
    throw CloudSignedOut();
  }

  Future<void> signOut(CloudSession s) =>
      _send('POST', '/auth/v1/logout?scope=local', access: s.access);

  /// Envia [changes] e recebe tudo o que mudou depois de [since].
  Future<Map<String, dynamic>> sync(
    CloudSession s,
    int since,
    List<Map<String, dynamic>> changes,
  ) async {
    final r = await _send(
      'POST',
      '/rest/v1/rpc/sincronizar',
      access: s.access,
      json: {'desde': since, 'mudancas': changes},
    );
    if (r.statusCode == 401) throw CloudSignedOut();
    final m = _map(r);
    if (r.statusCode != 200 || m['registros'] is! List) {
      throw CloudFailure('A nuvem recusou os dados (${r.statusCode}).');
    }
    return m;
  }

  Future<void> upload(CloudSession s, String name, Uint8List bytes) async {
    final png = bytes.length > 3 && bytes[0] == 0x89 && bytes[1] == 0x50;
    final webp = bytes.length > 11 && bytes[0] == 0x52 && bytes[8] == 0x57;
    final r = await _send(
      'POST',
      '/storage/v1/object/fotos/${s.user}/$name',
      access: s.access,
      bytes: bytes,
      type: png
          ? 'image/png'
          : webp
          ? 'image/webp'
          : 'image/jpeg',
    );
    // A foto nunca muda depois de criada: se já está lá, está certo.
    if (r.statusCode == 200 ||
        r.statusCode == 409 ||
        '${_map(r)['statusCode']}' == '409') {
      return;
    }
    throw CloudFailure('Uma foto não foi aceita (${r.statusCode}).');
  }

  /// Nulo quando o outro aparelho ainda não enviou a foto.
  Future<Uint8List?> download(CloudSession s, String name) async {
    final r = await _send(
      'GET',
      '/storage/v1/object/authenticated/fotos/${s.user}/$name',
      access: s.access,
    );
    return r.statusCode == 200 ? r.bodyBytes : null;
  }
}
