import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'models.dart';

class ApiClientException implements Exception {
  const ApiClientException(this.message);
  final String message;

  @override
  String toString() => message;
}

abstract class RaceApiClient {
  Future<List<BatchItemResult>> syncBatch(List<LocalLap> laps);

  Future<RemoteLeaderboardResponse> fetchLeaderboard(
    String trackId, {
    String? updatedAfter,
  });
}

/// Cliente HTTP contra la API Rust. Solo vive en `data/` para mantener la UI y
/// la lógica libres de detalles de transporte.
class HttpRaceApiClient implements RaceApiClient {
  HttpRaceApiClient({
    required this.baseUrl,
    http.Client? client,
    this.timeout = const Duration(seconds: 10),
  }) : _client = client ?? http.Client();

  final String baseUrl;
  final http.Client _client;
  final Duration timeout;

  @override
  Future<List<BatchItemResult>> syncBatch(List<LocalLap> laps) async {
    final uri = Uri.parse('$baseUrl/sync/batch');
    final body = jsonEncode({
      'laps': laps.map((l) => l.toApiJson()).toList(),
    });

    final http.Response response;
    try {
      response = await _client
          .post(
            uri,
            headers: const {'Content-Type': 'application/json'},
            body: body,
          )
          .timeout(timeout);
    } on TimeoutException {
      throw ApiClientException(
        'Tiempo de espera agotado al conectar con el servidor ($baseUrl).',
      );
    } catch (e) {
      throw ApiClientException('Sin conexión con el servidor ($baseUrl): $e');
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiClientException(_extractServerError(response));
    }

    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    final rawResults = decoded['results'] as List<dynamic>? ?? const [];
    return rawResults
        .map((e) => BatchItemResult.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<RemoteLeaderboardResponse> fetchLeaderboard(
    String trackId, {
    String? updatedAfter,
  }) async {
    final queryParams = <String, String>{
      'track_id': trackId,
      if (updatedAfter != null && updatedAfter.isNotEmpty)
        'updated_after': updatedAfter,
    };
    final uri = Uri.parse('$baseUrl/leaderboard').replace(
      queryParameters: queryParams,
    );

    final http.Response response;
    try {
      response = await _client.get(uri).timeout(timeout);
    } on TimeoutException {
      throw ApiClientException(
        'Tiempo de espera agotado al descargar la clasificación ($baseUrl).',
      );
    } catch (e) {
      throw ApiClientException('Sin conexión al descargar el leaderboard ($baseUrl): $e');
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiClientException(_extractServerError(response));
    }

    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    return RemoteLeaderboardResponse.fromJson(decoded);
  }

  String _extractServerError(http.Response response) {
    try {
      final map = jsonDecode(response.body) as Map<String, dynamic>;
      final err = map['error'] as Map<String, dynamic>?;
      if (err != null && err['message'] is String) {
        return 'Error del servidor (${response.statusCode}): ${err['message']}';
      }
    } catch (_) {
      // Si el cuerpo no es JSON, devolvemos un resumen simple con el código HTTP.
    }
    return 'Error del servidor (${response.statusCode})';
  }
}
