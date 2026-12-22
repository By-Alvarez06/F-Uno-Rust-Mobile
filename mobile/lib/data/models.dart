/// Modelos de datos compartidos entre almacenamiento local, lógica y UI.
class Driver {
  const Driver({
    required this.id,
    required this.name,
    required this.team,
    required this.colorHex,
  });

  final String id;
  final String name;
  final String team;
  final int colorHex;
}

class Track {
  const Track({
    required this.id,
    required this.name,
    required this.country,
    required this.lengthMeters,
  });

  final String id;
  final String name;
  final String country;
  final int lengthMeters;
}

enum SyncStatus {
  pending('pending'),
  synced('synced'),
  rejected('rejected');

  const SyncStatus(this.wireValue);
  final String wireValue;

  static SyncStatus fromWire(String value) {
    return SyncStatus.values.firstWhere(
      (s) => s.wireValue == value,
      orElse: () => SyncStatus.pending,
    );
  }
}

class LocalLap {
  const LocalLap({
    required this.id,
    required this.driverId,
    required this.trackId,
    required this.lapMs,
    required this.recordedAt,
    required this.syncStatus,
    this.rejectionReason,
  });

  final String id;
  final String driverId;
  final String trackId;
  final int lapMs;
  final DateTime recordedAt;
  final SyncStatus syncStatus;
  final String? rejectionReason;

  LocalLap copyWith({
    SyncStatus? syncStatus,
    String? rejectionReason,
  }) {
    return LocalLap(
      id: id,
      driverId: driverId,
      trackId: trackId,
      lapMs: lapMs,
      recordedAt: recordedAt,
      syncStatus: syncStatus ?? this.syncStatus,
      rejectionReason: rejectionReason,
    );
  }

  Map<String, dynamic> toApiJson() {
    return {
      'id': id,
      'driver_id': driverId,
      'track_id': trackId,
      'lap_ms': lapMs,
      'recorded_at': recordedAt.toUtc().toIso8601String(),
    };
  }
}

class RemoteLeaderboardEntry {
  const RemoteLeaderboardEntry({
    required this.position,
    required this.driverId,
    required this.bestLapMs,
    required this.points,
  });

  final int position;
  final String driverId;
  final int bestLapMs;
  final int points;

  factory RemoteLeaderboardEntry.fromJson(Map<String, dynamic> json) {
    return RemoteLeaderboardEntry(
      position: (json['position'] as num).toInt(),
      driverId: json['driver_id'] as String,
      bestLapMs: (json['best_lap_ms'] as num).toInt(),
      points: (json['points'] as num).toInt(),
    );
  }
}

class CombinedLeaderboardRow {
  const CombinedLeaderboardRow({
    required this.position,
    required this.driverId,
    required this.bestLapMs,
    required this.points,
    required this.isProvisional,
  });

  final int position;
  final String driverId;
  final int bestLapMs;
  final int points;
  final bool isProvisional;
}

class TrackSyncState {
  const TrackSyncState({
    required this.trackId,
    this.serverTime,
    this.lastSyncedAt,
  });

  final String trackId;
  final String? serverTime;
  final DateTime? lastSyncedAt;
}

class BatchItemResult {
  const BatchItemResult({
    required this.id,
    required this.status,
    this.reason,
  });

  final String id;
  final String status;
  final String? reason;

  factory BatchItemResult.fromJson(Map<String, dynamic> json) {
    return BatchItemResult(
      id: json['id'] as String,
      status: json['status'] as String,
      reason: json['reason'] as String?,
    );
  }
}

class RemoteLeaderboardResponse {
  const RemoteLeaderboardResponse({
    required this.trackId,
    required this.changed,
    required this.serverTime,
    required this.entries,
  });

  final String trackId;
  final bool changed;
  final String serverTime;
  final List<RemoteLeaderboardEntry> entries;

  factory RemoteLeaderboardResponse.fromJson(Map<String, dynamic> json) {
    final rawEntries = (json['entries'] as List<dynamic>? ?? const []);
    return RemoteLeaderboardResponse(
      trackId: json['track_id'] as String,
      changed: json['changed'] as bool,
      serverTime: json['server_time'] as String,
      entries: rawEntries
          .map((e) => RemoteLeaderboardEntry.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}
