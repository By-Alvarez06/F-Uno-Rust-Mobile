import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:funo_mobile/data/catalog.dart';
import 'package:funo_mobile/data/local_race_store.dart';
import 'package:funo_mobile/data/models.dart';
import 'package:funo_mobile/data/race_api_client.dart';
import 'package:funo_mobile/logic/leaderboard_merger.dart';
import 'package:funo_mobile/logic/sync_service.dart';

class InMemoryRaceStore implements LocalRaceStore {
  final Map<String, LocalLap> laps = {};
  final Map<String, List<RemoteLeaderboardEntry>> remoteBoards = {};
  final Map<String, TrackSyncState> trackStates = {};

  @override
  Future<void> insertLap(LocalLap lap) async {
    laps[lap.id] = lap;
  }

  @override
  Future<List<LocalLap>> getPendingLaps() async {
    return laps.values
        .where((l) => l.syncStatus == SyncStatus.pending)
        .toList()
      ..sort((a, b) => a.recordedAt.compareTo(b.recordedAt));
  }

  @override
  Future<List<LocalLap>> getAllLapsForTrack(String trackId) async {
    return laps.values.where((l) => l.trackId == trackId).toList()
      ..sort((a, b) => b.recordedAt.compareTo(a.recordedAt));
  }

  @override
  Future<int> getPendingCount() async {
    return laps.values.where((l) => l.syncStatus == SyncStatus.pending).length;
  }

  @override
  Future<void> updateLapStatuses(Map<String, LapStatusUpdate> updates) async {
    for (final entry in updates.entries) {
      final existing = laps[entry.key];
      if (existing != null) {
        laps[entry.key] = existing.copyWith(
          syncStatus: entry.value.status,
          rejectionReason: entry.value.rejectionReason,
        );
      }
    }
  }

  @override
  Future<List<RemoteLeaderboardEntry>> getRemoteLeaderboard(String trackId) async {
    return remoteBoards[trackId] ?? const [];
  }

  @override
  Future<TrackSyncState> getTrackSyncState(String trackId) async {
    return trackStates[trackId] ?? TrackSyncState(trackId: trackId);
  }

  @override
  Future<DateTime?> getLatestSyncTime() async {
    DateTime? latest;
    for (final state in trackStates.values) {
      final dt = state.lastSyncedAt;
      if (dt != null && (latest == null || dt.isAfter(latest))) {
        latest = dt;
      }
    }
    return latest;
  }

  @override
  Future<void> saveLeaderboardAndCursor({
    required String trackId,
    required bool changed,
    required String serverTime,
    required List<RemoteLeaderboardEntry> entries,
    required DateTime syncedAt,
  }) async {
    if (changed) {
      remoteBoards[trackId] = entries;
    }
    trackStates[trackId] = TrackSyncState(
      trackId: trackId,
      serverTime: serverTime,
      lastSyncedAt: syncedAt,
    );
  }
}

LocalLap _makeLap(String id, String driverId, String trackId, int lapMs) {
  return LocalLap(
    id: id,
    driverId: driverId,
    trackId: trackId,
    lapMs: lapMs,
    recordedAt: DateTime.utc(2026, 1, 1, 12, 0, 0),
    syncStatus: SyncStatus.pending,
  );
}

void main() {
  test('sync success uploads pending laps, stores leaderboard and incremental cursor', () async {
    final store = InMemoryRaceStore();
    await store.insertLap(_makeLap('lap-1', 'drv-01', 'trk-costa', 71234));
    await store.insertLap(_makeLap('lap-2', 'drv-02', 'trk-costa', 72500));

    final capturedUpdatedAfter = <String?>[];
    var syncCalls = 0;

    final client = MockClient((request) async {
      if (request.url.path == '/sync/batch') {
        syncCalls += 1;
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final laps = body['laps'] as List<dynamic>;
        expect(laps.length, 2);
        return http.Response(
          jsonEncode({
            'results': [
              {'id': 'lap-1', 'status': 'accepted'},
              {'id': 'lap-2', 'status': 'duplicate'},
            ],
          }),
          200,
        );
      }
      if (request.url.path == '/leaderboard') {
        final trackId = request.url.queryParameters['track_id']!;
        capturedUpdatedAfter.add(request.url.queryParameters['updated_after']);
        if (syncCalls == 1 && trackId == 'trk-costa') {
          return http.Response(
            jsonEncode({
              'track_id': trackId,
              'changed': true,
              'server_time': '2026-01-01T12:05:00Z',
              'entries': [
                {'position': 1, 'driver_id': 'drv-01', 'best_lap_ms': 71234, 'points': 25},
                {'position': 2, 'driver_id': 'drv-02', 'best_lap_ms': 72500, 'points': 18},
              ],
            }),
            200,
          );
        }
        return http.Response(
          jsonEncode({
            'track_id': trackId,
            'changed': false,
            'server_time': '2026-01-01T12:06:00Z',
            'entries': [],
          }),
          200,
        );
      }
      return http.Response('not found', 404);
    });

    final api = HttpRaceApiClient(baseUrl: 'http://localhost:8080', client: client);
    final service = SyncService(
      store: store,
      apiClient: api,
      tracks: kTracks,
      clock: () => DateTime.utc(2026, 1, 1, 12, 5, 5),
    );

    final report1 = await service.synchronize();
    expect(report1.hasError, isFalse);
    expect(report1.uploadedCount, 2);
    expect(report1.acceptedCount, 2);
    expect(report1.rejectedCount, 0);
    expect(await store.getPendingCount(), 0);
    expect(store.laps['lap-1']!.syncStatus, SyncStatus.synced);
    expect(store.laps['lap-2']!.syncStatus, SyncStatus.synced);
    expect((await store.getRemoteLeaderboard('trk-costa')).length, 2);
    expect(capturedUpdatedAfter.take(3), everyElement(isNull));

    // Segunda sincronización: no hay pendientes y envía el server_time previo como updated_after
    final report2 = await service.synchronize();
    expect(report2.hasError, isFalse);
    expect(report2.uploadedCount, 0);
    expect(capturedUpdatedAfter[3], '2026-01-01T12:05:00Z');
    // changed=false preserva las filas locales ya guardadas
    expect((await store.getRemoteLeaderboard('trk-costa')).length, 2);
  });

  test('partial rejection marks accepted/duplicate as synced and rejected with reason', () async {
    final store = InMemoryRaceStore();
    await store.insertLap(_makeLap('lap-ok', 'drv-01', 'trk-andes', 68000));
    await store.insertLap(_makeLap('lap-dup', 'drv-02', 'trk-andes', 69000));
    await store.insertLap(_makeLap('lap-fast', 'drv-03', 'trk-andes', 35000));

    final client = MockClient((request) async {
      if (request.url.path == '/sync/batch') {
        return http.Response(
          jsonEncode({
            'results': [
              {'id': 'lap-ok', 'status': 'accepted'},
              {'id': 'lap-dup', 'status': 'duplicate'},
              {'id': 'lap-fast', 'status': 'rejected', 'reason': 'lap_too_fast'},
            ],
          }),
          200,
        );
      }
      final trackId = request.url.queryParameters['track_id']!;
      return http.Response(
        jsonEncode({
          'track_id': trackId,
          'changed': false,
          'server_time': '2026-01-01T12:10:00Z',
          'entries': [],
        }),
        200,
      );
    });

    final service = SyncService(
      store: store,
      apiClient: HttpRaceApiClient(baseUrl: 'http://localhost:8080', client: client),
    );
    final report = await service.synchronize();

    expect(report.hasError, isFalse);
    expect(report.acceptedCount, 2);
    expect(report.rejectedCount, 1);
    expect(store.laps['lap-ok']!.syncStatus, SyncStatus.synced);
    expect(store.laps['lap-dup']!.syncStatus, SyncStatus.synced);
    expect(store.laps['lap-fast']!.syncStatus, SyncStatus.rejected);
    expect(store.laps['lap-fast']!.rejectionReason, 'lap_too_fast');
    expect(await store.getPendingCount(), 0);
  });

  test('network failure preserves pending laps and retry sends same UUIDs cleanly', () async {
    final store = InMemoryRaceStore();
    await store.insertLap(_makeLap('uuid-fixed-1', 'drv-04', 'trk-puerto', 74000));
    await store.insertLap(_makeLap('uuid-fixed-2', 'drv-05', 'trk-puerto', 75000));

    var failNetwork = true;
    final sentBatches = <List<String>>[];

    final client = MockClient((request) async {
      if (failNetwork) {
        throw http.ClientException('Network is unreachable');
      }
      if (request.url.path == '/sync/batch') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final ids = (body['laps'] as List<dynamic>)
            .map((e) => (e as Map<String, dynamic>)['id'] as String)
            .toList();
        sentBatches.add(ids);
        return http.Response(
          jsonEncode({
            'results': ids.map((id) => {'id': id, 'status': 'accepted'}).toList(),
          }),
          200,
        );
      }
      final trackId = request.url.queryParameters['track_id']!;
      return http.Response(
        jsonEncode({
          'track_id': trackId,
          'changed': false,
          'server_time': '2026-01-01T12:15:00Z',
          'entries': [],
        }),
        200,
      );
    });

    final service = SyncService(
      store: store,
      apiClient: HttpRaceApiClient(baseUrl: 'http://localhost:8080', client: client),
    );

    final failed = await service.synchronize();
    expect(failed.hasError, isTrue);
    expect(failed.errorMessage, contains('Sin conexión'));
    expect(await store.getPendingCount(), 2);

    // Recupera conexión y reintenta con los mismos UUIDs
    failNetwork = false;
    final retried = await service.synchronize();
    expect(retried.hasError, isFalse);
    expect(retried.acceptedCount, 2);
    expect(await store.getPendingCount(), 0);
    expect(sentBatches.single, ['uuid-fixed-1', 'uuid-fixed-2']);
  });

  test('sync splits more than 500 pending laps into chunks of max 500', () async {
    final store = InMemoryRaceStore();
    for (var i = 0; i < 520; i++) {
      await store.insertLap(_makeLap('lap-$i', 'drv-01', 'trk-costa', 65000 + i));
    }

    final chunkSizes = <int>[];
    final client = MockClient((request) async {
      if (request.url.path == '/sync/batch') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final laps = body['laps'] as List<dynamic>;
        chunkSizes.add(laps.length);
        return http.Response(
          jsonEncode({
            'results': laps
                .map((e) => {'id': (e as Map<String, dynamic>)['id'], 'status': 'accepted'})
                .toList(),
          }),
          200,
        );
      }
      final trackId = request.url.queryParameters['track_id']!;
      return http.Response(
        jsonEncode({
          'track_id': trackId,
          'changed': false,
          'server_time': '2026-01-01T12:20:00Z',
          'entries': [],
        }),
        200,
      );
    });

    final service = SyncService(
      store: store,
      apiClient: HttpRaceApiClient(baseUrl: 'http://localhost:8080', client: client),
    );
    final report = await service.synchronize();

    expect(report.hasError, isFalse);
    expect(chunkSizes, [500, 20]);
    expect(report.acceptedCount, 520);
    expect(await store.getPendingCount(), 0);
  });

  test('mergeLeaderboard combines remote and pending laps with provisional badge and F1 points', () {
    final remote = List<RemoteLeaderboardEntry>.generate(
      10,
      (i) => RemoteLeaderboardEntry(
        position: i + 1,
        driverId: 'drv-${(i + 1).toString().padLeft(2, '0')}',
        bestLapMs: 65000 + i * 500,
        points: kF1Points[i],
      ),
    );

    final pending = [
      // drv-11 marca mejor tiempo local y entra provisionalmente en P1
      _makeLap('p-1', 'drv-11', 'trk-costa', 61000),
      // drv-02 mejora su propio tiempo remoto
      _makeLap('p-2', 'drv-02', 'trk-costa', 62000),
    ];

    final merged = mergeLeaderboard(
      remoteEntries: remote,
      pendingForTrack: pending,
    );

    expect(merged.length, 11);
    expect(merged[0].driverId, 'drv-11');
    expect(merged[0].position, 1);
    expect(merged[0].points, 25);
    expect(merged[0].isProvisional, isTrue);

    expect(merged[1].driverId, 'drv-02');
    expect(merged[1].position, 2);
    expect(merged[1].points, 18);
    expect(merged[1].isProvisional, isTrue);

    expect(merged[2].driverId, 'drv-01');
    expect(merged[2].isProvisional, isFalse);

    // El 11.º recibe 0 puntos
    expect(merged[10].position, 11);
    expect(merged[10].points, 0);
  });
}
