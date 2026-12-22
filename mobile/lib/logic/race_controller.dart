import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../data/catalog.dart';
import '../data/local_race_store.dart';
import '../data/models.dart';
import 'leaderboard_merger.dart';
import 'sync_service.dart';

/// Controlador de estado de la app: la UI observa sus propiedades y nunca ejecuta
/// SQL ni peticiones HTTP directamente.
class RaceController extends ChangeNotifier {
  RaceController({
    required this.store,
    required this.syncService,
    Random? random,
    Uuid? uuid,
  })  : _random = random ?? Random(),
        _uuid = uuid ?? const Uuid();

  static const int simulationDurationMs = 8000;
  static const int minSimulatedLapMs = 60000;
  static const int maxSimulatedLapMs = 95000;

  final LocalRaceStore store;
  final SyncService syncService;
  final Random _random;
  final Uuid _uuid;

  String selectedDriverId = kDrivers.first.id;
  String selectedTrackId = kTracks.first.id;

  bool isSimulating = false;
  int simulatedElapsedMs = 0;
  int _targetLapMs = 0;
  Timer? _simTimer;

  bool isSyncing = false;
  String? syncFeedback;
  String? syncError;

  int pendingCount = 0;
  DateTime? lastSyncedAt;
  List<CombinedLeaderboardRow> leaderboardRows = const [];
  List<LocalLap> recentLaps = const [];

  Future<void> initialize() async {
    await refreshFromLocal();
  }

  void selectDriver(String driverId) {
    if (isSimulating) return;
    selectedDriverId = driverId;
    notifyListeners();
  }

  Future<void> selectTrack(String trackId) async {
    if (isSimulating) return;
    selectedTrackId = trackId;
    await refreshFromLocal();
  }

  /// Lee siempre desde SQLite local para que el arranque y el cambio de circuito
  /// funcionen instantáneamente incluso en modo avión.
  Future<void> refreshFromLocal() async {
    final allTrackLaps = await store.getAllLapsForTrack(selectedTrackId);
    final remoteEntries = await store.getRemoteLeaderboard(selectedTrackId);
    final pendingTotal = await store.getPendingCount();
    final latestSync = await store.getLatestSyncTime();

    final pendingForTrack = allTrackLaps
        .where((l) => l.syncStatus == SyncStatus.pending)
        .toList();

    recentLaps = allTrackLaps;
    pendingCount = pendingTotal;
    lastSyncedAt = latestSync;
    leaderboardRows = mergeLeaderboard(
      remoteEntries: remoteEntries,
      pendingForTrack: pendingForTrack,
    );
    notifyListeners();
  }

  /// Inicia una vuelta simulada de ~8 segundos con cronómetro acelerado y la guarda
  /// en SQLite al finalizar en estado `pending`.
  void startSimulatedLap() {
    if (isSimulating) return;
    _simTimer?.cancel();

    isSimulating = true;
    simulatedElapsedMs = 0;
    _targetLapMs =
        minSimulatedLapMs + _random.nextInt(maxSimulatedLapMs - minSimulatedLapMs + 1);
    syncFeedback = null;
    syncError = null;
    notifyListeners();

    final stopwatch = Stopwatch()..start();
    _simTimer = Timer.periodic(const Duration(milliseconds: 50), (timer) async {
      final wallMs = stopwatch.elapsedMilliseconds;
      final progress = (wallMs / simulationDurationMs).clamp(0.0, 1.0);
      simulatedElapsedMs = (_targetLapMs * progress).round();
      notifyListeners();

      if (progress >= 1.0) {
        timer.cancel();
        stopwatch.stop();
        await _finishSimulatedLap();
      }
    });
  }

  Future<void> _finishSimulatedLap() async {
    final lap = LocalLap(
      id: _uuid.v4(),
      driverId: selectedDriverId,
      trackId: selectedTrackId,
      lapMs: _targetLapMs,
      recordedAt: DateTime.now().toUtc(),
      syncStatus: SyncStatus.pending,
    );
    await store.insertLap(lap);
    isSimulating = false;
    simulatedElapsedMs = _targetLapMs;
    syncFeedback =
        'Vuelta guardada offline (${formatLapMs(_targetLapMs)}) como pendiente.';
    await refreshFromLocal();
  }

  Future<void> synchronize() async {
    if (isSyncing) return;
    isSyncing = true;
    syncFeedback = null;
    syncError = null;
    notifyListeners();

    final report = await syncService.synchronize();
    await refreshFromLocal();

    isSyncing = false;
    if (report.hasError) {
      syncError = report.errorMessage;
    } else {
      syncFeedback =
          'Sincronizado: ${report.acceptedCount} aceptadas/duplicadas, '
          '${report.rejectedCount} rechazadas.';
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _simTimer?.cancel();
    super.dispose();
  }
}
