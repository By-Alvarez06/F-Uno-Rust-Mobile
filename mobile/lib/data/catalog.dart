import 'models.dart';

/// Catálogo fijo de 12 pilotos y 3 circuitos ficticios.
///
/// Debe coincidir exactamente con la migración SQL del backend para que el móvil
/// pueda operar 100% offline y sincronizar después sin mapeos adicionales.
const List<Driver> kDrivers = [
  Driver(id: 'drv-01', name: 'Mateo Solís', team: 'Scuderia Valiente', colorHex: 0xFFD32F2F),
  Driver(id: 'drv-02', name: 'Lucía Navarro', team: 'Scuderia Valiente', colorHex: 0xFFD32F2F),
  Driver(id: 'drv-03', name: 'Kenji Takahashi', team: 'Apex Pacífico', colorHex: 0xFF1565C0),
  Driver(id: 'drv-04', name: 'Elena Novak', team: 'Apex Pacífico', colorHex: 0xFF1565C0),
  Driver(id: 'drv-05', name: 'Liam Gallagher', team: 'Vortex Racing', colorHex: 0xFF00838F),
  Driver(id: 'drv-06', name: 'Sofía Mendoza', team: 'Vortex Racing', colorHex: 0xFF00838F),
  Driver(id: 'drv-07', name: 'Niels Lindholm', team: 'Nordic Aero', colorHex: 0xFF2E7D32),
  Driver(id: 'drv-08', name: 'Camila Rojas', team: 'Nordic Aero', colorHex: 0xFF2E7D32),
  Driver(id: 'drv-09', name: 'Tomasz Kowalski', team: 'Solstice GP', colorHex: 0xFFEF6C00),
  Driver(id: 'drv-10', name: 'Amina Haddad', team: 'Solstice GP', colorHex: 0xFFEF6C00),
  Driver(id: 'drv-11', name: 'Diego Paredes', team: 'Cinder Motorsport', colorHex: 0xFF6A1B9A),
  Driver(id: 'drv-12', name: 'Clara Beaumont', team: 'Cinder Motorsport', colorHex: 0xFF6A1B9A),
];

const List<Track> kTracks = [
  Track(
    id: 'trk-costa',
    name: 'Circuito de la Costa',
    country: 'Costa Dorada',
    lengthMeters: 5420,
  ),
  Track(
    id: 'trk-andes',
    name: 'Autódromo de los Andes',
    country: 'Valle Alto',
    lengthMeters: 4890,
  ),
  Track(
    id: 'trk-puerto',
    name: 'Trazado del Puerto',
    country: 'Bahía Norte',
    lengthMeters: 5180,
  ),
];

Driver? driverById(String id) {
  for (final driver in kDrivers) {
    if (driver.id == id) return driver;
  }
  return null;
}

Track? trackById(String id) {
  for (final track in kTracks) {
    if (track.id == id) return track;
  }
  return null;
}

String formatLapMs(int ms) {
  final minutes = ms ~/ 60000;
  final seconds = (ms % 60000) ~/ 1000;
  final millis = ms % 1000;
  final secStr = seconds.toString().padLeft(2, '0');
  final msStr = millis.toString().padLeft(3, '0');
  return '$minutes:$secStr.$msStr';
}
