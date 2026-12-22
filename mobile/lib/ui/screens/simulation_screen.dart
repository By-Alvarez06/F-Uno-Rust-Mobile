import 'package:material_ui/material_ui.dart';

import '../../data/catalog.dart';
import '../../data/models.dart';
import '../../logic/race_controller.dart';
import '../widgets/car_viewer_card.dart';

class SimulationScreen extends StatelessWidget {
  const SimulationScreen({super.key, required this.controller});

  final RaceController controller;

  @override
  Widget build(BuildContext context) {
    final selectedTrack = trackById(controller.selectedTrackId);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        CarViewerCard(isSimulating: controller.isSimulating),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue: controller.selectedDriverId,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Piloto',
                  border: OutlineInputBorder(),
                ),
                items: kDrivers
                    .map(
                      (d) => DropdownMenuItem(
                        value: d.id,
                        child: Text(
                          '${d.name} (${d.team})',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    )
                    .toList(),
                onChanged: controller.isSimulating
                    ? null
                    : (value) {
                        if (value != null) controller.selectDriver(value);
                      },
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          initialValue: controller.selectedTrackId,
          isExpanded: true,
          decoration: const InputDecoration(
            labelText: 'Circuito',
            border: OutlineInputBorder(),
          ),
          items: kTracks
              .map(
                (t) => DropdownMenuItem(
                  value: t.id,
                  child: Text(
                    '${t.name} · ${t.lengthMeters} m',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              )
              .toList(),
          onChanged: controller.isSimulating
              ? null
              : (value) {
                  if (value != null) controller.selectTrack(value);
                },
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 20),
          decoration: BoxDecoration(
            color: const Color(0xFF151B26),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFF283244)),
          ),
          child: Column(
            children: [
              Text(
                selectedTrack?.name ?? '',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Colors.white70,
                      letterSpacing: 0.6,
                    ),
              ),
              const SizedBox(height: 6),
              Text(
                formatLapMs(controller.simulatedElapsedMs),
                style: const TextStyle(
                  fontSize: 38,
                  fontWeight: FontWeight.w800,
                  fontFeatures: [FontFeature.tabularFigures()],
                  letterSpacing: 1.5,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                controller.isSimulating
                    ? 'Vuelta rápida en curso (~8 s acelerados)...'
                    : 'Pendientes de sincronizar: ${controller.pendingCount}',
                style: TextStyle(
                  fontSize: 12,
                  color: controller.isSimulating
                      ? const Color(0xFFFF8A80)
                      : Colors.white60,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        FilledButton.icon(
          onPressed:
              controller.isSimulating ? null : controller.startSimulatedLap,
          style: FilledButton.styleFrom(
            padding: const EdgeInsets.symmetric(vertical: 16),
            backgroundColor: const Color(0xFFD32F2F),
          ),
          icon: Icon(
            controller.isSimulating ? Icons.timer : Icons.flag_rounded,
          ),
          label: Text(
            controller.isSimulating
                ? 'Registrando vuelta...'
                : 'Iniciar / Registrar vuelta',
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
        ),
        if (controller.syncFeedback != null) ...[
          const SizedBox(height: 12),
          _StatusBanner(
            message: controller.syncFeedback!,
            isError: false,
          ),
        ],
        const SizedBox(height: 20),
        Text(
          'Últimas vueltas en este circuito (SQLite local)',
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
        ),
        const SizedBox(height: 8),
        if (controller.recentLaps.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'Aún no hay vueltas registradas en este circuito.',
                style: TextStyle(color: Colors.white60),
              ),
            ),
          )
        else
          ...controller.recentLaps.take(10).map((lap) => _LapTile(lap: lap)),
      ],
    );
  }
}

class _LapTile extends StatelessWidget {
  const _LapTile({required this.lap});

  final LocalLap lap;

  @override
  Widget build(BuildContext context) {
    final driver = driverById(lap.driverId);
    final (label, color) = switch (lap.syncStatus) {
      SyncStatus.pending => ('pending', const Color(0xFFEF6C00)),
      SyncStatus.synced => ('synced', const Color(0xFF2E7D32)),
      SyncStatus.rejected => ('rejected', const Color(0xFFC62828)),
    };

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: Color(driver?.colorHex ?? 0xFF455A64),
          child: Text(
            lap.driverId.replaceFirst('drv-', ''),
            style: const TextStyle(fontSize: 12, color: Colors.white),
          ),
        ),
        title: Text(
          '${driver?.name ?? lap.driverId} · ${formatLapMs(lap.lapMs)}',
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: lap.rejectionReason != null
            ? Text(
                'Motivo: ${lap.rejectionReason}',
                style: const TextStyle(color: Color(0xFFFF8A80)),
              )
            : Text(
                '${lap.lapMs} ms · ${lap.id.substring(0, 8)}',
                style: const TextStyle(color: Colors.white54, fontSize: 12),
              ),
        trailing: Chip(
          label: Text(
            label,
            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
          ),
          backgroundColor: color.withValues(alpha: 0.25),
          side: BorderSide(color: color),
          padding: EdgeInsets.zero,
        ),
      ),
    );
  }
}

class _StatusBanner extends StatelessWidget {
  const _StatusBanner({required this.message, required this.isError});

  final String message;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final bg = isError ? const Color(0xFF3E1818) : const Color(0xFF153120);
    final border = isError ? const Color(0xFFC62828) : const Color(0xFF2E7D32);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: border),
      ),
      child: Text(message),
    );
  }
}
