import 'package:material_ui/material_ui.dart';

import 'core/config.dart';
import 'data/secure_store.dart';
import 'features/login/login_screen.dart';
import 'features/tracking/tracking_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const GpsApp());
}

class GpsApp extends StatelessWidget {
  const GpsApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Cliente GPS',
      theme: ThemeData(
        colorSchemeSeed: Colors.indigo,
        useMaterial3: true,
      ),
      home: const _Puerta(),
    );
  }
}

/// Restaura el access/refresh token del Keystore/Keychain al abrir la app.
class _Puerta extends StatefulWidget {
  const _Puerta();

  @override
  State<_Puerta> createState() => _PuertaState();
}

class _PuertaState extends State<_Puerta> {
  SesionGuardada? _sesion;
  bool _cargando = true;

  @override
  void initState() {
    super.initState();
    _restaurar();
  }

  Future<void> _restaurar() async {
    final sesion = await const SecureStore().leer();
    if (!mounted) return;
    setState(() {
      _sesion = sesion;
      _cargando = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_cargando) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    final sesion = _sesion;
    if (sesion != null) {
      return TrackingScreen(
        config: AppConfig.fromEnvironment(),
        sesion: sesion,
      );
    }
    return const LoginScreen();
  }
}
