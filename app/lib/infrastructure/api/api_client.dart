import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../core/config/constants.dart';
import '../../core/errors/exceptions.dart';

/// Optional HTTP client for directory registration/lookup and health telemetry.
class ApiClient {
  ApiClient({
    required this.baseUrl,
    http.Client? client,
  }) : _client = client ?? http.Client();

  String baseUrl;
  final http.Client _client;

  Uri _buildUri(String path) {
    final normalizedBase = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    final normalizedPath = path.startsWith('/') ? path : '/$path';
    return Uri.parse('$normalizedBase$normalizedPath');
  }

  Future<Map<String, dynamic>> getJson(String path) async {
    final res = await _client
        .get(_buildUri(path), headers: const {'accept': 'application/json'})
        .timeout(AppConstants.apiTimeout);
    return _decodeResponse(res);
  }

  Future<Map<String, dynamic>> postJson(
    String path,
    Map<String, dynamic> body,
  ) async {
    final res = await _client
        .post(
          _buildUri(path),
          headers: const {
            'content-type': 'application/json',
            'accept': 'application/json',
          },
          body: jsonEncode(body),
        )
        .timeout(AppConstants.apiTimeout);
    return _decodeResponse(res);
  }

  Map<String, dynamic> _decodeResponse(http.Response res) {
    final decoded = res.body.isNotEmpty
        ? jsonDecode(res.body) as Map<String, dynamic>
        : <String, dynamic>{};
    if (res.statusCode < 200 || res.statusCode >= 300) {
      final errObj = decoded['error'] as Map<String, dynamic>?;
      final message = errObj?['message'] as String? ?? 'HTTP ${res.statusCode}';
      throw ApiHttpException(res.statusCode, message);
    }
    return decoded;
  }

  void dispose() => _client.close();
}
