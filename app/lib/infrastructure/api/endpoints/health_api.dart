import '../api_client.dart';

class BackendHealthStatus {
  const BackendHealthStatus({
    required this.status,
    required this.database,
    required this.uptimeSec,
    required this.p99Ms,
  });

  final String status;
  final String database;
  final double uptimeSec;
  final double p99Ms;

  factory BackendHealthStatus.fromJson(Map<String, dynamic> json) {
    final metrics = (json['metrics'] as Map<String, dynamic>?) ?? const {};
    return BackendHealthStatus(
      status: json['status'] as String? ?? 'unknown',
      database: json['database'] as String? ?? 'unknown',
      uptimeSec: (json['uptimeSec'] as num?)?.toDouble() ?? 0.0,
      p99Ms: (metrics['p99Ms'] as num?)?.toDouble() ?? 0.0,
    );
  }
}

class HealthApi {
  HealthApi(this._client);
  final ApiClient _client;

  Future<BackendHealthStatus> checkHealth() async {
    final json = await _client.getJson('/health');
    return BackendHealthStatus.fromJson(json);
  }

  Future<Map<String, dynamic>> validatePacketFrame(String wireBase64) async {
    return _client.postJson('/v1/packets/validate', {
      'wireBase64': wireBase64,
    });
  }
}
