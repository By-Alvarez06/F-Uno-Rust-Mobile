import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'models.dart';

class LapStatusUpdate {
  const LapStatusUpdate({
    required this.status,
    this.rejectionReason,
  });

  final SyncStatus status;
  final String? rejectionReason;
}

/// Contrato de persistencia local para desacoplar la lógica de sincronización de `sqflite`
/// y facilitar pruebas unitarias en memoria.
abstract class LocalRaceStore {
  Future<void> insertLap(LocalLap lap);

  Future<List<LocalLap>> getPendingLaps();

  Future<List<LocalLap>> getAllLapsForTrack(String trackId);

  Future<int> getPendingCount();

  Future<void> updateLapStatuses(Map<String, LapStatusUpdate> updates);

  Future<List<RemoteLeaderboardEntry>> getRemoteLeaderboard(String trackId);

  Future<TrackSyncState> getTrackSyncState(String trackId);

  Future<DateTime?> getLatestSyncTime();

  /// Persiste la clasificación descargada y el cursor `server_time` de forma atómica.
  Future<void> saveLeaderboardAndCursor({
    required String trackId,
    required bool changed,
    required String serverTime,
    required List<RemoteLeaderboardEntry> entries,
    required DateTime syncedAt,
  });
}

class SqfliteRaceStore implements LocalRaceStore {
  SqfliteRaceStore({Database? database}) : _db = database;

  Database? _db;

  Future<Database> _database() async {
    if (_db != null) return _db!;
    final dbDir = await getDatabasesPath();
    final path = p.join(dbDir, 'funo_telemetry.db');
    _db = await openDatabase(
      path,
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE local_laps (
            id TEXT PRIMARY KEY,
            driver_id TEXT NOT NULL,
            track_id TEXT NOT NULL,
            lap_ms INTEGER NOT NULL,
            recorded_at TEXT NOT NULL,
            sync_status TEXT NOT NULL,
            rejection_reason TEXT
          )
        ''');
        await db.execute(
          'CREATE INDEX idx_local_laps_status ON local_laps (sync_status)',
        );
        await db.execute(
          'CREATE INDEX idx_local_laps_track ON local_laps (track_id, recorded_at DESC)',
        );
        await db.execute('''
          CREATE TABLE remote_leaderboard_entries (
            track_id TEXT NOT NULL,
            position INTEGER NOT NULL,
            driver_id TEXT NOT NULL,
            best_lap_ms INTEGER NOT NULL,
            points INTEGER NOT NULL,
            PRIMARY KEY (track_id, driver_id)
          )
        ''');
        await db.execute('''
          CREATE TABLE sync_metadata (
            track_id TEXT PRIMARY KEY,
            server_time TEXT,
            last_synced_at TEXT
          )
        ''');
      },
    );
    return _db!;
  }

  @override
  Future<void> insertLap(LocalLap lap) async {
    final db = await _database();
    await db.insert(
      'local_laps',
      {
        'id': lap.id,
        'driver_id': lap.driverId,
        'track_id': lap.trackId,
        'lap_ms': lap.lapMs,
        'recorded_at': lap.recordedAt.toUtc().toIso8601String(),
        'sync_status': lap.syncStatus.wireValue,
        'rejection_reason': lap.rejectionReason,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<List<LocalLap>> getPendingLaps() async {
    final db = await _database();
    final rows = await db.query(
      'local_laps',
      where: 'sync_status = ?',
      whereArgs: [SyncStatus.pending.wireValue],
      orderBy: 'recorded_at ASC',
    );
    return rows.map(_mapLocalLap).toList();
  }

  @override
  Future<List<LocalLap>> getAllLapsForTrack(String trackId) async {
    final db = await _database();
    final rows = await db.query(
      'local_laps',
      where: 'track_id = ?',
      whereArgs: [trackId],
      orderBy: 'recorded_at DESC',
    );
    return rows.map(_mapLocalLap).toList();
  }

  @override
  Future<int> getPendingCount() async {
    final db = await _database();
    final res = await db.rawQuery(
      'SELECT COUNT(*) AS cnt FROM local_laps WHERE sync_status = ?',
      [SyncStatus.pending.wireValue],
    );
    return (res.first['cnt'] as int?) ?? 0;
  }

  @override
  Future<void> updateLapStatuses(Map<String, LapStatusUpdate> updates) async {
    if (updates.isEmpty) return;
    final db = await _database();
    await db.transaction((txn) async {
      final batch = txn.batch();
      for (final entry in updates.entries) {
        batch.update(
          'local_laps',
          {
            'sync_status': entry.value.status.wireValue,
            'rejection_reason': entry.value.rejectionReason,
          },
          where: 'id = ?',
          whereArgs: [entry.key],
        );
      }
      await batch.commit(noResult: true);
    });
  }

  @override
  Future<List<RemoteLeaderboardEntry>> getRemoteLeaderboard(String trackId) async {
    final db = await _database();
    final rows = await db.query(
      'remote_leaderboard_entries',
      where: 'track_id = ?',
      whereArgs: [trackId],
      orderBy: 'position ASC',
    );
    return rows
        .map(
          (row) => RemoteLeaderboardEntry(
            position: row['position'] as int,
            driverId: row['driver_id'] as String,
            bestLapMs: row['best_lap_ms'] as int,
            points: row['points'] as int,
          ),
        )
        .toList();
  }

  @override
  Future<TrackSyncState> getTrackSyncState(String trackId) async {
    final db = await _database();
    final rows = await db.query(
      'sync_metadata',
      where: 'track_id = ?',
      whereArgs: [trackId],
      limit: 1,
    );
    if (rows.isEmpty) {
      return TrackSyncState(trackId: trackId);
    }
    final row = rows.first;
    final lastSyncedRaw = row['last_synced_at'] as String?;
    return TrackSyncState(
      trackId: trackId,
      serverTime: row['server_time'] as String?,
      lastSyncedAt: lastSyncedRaw != null ? DateTime.parse(lastSyncedRaw) : null,
    );
  }

  @override
  Future<DateTime?> getLatestSyncTime() async {
    final db = await _database();
    final rows = await db.rawQuery(
      'SELECT MAX(last_synced_at) AS latest FROM sync_metadata',
    );
    final raw = rows.first['latest'] as String?;
    return raw != null ? DateTime.parse(raw) : null;
  }

  @override
  Future<void> saveLeaderboardAndCursor({
    required String trackId,
    required bool changed,
    required String serverTime,
    required List<RemoteLeaderboardEntry> entries,
    required DateTime syncedAt,
  }) async {
    final db = await _database();
    // Clasificación y cursor se guardan juntos en una transacción: si algo falla,
    // el cursor no avanza sin sus datos correspondientes.
    await db.transaction((txn) async {
      if (changed) {
        await txn.delete(
          'remote_leaderboard_entries',
          where: 'track_id = ?',
          whereArgs: [trackId],
        );
        for (final entry in entries) {
          await txn.insert(
            'remote_leaderboard_entries',
            {
              'track_id': trackId,
              'position': entry.position,
              'driver_id': entry.driverId,
              'best_lap_ms': entry.bestLapMs,
              'points': entry.points,
            },
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
      }

      await txn.insert(
        'sync_metadata',
        {
          'track_id': trackId,
          'server_time': serverTime,
          'last_synced_at': syncedAt.toUtc().toIso8601String(),
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    });
  }

  LocalLap _mapLocalLap(Map<String, Object?> row) {
    return LocalLap(
      id: row['id'] as String,
      driverId: row['driver_id'] as String,
      trackId: row['track_id'] as String,
      lapMs: row['lap_ms'] as int,
      recordedAt: DateTime.parse(row['recorded_at'] as String),
      syncStatus: SyncStatus.fromWire(row['sync_status'] as String),
      rejectionReason: row['rejection_reason'] as String?,
    );
  }
}
