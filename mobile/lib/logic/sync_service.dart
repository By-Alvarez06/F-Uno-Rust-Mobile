import '../data/catalog.dart';
import '../data/local_race_store.dart';
import '../data/models.dart';
import '../data/race_api_client.dart';

class SyncReport {
  const SyncReport({
    required this.uploadedCount,
    required this.acceptedCount,
    required this.rejectedCount,
    required this.tracksUpdated,
    this.errorMessage,
  });

  final int uploadedCount;
  final int acceptedCount;
  final int rejectedCount;
  final int tracksUpdated;
  final String? errorMessage;

  bool get hasError => errorMessage != null;
}

/// Orquesta la sincronización manual en 4 pasos: subida por lotes de hasta 500,
/// actualización de estados locales y descarga incremental de leaderboards.
class SyncService {
  SyncService({
    required this.store,
    required this.apiClient,
    this.tracks = kTracks,
    DateTime Function()? clock,
  }) : _clock = clock ?? (() => DateTime.now().toUtc());

  static const int maxBatchSize = 500;

  final LocalRaceStore store;
  final RaceApiClient apiClient;
  final List<Track> tracks;
  final DateTime Function() _clock;

  Future<SyncReport> synchronize() async {
    var uploadedCount = 0;
    var acceptedCount = 0;
    var rejectedCount = 0;
    var tracksUpdated = 0;

    try {
      final pending = await store.getPendingLaps();
      for (var i = 0; i < pending.length; i += maxBatchSize) {
        final end = (i + maxBatchSize < pending.length)
            ? i + maxBatchSize
            : pending.length;
        final chunk = pending.sublist(i, end);
        final results = await apiClient.syncBatch(chunk);

        final updates = <String, LapStatusUpdate>{};
        for (final item in results) {
          if (item.status == 'accepted' || item.status == 'duplicate') {
            updates[item.id] = const LapStatusUpdate(status: SyncStatus.synced);
            acceptedCount += 1;
          } else {
            updates[item.id] = LapStatusUpdate(
              status: SyncStatus.rejected,
              rejectionReason: item.reason ?? 'rejected',
            );
            rejectedCount += 1;
          }
        }
        // Persistimos cada lote inmediatamente para no perder avance si falla el siguiente.
        await store.updateLapStatuses(updates);
        uploadedCount += chunk.length;
      }

      for (final track in tracks) {
        final syncState = await store.getTrackSyncState(track.id);
        final response = await apiClient.fetchLeaderboard(
          track.id,
          updatedAfter: syncState.serverTime,
        );
        await store.saveLeaderboardAndCursor(
          trackId: track.id,
          changed: response.changed,
          serverTime: response.serverTime,
          entries: response.entries,
          syncedAt: _clock(),
        );
        if (response.changed) {
          tracksUpdated += 1;
        }
      }

      return SyncReport(
        uploadedCount: uploadedCount,
        acceptedCount: acceptedCount,
        rejectedCount: rejectedCount,
        tracksUpdated: tracksUpdated,
      );
    } on ApiClientException catch (e) {
      return SyncReport(
        uploadedCount: uploadedCount,
        acceptedCount: acceptedCount,
        rejectedCount: rejectedCount,
        tracksUpdated: tracksUpdated,
        errorMessage: e.message,
      );
    } catch (e) {
      return SyncReport(
        uploadedCount: uploadedCount,
        acceptedCount: acceptedCount,
        rejectedCount: rejectedCount,
        tracksUpdated: tracksUpdated,
        errorMessage: 'Error inesperado al sincronizar: $e',
      );
    }
  }
}
