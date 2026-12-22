import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:model_viewer_plus/model_viewer_plus.dart';

/// Visor 3D del monoplaza incluido como asset local (`assets/models/car.glb`)
/// con degradación elegante a una imagen fija si el modelo falta o no puede cargar.
class CarViewerCard extends StatefulWidget {
  const CarViewerCard({
    super.key,
    required this.isSimulating,
    this.modelAssetPath = 'assets/models/car.glb',
    this.fallbackImagePath = 'assets/images/car_fallback.png',
  });

  final bool isSimulating;
  final String modelAssetPath;
  final String fallbackImagePath;

  @override
  State<CarViewerCard> createState() => _CarViewerCardState();
}

class _CarViewerCardState extends State<CarViewerCard> {
  late final Future<bool> _modelAvailableFuture;

  @override
  void initState() {
    super.initState();
    _modelAvailableFuture = _checkModelAsset();
  }

  Future<bool> _checkModelAsset() async {
    try {
      final data = await rootBundle.load(widget.modelAssetPath);
      return data.lengthInBytes > 0;
    } catch (_) {
      return false;
    }
  }

  bool get _supportsInteractiveViewer {
    if (kIsWeb) return true;
    return defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS;
  }

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: Container(
        height: 230,
        width: double.infinity,
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF141923), Color(0xFF0A0D12)],
          ),
          border: Border.all(color: const Color(0xFF262E3D)),
          borderRadius: BorderRadius.circular(16),
        ),
        child: FutureBuilder<bool>(
          future: _modelAvailableFuture,
          builder: (context, snapshot) {
            final hasModel = snapshot.data == true;
            if (hasModel && _supportsInteractiveViewer) {
              return Stack(
                fit: StackFit.expand,
                children: [
                  ModelViewer(
                    src: widget.modelAssetPath,
                    alt: 'Monoplaza de Fórmula Uno 3D',
                    ar: false,
                    autoRotate: true,
                    autoRotateDelay: 0,
                    rotationPerSecond: widget.isSimulating ? '90deg' : '18deg',
                    cameraControls: true,
                    disableZoom: false,
                    backgroundColor: const Color(0xFF0E131B),
                  ),
                  Positioned(
                    top: 10,
                    right: 10,
                    child: _ViewerBadge(
                      label: widget.isSimulating ? 'EN PISTA 3D' : '3D OFFLINE',
                      color: widget.isSimulating
                          ? const Color(0xFFD32F2F)
                          : const Color(0xFF1E293B),
                    ),
                  ),
                ],
              );
            }
            return _FallbackCarImage(
              imagePath: widget.fallbackImagePath,
              isSimulating: widget.isSimulating,
            );
          },
        ),
      ),
    );
  }
}

class _FallbackCarImage extends StatelessWidget {
  const _FallbackCarImage({
    required this.imagePath,
    required this.isSimulating,
  });

  final String imagePath;
  final bool isSimulating;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        Image.asset(
          imagePath,
          fit: BoxFit.cover,
          errorBuilder: (context, error, stackTrace) {
            return const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.directions_car_filled, size: 56, color: Colors.redAccent),
                  SizedBox(height: 8),
                  Text('Vista previa F1 no disponible'),
                ],
              ),
            );
          },
        ),
        Positioned(
          top: 10,
          right: 10,
          child: _ViewerBadge(
            label: isSimulating ? 'SIMULANDO' : 'IMAGEN FIJA',
            color: isSimulating
                ? const Color(0xFFD32F2F)
                : const Color(0xFF1E293B),
          ),
        ),
      ],
    );
  }
}

class _ViewerBadge extends StatelessWidget {
  const _ViewerBadge({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.8,
        ),
      ),
    );
  }
}
