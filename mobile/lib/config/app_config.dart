/// Configuración centralizada de red para la app móvil.
///
/// La URL por defecto apunta al emulador Android (`10.0.2.2`), pero puede
/// sobrescribirse en compilación con `--dart-define=API_URL=http://...`.
const String kDefaultApiUrl = 'http://10.0.2.2:8080';

String getApiBaseUrl() {
  return const String.fromEnvironment('API_URL', defaultValue: kDefaultApiUrl);
}
