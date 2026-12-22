import 'package:material_ui/material_ui.dart';

import '../../config/app_config.dart';
import '../../data/catalog.dart';
import '../../logic/race_controller.dart';

class LeaderboardScreen extends StatelessWidget {
  const LeaderboardScreen({super.key, required this.controller});

  final RaceController controller;

  String _formatLastSync(DateTime? dt) {
    if (dt == null) return 'Nunca sincronizado';
    final local = dt.toLocal();
    final y = local.year.toString().padLeft(4, '0');
    final m = local.month.toString().padLeft(2, '0');
    final d = local.day.toString().padLeft(2, '0');
    final h = local.hour.toString().padLeft(2, '0');
    final min = local.minute.toString().padLeft(2, '0');
    final s = local.second.toString().padLeft(2, '0');
    return '$y-$m-$d $h:$min:$s';
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: kTracks.map((track) {
                    final selected = track.id == controller.selectedTrackId;
                    return Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(track.name),
                        selected: selected,
                        onSelected: controller.isSimulating
                            ? null
                            : (_) => controller.selectTrack(track.id),
                      ),
                    );
                  }).toList(),
                ),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFF151B26),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFF283244)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Última sync: ${_formatLastSync(controller.lastSyncedAt)}',
                            style: const TextStyle(fontSize: 12, color: Colors.white70),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Vueltas pendientes: ${controller.pendingCount}',
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'API: ${getApiBaseUrl()}',
                            style: const TextStyle(
                              fontSize: 11,
                              color: Colors.white54,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    FilledButton.icon(
                      onPressed:
                          controller.isSyncing ? null : controller.synchronize,
                      icon: controller.isSyncing
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.sync),
                      label: Text(
                        controller.isSyncing ? 'Sincronizando...' : 'Sincronizar',
                      ),
                    ),
                  ],
                ),
              ),
              if (controller.syncError != null) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFF3E1818),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFC62828)),
                  ),
                  child: Text(
                    '${controller.syncError!} Tus vueltas siguen guardadas como pendientes.',
                    style: const TextStyle(color: Color(0xFFFFCDD2)),
                  ),
                ),
              ] else if (controller.syncFeedback != null) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFF153120),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFF2E7D32)),
                  ),
                  child: Text(controller.syncFeedback!),
                ),
              ],
            ],
          ),
        ),
        Expanded(
          child: controller.leaderboardRows.isEmpty
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'Sin tiempos en este circuito todavía.\n'
                      'Registra una vuelta en Simulación o sincroniza.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white60),
                    ),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                  itemCount: controller.leaderboardRows.length,
                  itemBuilder: (context, index) {
                    final row = controller.leaderboardRows[index];
                    final driver = driverById(row.driverId);
                    return Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        leading: CircleAvatar(
                          backgroundColor: Color(driver?.colorHex ?? 0xFF455A64),
                          child: Text(
                            'P${row.position}',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                        ),
                        title: Row(
                          children: [
                            Expanded(
                              child: Text(
                                driver?.name ?? row.driverId,
                                style: const TextStyle(fontWeight: FontWeight.w700),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (row.isProvisional)
                              Container(
                                margin: const EdgeInsets.only(left: 6),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFEF6C00).withValues(alpha: 0.25),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: const Color(0xFFEF6C00)),
                                ),
                                child: const Text(
                                  'Provisional',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFFFFB74D),
                                  ),
                                ),
                              ),
                          ],
                        ),
                        subtitle: Text(
                          '${driver?.team ?? ''} · ${formatLapMs(row.bestLapMs)}',
                        ),
                        trailing: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              '${row.points} pts',
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 15,
                              ),
                            ),
                            Text(
                              '${row.bestLapMs} ms',
                              style: const TextStyle(
                                fontSize: 11,
                                color: Colors.white54,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
