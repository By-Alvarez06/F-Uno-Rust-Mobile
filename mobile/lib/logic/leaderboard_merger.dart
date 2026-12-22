import '../data/models.dart';

const List<int> kF1Points = [25, 18, 15, 12, 10, 8, 6, 4, 2, 1];

int pointsForPosition(int position) {
  if (position <= 0 || position > kF1Points.length) return 0;
  return kF1Points[position - 1];
}

class _MergedCandidate {
  _MergedCandidate({
    required this.driverId,
    required this.bestLapMs,
    required this.isProvisional,
    this.tieBreakerTime,
  });

  final String driverId;
  final int bestLapMs;
  final bool isProvisional;
  final DateTime? tieBreakerTime;
}

/// Combina el último leaderboard descargado del servidor con las vueltas locales pendientes.
///
/// Vive en `logic/` para garantizar que el leaderboard offline muestre al instante las
/// vueltas recién registradas como provisionales sin depender de una llamada HTTP.
List<CombinedLeaderboardRow> mergeLeaderboard({
  required List<RemoteLeaderboardEntry> remoteEntries,
  required List<LocalLap> pendingForTrack,
}) {
  final bestByDriver = <String, _MergedCandidate>{};

  for (final remote in remoteEntries) {
    bestByDriver[remote.driverId] = _MergedCandidate(
      driverId: remote.driverId,
      bestLapMs: remote.bestLapMs,
      isProvisional: false,
    );
  }

  for (final lap in pendingForTrack) {
    if (lap.syncStatus != SyncStatus.pending) continue;
    final current = bestByDriver[lap.driverId];
    if (current == null || lap.lapMs < current.bestLapMs) {
      bestByDriver[lap.driverId] = _MergedCandidate(
        driverId: lap.driverId,
        bestLapMs: lap.lapMs,
        isProvisional: true,
        tieBreakerTime: lap.recordedAt,
      );
    }
  }

  final sorted = bestByDriver.values.toList()
    ..sort((a, b) {
      final byLap = a.bestLapMs.compareTo(b.bestLapMs);
      if (byLap != 0) return byLap;
      if (a.isProvisional != b.isProvisional) {
        return a.isProvisional ? 1 : -1;
      }
      if (a.tieBreakerTime != null && b.tieBreakerTime != null) {
        final byTime = a.tieBreakerTime!.compareTo(b.tieBreakerTime!);
        if (byTime != 0) return byTime;
      }
      return a.driverId.compareTo(b.driverId);
    });

  return List<CombinedLeaderboardRow>.generate(sorted.length, (index) {
    final pos = index + 1;
    final item = sorted[index];
    return CombinedLeaderboardRow(
      position: pos,
      driverId: item.driverId,
      bestLapMs: item.bestLapMs,
      points: pointsForPosition(pos),
      isProvisional: item.isProvisional,
    );
  });
}
