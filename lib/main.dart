import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

void main() => runApp(const CuponOnceApp());

class _KeystoreCredential {
  final String ciphertext;
  final String iv;
  final String hash;

  const _KeystoreCredential({
    required this.ciphertext,
    required this.iv,
    required this.hash,
  });

  factory _KeystoreCredential.fromStorage(String value) {
    try {
      final decoded = jsonDecode(value);
      if (decoded is! Map) {
        throw const FormatException();
      }
      final ciphertext = decoded['ciphertext'];
      final iv = decoded['iv'];
      final hash = decoded['hash'];
      if (ciphertext is! String || iv is! String || hash is! String) {
        throw const FormatException();
      }
      if (ciphertext.isEmpty ||
          base64Decode(iv).length != 12 ||
          base64Decode(hash).length != 32 ||
          base64Decode(ciphertext).isEmpty) {
        throw const FormatException();
      }
      return _KeystoreCredential(ciphertext: ciphertext, iv: iv, hash: hash);
    } on FormatException {
      throw const FormatException('Credencial de Keystore no válida.');
    }
  }

  Map<String, dynamic> toMap() => {
    'ciphertext': ciphertext,
    'iv': iv,
    'hash': hash,
  };

  String toStorage() => jsonEncode(toMap());
}

class CuponOnceApp extends StatelessWidget {
  const CuponOnceApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Cupón ONCE',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF1B5E20),
          primary: const Color(0xFF1B5E20),
          secondary: const Color(0xFFFFB300),
        ),
        useMaterial3: true,
      ),
      home: const PresentacionScreen(),
    );
  }
}

class PresentacionScreen extends StatefulWidget {
  const PresentacionScreen({super.key});

  @override
  State<PresentacionScreen> createState() => _PresentacionScreenState();
}

class _PresentacionScreenState extends State<PresentacionScreen> {
  @override
  void initState() {
    super.initState();
    Future<void>.delayed(const Duration(seconds: 2), () {
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(builder: (_) => const HomeScreen()),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        width: double.infinity,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF2E7D32), Color(0xFF0D3B20)],
          ),
        ),
        child: SafeArea(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(32),
                child: Image.asset(
                  'assets/app_icon.png',
                  width: 156,
                  height: 156,
                ),
              ),
              const SizedBox(height: 24),
              const Text(
                'ONCE',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 34,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 4,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Sorteos, estadísticas y tus combinaciones',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white70, fontSize: 16),
              ),
              const SizedBox(height: 28),
              const CircularProgressIndicator(
                color: Color(0xFFFFB300),
                strokeWidth: 3,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class Sorteo {
  final DateTime fecha;
  final String numero;
  final String tipo;
  final String serie;

  Sorteo(
    this.fecha,
    this.numero, {
    this.tipo = 'Cupón Diario',
    this.serie = '',
  });

  factory Sorteo.fromJson(Map<String, dynamic> json) {
    final serie = json['serie']?.toString() ?? '';
    return Sorteo(
      DateTime.parse(json['fecha']),
      json['numero'].toString().padLeft(5, '0'),
      tipo: json['tipo']?.toString() ?? 'Cupón Diario',
      serie: serie.isEmpty ? '' : serie.padLeft(3, '0'),
    );
  }
}

class CombinacionGuardada {
  final String numero;
  final DateTime? fechaGuardado;

  const CombinacionGuardada({required this.numero, this.fechaGuardado});

  factory CombinacionGuardada.fromStorage(String value) {
    if (RegExp(r'^\d{5}$').hasMatch(value)) {
      return CombinacionGuardada(numero: value);
    }
    try {
      final decoded = jsonDecode(value);
      if (decoded is! Map) {
        throw const FormatException();
      }
      final numero = decoded['numero'];
      final fecha = decoded['fechaGuardado'];
      if (numero is! String || !RegExp(r'^\d{5}$').hasMatch(numero)) {
        throw const FormatException();
      }
      DateTime? fechaGuardado;
      if (fecha != null) {
        if (fecha is! String) {
          throw const FormatException();
        }
        fechaGuardado = DateTime.tryParse(fecha);
        if (fechaGuardado == null) {
          throw const FormatException();
        }
      }
      return CombinacionGuardada(
        numero: numero,
        fechaGuardado: fechaGuardado,
      );
    } on FormatException {
      throw const FormatException(
        'Hay una combinación guardada con un formato no válido.',
      );
    }
  }

  Map<String, dynamic> toJson() => {
    'numero': numero,
    'fechaGuardado': fechaGuardado?.toIso8601String(),
  };

  String toStorage() => jsonEncode(toJson());
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  static const List<String> _urlsDatosNube = [
    'https://raw.githubusercontent.com/antoniomatasanz-cyber/Once-Simple-Azar/main/historial_once.json',
    'https://cdn.jsdelivr.net/gh/antoniomatasanz-cyber/Once-Simple-Azar@main/historial_once.json',
    'https://raw.githack.com/antoniomatasanz-cyber/Once-Simple-Azar/main/historial_once.json',
  ];
  static const String _pinCredentialKey = 'once_pin_credential';
  static const String _keystoreCredentialKey = 'once_keystore_credential';
  static const String _combinacionesKey = 'once_combinaciones_guardadas';
  static const MethodChannel _keystoreChannel = MethodChannel(
    'com.example.once_simple_azar/keystore',
  );
  static const int _maxCombinacionesGuardadas = 100;
  static const List<String> _nombresMeses = [
    'enero',
    'febrero',
    'marzo',
    'abril',
    'mayo',
    'junio',
    'julio',
    'agosto',
    'septiembre',
    'octubre',
    'noviembre',
    'diciembre',
  ];
  static const List<String> _tiposSorteo = [
    'Todos',
    'Cupón Diario',
    'Cuponazo',
    'Sueldazo Fin de Semana',
  ];

  List<int> digitos = List.filled(5, 0);
  List<bool> bloqueados = List.filled(5, false);
  bool _numeroGenerado = false;
  int diasFiltro = 7;
  int _paginaSeleccionada = 0;
  String _tipoFiltroHistorial = 'Todos';
  String _mesFiltroHistorial = 'todos';
  bool cargando = true;
  bool enLinea = false;
  bool _seguridadCargando = true;
  bool _necesitaCrearPin = false;
  bool _confirmandoPin = false;
  bool _procesandoPin = false;
  bool _desbloqueado = false;
  String? _pinSalt;
  String? _pinHash;
  String? _pinPendiente;
  String? _errorPin;
  String? _errorSeguridad;
  final TextEditingController _pinController = TextEditingController();
  _KeystoreCredential? _keystoreCredential;
  bool _biometriaDisponible = false;
  bool _autenticandoBiometria = false;
  bool _aplicacionEnSegundoPlano = false;
  List<CombinacionGuardada> combinacionesGuardadas = [];

  List<Sorteo> historial = [
    Sorteo(DateTime(2026, 12, 4), '42289', tipo: 'Cuponazo', serie: '128'),
    Sorteo(DateTime(2026, 12, 3), '37059', serie: '047'),
    Sorteo(
      DateTime(2026, 11, 29),
      '94343',
      tipo: 'Sueldazo Fin de Semana',
      serie: '050',
    ),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    cargarDatos();
    _cargarDatosLocales();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pinController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _aplicacionEnSegundoPlano = state == AppLifecycleState.paused;
    if (state == AppLifecycleState.resumed && !cargando) {
      cargarDatos();
    }
    if (state == AppLifecycleState.paused &&
        (_desbloqueado || _pinController.text.isNotEmpty || _confirmandoPin)) {
      Navigator.of(context).popUntil((route) => route.isFirst);
      setState(() {
        _desbloqueado = false;
        _numeroGenerado = false;
        digitos = List.filled(5, 0);
        bloqueados = List.filled(5, false);
        _pinController.clear();
        _errorPin = null;
        if (_necesitaCrearPin) {
          _confirmandoPin = false;
          _pinPendiente = null;
        }
      });
    }
  }

  Future<void> _cargarDatosLocales() async {
    try {
      final preferencias = await SharedPreferences.getInstance();
      final credencial = preferencias.getString(_pinCredentialKey);
      String? sal;
      String? hash;
      if (credencial != null) {
        final separador = credencial.indexOf(':');
        if (separador <= 0 || separador == credencial.length - 1) {
          throw const FormatException('El PIN guardado no es válido.');
        }
        sal = credencial.substring(0, separador);
        hash = credencial.substring(separador + 1);
        if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(hash)) {
          throw const FormatException('El PIN guardado no es válido.');
        }
      }
      final guardadasAlmacenadas =
          preferencias.getStringList(_combinacionesKey) ?? <String>[];
      final guardadas = guardadasAlmacenadas
          .map(CombinacionGuardada.fromStorage)
          .toList();

      _KeystoreCredential? keystoreCredential;
      try {
        final almacenada = preferencias.getString(_keystoreCredentialKey);
        if (almacenada != null) {
          keystoreCredential = _KeystoreCredential.fromStorage(almacenada);
        }
      } catch (_) {
        // Una credencial biométrica inválida no impide usar el PIN.
      }

      var biometriaDisponible = false;
      if (Platform.isAndroid) {
        try {
          biometriaDisponible =
              await _keystoreChannel.invokeMethod<bool>('isAvailable') == true;
        } catch (_) {
          biometriaDisponible = false;
        }
      }

      if (!mounted) return;
      setState(() {
        _pinSalt = sal;
        _pinHash = hash;
        _necesitaCrearPin = sal == null;
        _keystoreCredential = keystoreCredential;
        _biometriaDisponible = biometriaDisponible;
        combinacionesGuardadas = guardadas
            .take(_maxCombinacionesGuardadas)
            .toList();
        _seguridadCargando = false;
      });
      if (sal != null &&
          biometriaDisponible &&
          keystoreCredential != null &&
          !_aplicacionEnSegundoPlano) {
        await _autenticarConHuella();
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _errorSeguridad = 'No se pudieron cargar los datos locales: $error';
        _seguridadCargando = false;
      });
    }
  }

  String _hashPin(String pin, String sal) {
    return sha256.convert(utf8.encode('$sal:$pin')).toString();
  }

  String _crearSal() {
    final aleatorio = Random.secure();
    return base64UrlEncode(
      List<int>.generate(16, (_) => aleatorio.nextInt(256)),
    );
  }

  Future<void> _autenticarConHuella({bool soloConfigurar = false}) async {
    if (_autenticandoBiometria ||
        _necesitaCrearPin ||
        !_biometriaDisponible ||
        _aplicacionEnSegundoPlano ||
        !Platform.isAndroid ||
        (soloConfigurar && _keystoreCredential != null) ||
        (!soloConfigurar && (_desbloqueado || _keystoreCredential == null))) {
      return;
    }

    setState(() {
      _autenticandoBiometria = true;
      _errorPin = null;
    });

    try {
      final credencial = _keystoreCredential;
      final autenticado = credencial == null
          ? await _configurarKeystore()
          : await _desbloquearKeystore(credencial);
      if (!mounted || _aplicacionEnSegundoPlano) return;
      if (!autenticado) {
        if (credencial != null) {
          await _borrarCredencialKeystore();
          setState(() {
            _errorPin =
                'La credencial de huella no es válida. Configúrala de nuevo o introduce tu PIN.';
          });
        }
        return;
      }
      if (!soloConfigurar) {
        setState(() {
          _desbloqueado = true;
          _pinController.clear();
          _errorPin = null;
        });
      }
    } on PlatformException catch (error) {
      if (!mounted || _aplicacionEnSegundoPlano) return;
      if (soloConfigurar && _desbloqueado) {
        if (error.code == 'KEY_INVALIDATED' ||
            error.code == 'KEY_NOT_FOUND' ||
            error.code == 'CRYPTO_ERROR') {
          await _borrarCredencialKeystore();
        }
        return;
      }
      if (error.code == 'KEY_INVALIDATED' ||
          error.code == 'KEY_NOT_FOUND' ||
          error.code == 'CRYPTO_ERROR') {
        await _borrarCredencialKeystore();
        setState(() {
          _errorPin = 'Configura la huella de nuevo o introduce tu PIN.';
        });
      } else if (error.code == 'BIOMETRIC_LOCKOUT') {
        setState(() {
          _errorPin = 'Demasiados intentos. Espera o introduce tu PIN.';
        });
      } else if (error.code == 'BIOMETRIC_UNAVAILABLE') {
        setState(() {
          _biometriaDisponible = false;
          _errorPin = 'La huella no está disponible. Introduce tu PIN.';
        });
      } else if (error.code != 'AUTH_CANCELED') {
        setState(() {
          _errorPin = 'No se pudo verificar la huella. Introduce tu PIN.';
        });
      }
    } catch (_) {
      if (!mounted || _aplicacionEnSegundoPlano) return;
      if (!(soloConfigurar && _desbloqueado)) {
        setState(() {
          _errorPin = 'No se pudo verificar la huella. Introduce tu PIN.';
        });
      }
    } finally {
      if (mounted) {
        setState(() => _autenticandoBiometria = false);
      }
    }
  }

  Future<bool> _configurarKeystore() async {
    final random = Random.secure();
    final token = List<int>.generate(32, (_) => random.nextInt(256));
    try {
      final hash = base64Encode(sha256.convert(token).bytes);
      final resultado = await _keystoreChannel.invokeMethod<Map<dynamic, dynamic>>(
        'setup',
        {'plainText': base64Encode(token), 'expectedHash': hash},
      );
      final ciphertext = resultado?['ciphertext'];
      final iv = resultado?['iv'];
      if (ciphertext is! String || iv is! String) {
        throw StateError('Respuesta de Keystore no válida.');
      }
      final credencial = _KeystoreCredential(
        ciphertext: ciphertext,
        iv: iv,
        hash: hash,
      );
      final preferencias = await SharedPreferences.getInstance();
      if (!await preferencias.setString(
        _keystoreCredentialKey,
        credencial.toStorage(),
      )) {
        throw StateError('No se pudo guardar la configuración de huella.');
      }
      if (mounted) {
        setState(() => _keystoreCredential = credencial);
      }
      return true;
    } finally {
      token.fillRange(0, token.length, 0);
    }
  }

  Future<bool> _desbloquearKeystore(_KeystoreCredential credencial) async {
    final resultado = await _keystoreChannel.invokeMethod<bool>(
      'unlock',
      credencial.toMap(),
    );
    return resultado == true;
  }

  Future<void> _borrarCredencialKeystore() async {
    try {
      final preferencias = await SharedPreferences.getInstance();
      await preferencias.remove(_keystoreCredentialKey);
    } catch (_) {
      // El PIN sigue disponible aunque no se pueda borrar la credencial.
    }
    if (mounted) {
      setState(() => _keystoreCredential = null);
    }
  }

  Future<void> _procesarPin() async {
    if (_procesandoPin) return;
    final pin = _pinController.text;
    if (!RegExp(r'^\d{4}$').hasMatch(pin)) {
      setState(() => _errorPin = 'El PIN debe tener exactamente 4 cifras.');
      return;
    }

    setState(() {
      _procesandoPin = true;
      _errorPin = null;
    });

    try {
      if (_necesitaCrearPin) {
        if (!_confirmandoPin) {
          setState(() {
            _pinPendiente = pin;
            _confirmandoPin = true;
            _pinController.clear();
          });
          return;
        }
        if (pin != _pinPendiente) {
          setState(() {
            _pinPendiente = null;
            _confirmandoPin = false;
            _pinController.clear();
            _errorPin = 'Los PIN no coinciden. Inténtalo de nuevo.';
          });
          return;
        }

        final preferencias = await SharedPreferences.getInstance();
        if (!mounted ||
            _aplicacionEnSegundoPlano ||
            !_confirmandoPin ||
            _pinPendiente == null) {
          return;
        }
        final sal = _crearSal();
        final hash = _hashPin(pin, sal);
        if (!await preferencias.setString(_pinCredentialKey, '$sal:$hash')) {
          throw StateError('No se pudo guardar el PIN en este dispositivo.');
        }
        if (!mounted || _aplicacionEnSegundoPlano || !_confirmandoPin) return;
        setState(() {
          _pinSalt = sal;
          _pinHash = hash;
          _necesitaCrearPin = false;
          _confirmandoPin = false;
          _pinPendiente = null;
          _desbloqueado = true;
          _pinController.clear();
        });
        if (_biometriaDisponible && Platform.isAndroid) {
          unawaited(_autenticarConHuella(soloConfigurar: true));
        }
      } else if (_pinSalt != null &&
          _pinHash != null &&
          _hashPin(pin, _pinSalt!) == _pinHash) {
        setState(() {
          _desbloqueado = true;
          _pinController.clear();
        });
        if (_biometriaDisponible &&
            Platform.isAndroid &&
            _keystoreCredential == null) {
          unawaited(_autenticarConHuella(soloConfigurar: true));
        }
      } else {
        setState(() {
          _pinController.clear();
          _errorPin = 'PIN incorrecto.';
        });
      }
    } catch (error) {
      if (!mounted || _aplicacionEnSegundoPlano) return;
      setState(() => _errorPin = 'No se pudo guardar el PIN: $error');
    } finally {
      if (mounted) setState(() => _procesandoPin = false);
    }
  }

  // Devuelve true si se guardó, false si ya estaba guardada y null si falló.
  Future<bool?> _persistirCombinacion(String numero) async {
    if (combinacionesGuardadas.any((guardada) => guardada.numero == numero)) {
      return false;
    }
    final actualizadas = [
      CombinacionGuardada(numero: numero, fechaGuardado: DateTime.now()),
      ...combinacionesGuardadas,
    ].take(_maxCombinacionesGuardadas).toList();
    try {
      final preferencias = await SharedPreferences.getInstance();
      final almacenadas = actualizadas.map((guardada) => guardada.toStorage()).toList();
      if (!await preferencias.setStringList(_combinacionesKey, almacenadas)) {
        throw StateError('No se pudo guardar en este dispositivo.');
      }
      if (!mounted) return null;
      setState(() => combinacionesGuardadas = actualizadas);
      return true;
    } catch (error) {
      if (!mounted) return null;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('No se pudo guardar la combinación: $error')),
      );
      return null;
    }
  }

  Future<void> _guardarCombinacion(String numero) async {
    final resultado = await _persistirCombinacion(numero);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          resultado == true
              ? 'Combinación $numero guardada.'
              : 'Esa combinación ya está guardada.',
        ),
      ),
    );
  }

  Future<void> _copiarCombinacion(String numero) async {
    await Clipboard.setData(ClipboardData(text: numero));
    if (!mounted) return;
    final resultado = await _persistirCombinacion(numero);
    if (!mounted) return;
    final mensaje = switch (resultado) {
      true => 'Copiada y guardada: $numero',
      false => 'Copiada: $numero',
      null => 'Copiada: $numero (no se pudo guardar)',
    };
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(mensaje)));
  }

  Future<void> _eliminarCombinacion(String numero) async {
    final actualizadas = List<CombinacionGuardada>.from(combinacionesGuardadas)
      ..removeWhere((guardada) => guardada.numero == numero);
    final preferencias = await SharedPreferences.getInstance();
    final almacenadas = actualizadas.map((guardada) => guardada.toStorage()).toList();
    if (!await preferencias.setStringList(_combinacionesKey, almacenadas)) {
      throw StateError('No se pudo borrar la combinación del dispositivo.');
    }
    if (mounted) setState(() => combinacionesGuardadas = actualizadas);
  }

  Future<void> _abrirCombinacionesGuardadas() {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CombinacionesGuardadasScreen(
          combinaciones: List<CombinacionGuardada>.from(combinacionesGuardadas),
          historial: List<Sorteo>.from(historial),
          onEliminar: _eliminarCombinacion,
        ),
      ),
    );
  }

  Future<void> cargarDatos() async {
    setState(() => cargando = true);
    List<Sorteo>? sorteos;

    for (final url in _urlsDatosNube) {
      try {
        final response = await http
            .get(Uri.parse(url))
            .timeout(const Duration(seconds: 8));
        if (response.statusCode == 200) {
          sorteos = _decodificarHistorial(response.body);
          break;
        }
      } on SocketException catch (_) {
        // Dispositivo sin conexión a internet; no probar más URLs
        break;
      } on http.ClientException catch (_) {
        // Error de cliente HTTP / sin conexión en pruebas o de red; no probar más URLs
        break;
      } catch (_) {
        continue;
      }
    }

    if (sorteos != null) {
      if (!mounted) return;
      setState(() {
        historial = sorteos!;
        enLinea = true;
        cargando = false;
      });
      return;
    }

    try {
      final contenido = await rootBundle.loadString('historial_once.json');
      sorteos = _decodificarHistorial(contenido);
      if (!mounted) return;
      setState(() {
        historial = sorteos!;
        enLinea = false;
        cargando = false;
      });
    } catch (errorLocal) {
      if (!mounted) return;
      setState(() {
        enLinea = false;
        cargando = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('No se pudieron cargar los resultados: $errorLocal'),
        ),
      );
    }
  }

  List<Sorteo> _decodificarHistorial(String contenido) {
    final decoded = json.decode(contenido);
    if (decoded is! List) {
      throw const FormatException('El historial no tiene formato de lista.');
    }
    final sorteos = decoded.map((item) {
      if (item is! Map<String, dynamic>) {
        throw const FormatException('Hay un sorteo con formato no válido.');
      }
      return Sorteo.fromJson(item);
    }).toList();
    if (sorteos.isEmpty) {
      throw const FormatException('El historial no contiene sorteos.');
    }
    return sorteos;
  }

  void generarNumero() {
    final random = Random();
    setState(() {
      _numeroGenerado = true;
      for (int i = 0; i < 5; i++) {
        if (!bloqueados[i]) {
          digitos[i] = random.nextInt(10);
        }
      }
    });
  }

  void toggleBloqueo(int index) {
    int totalBloqueados = bloqueados.where((b) => b).length;
    setState(() {
      if (bloqueados[index]) {
        bloqueados[index] = false;
      } else if (totalBloqueados < 3) {
        bloqueados[index] = true;
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Máximo 3 números fijados')),
        );
      }
    });
  }

  List<MapEntry<int, int>> obtenerEstadisticas() {
    final fechaLimite = DateTime.now().subtract(Duration(days: diasFiltro));
    final filtrados = historial.where(
      (s) => s.tipo == 'Cupón Diario' && s.fecha.isAfter(fechaLimite),
    );
    Map<int, int> conteo = {for (int i = 0; i <= 9; i++) i: 0};

    for (var s in filtrados) {
      for (int i = 0; i < s.numero.length; i++) {
        int? d = int.tryParse(s.numero[i]);
        if (d != null) conteo[d] = (conteo[d] ?? 0) + 1;
      }
    }
    return conteo.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
  }

  String _claveMes(DateTime fecha) =>
      '${fecha.year}-${fecha.month.toString().padLeft(2, '0')}';

  String _nombreMes(String clave) {
    final partes = clave.split('-');
    final mes = int.parse(partes[1]);
    return '${_nombresMeses[mes - 1]} ${partes[0]}';
  }

  Widget _buildEstadisticasTab(List<MapEntry<int, int>> stats) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Dígitos más repetidos del Cupón Diario',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          Center(
            child: SegmentedButton<int>(
              segments: const [
                ButtonSegment(value: 7, label: Text('7 días')),
                ButtonSegment(value: 30, label: Text('1 mes')),
                ButtonSegment(value: 90, label: Text('3 meses')),
              ],
              selected: {diasFiltro},
              onSelectionChanged: (seleccion) =>
                  setState(() => diasFiltro = seleccion.first),
            ),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => launchUrl(
                Uri.parse('https://www.juegosonce.es/resultados-ultimos-sorteos-once'),
                mode: LaunchMode.externalApplication,
              ),
              icon: const Icon(Icons.open_in_new, size: 18),
              label: const Text('Ver resultados oficiales de la ONCE'),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: cargando
                ? const Center(child: CircularProgressIndicator())
                : ListView.builder(
                    itemCount: stats.length,
                    itemBuilder: (context, index) {
                      final stat = stats[index];
                      return ListTile(
                        leading: CircleAvatar(
                          backgroundColor: const Color(0xFF1B5E20),
                          foregroundColor: Colors.white,
                          child: Text('${stat.key}'),
                        ),
                        title: Text('Dígito ${stat.key}'),
                        trailing: Text(
                          '${stat.value} veces',
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildHistorialTab(List<Sorteo> historialOrdenado) {
    final meses =
        historialOrdenado
            .map((sorteo) => _claveMes(sorteo.fecha))
            .toSet()
            .toList()
          ..sort((a, b) => b.compareTo(a));
    final mesSeleccionado = meses.contains(_mesFiltroHistorial)
        ? _mesFiltroHistorial
        : 'todos';
    final sorteosFiltrados = historialOrdenado.where((sorteo) {
      final coincideTipo =
          _tipoFiltroHistorial == 'Todos' ||
          sorteo.tipo == _tipoFiltroHistorial;
      final coincideMes =
          mesSeleccionado == 'todos' ||
          _claveMes(sorteo.fecha) == mesSeleccionado;
      return coincideTipo && coincideMes;
    }).toList();

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            margin: const EdgeInsets.only(bottom: 8),
            decoration: BoxDecoration(
              color: enLinea ? Colors.green.withOpacity(0.1) : Colors.orange.withOpacity(0.1),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: enLinea ? Colors.green.shade300 : Colors.orange.shade300,
              ),
            ),
            child: Row(
              children: [
                Icon(
                  enLinea ? Icons.cloud_done : Icons.sd_storage,
                  size: 18,
                  color: enLinea ? Colors.green[800] : Colors.orange[800],
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    enLinea
                        ? 'Fuente: Actualizado desde la nube (GitHub / CDN)'
                        : 'Fuente: Modo offline (Respaldo local)',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: enLinea ? Colors.green[900] : Colors.orange[900],
                    ),
                  ),
                ),
                TextButton.icon(
                  onPressed: cargarDatos,
                  icon: const Icon(Icons.refresh, size: 14),
                  label: const Text('Actualizar', style: TextStyle(fontSize: 11)),
                  style: TextButton.styleFrom(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(50, 24),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                ),
              ],
            ),
          ),
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: _tipoFiltroHistorial,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Sorteo',
                    border: OutlineInputBorder(),
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                  ),
                  items: _tiposSorteo
                      .map(
                        (tipo) =>
                            DropdownMenuItem(value: tipo, child: Text(tipo)),
                      )
                      .toList(),
                  onChanged: (tipo) {
                    if (tipo != null) {
                      setState(() => _tipoFiltroHistorial = tipo);
                    }
                  },
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: mesSeleccionado,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Mes',
                    border: OutlineInputBorder(),
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                  ),
                  items: [
                    const DropdownMenuItem(
                      value: 'todos',
                      child: Text('Todos'),
                    ),
                    ...meses.map(
                      (mes) => DropdownMenuItem(
                        value: mes,
                        child: Text(_nombreMes(mes)),
                      ),
                    ),
                  ],
                  onChanged: (mes) {
                    if (mes != null) {
                      setState(() => _mesFiltroHistorial = mes);
                    }
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: cargando ? null : () async {
                await cargarDatos();
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Base de datos de sorteos actualizada.'),
                      duration: Duration(seconds: 2),
                    ),
                  );
                }
              },
              icon: cargando
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : const Icon(Icons.sync),
              label: const Text('Actualizar base de datos ONCE'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF1B5E20),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 10),
              ),
            ),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => launchUrl(
                Uri.parse('https://www.juegosonce.es/resultados-ultimos-sorteos-once'),
                mode: LaunchMode.externalApplication,
              ),
              icon: const Icon(Icons.open_in_new, size: 18),
              label: const Text('Ver resultados oficiales de la ONCE'),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: cargando
                ? const Center(child: CircularProgressIndicator())
                : sorteosFiltrados.isEmpty
                ? const Center(
                    child: Text('No hay sorteos para estos filtros.'),
                  )
                : ListView.builder(
                    itemCount: sorteosFiltrados.length,
                    itemBuilder: (context, index) {
                      final sorteo = sorteosFiltrados[index];
                      return ListTile(
                        leading: const Icon(Icons.confirmation_number),
                        title: Text(sorteo.tipo),
                        subtitle: Text(
                          '${sorteo.fecha.day.toString().padLeft(2, '0')}/'
                          '${sorteo.fecha.month.toString().padLeft(2, '0')}/'
                          '${sorteo.fecha.year}',
                        ),
                        trailing: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              sorteo.numero,
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                              ),
                            ),
                            if (sorteo.serie.isNotEmpty)
                              Text('Serie ${sorteo.serie}'),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildGenerador(String? numeroActual) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          Text(
            numeroActual == null
                ? 'Pulsa GENERAR para crear tu combinación.'
                : 'Fija hasta 3 números con el candado y genera el resto:',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: List.generate(5, (index) {
              return Column(
                children: [
                  SizedBox(
                    width: 48,
                    child: Container(
                      decoration: BoxDecoration(
                        border: Border.all(
                          color: bloqueados[index] ? Colors.red : Colors.green,
                          width: 2,
                        ),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: DropdownButton<int?>(
                        value: _numeroGenerado ? digitos[index] : null,
                        isExpanded: true,
                        iconSize: 14,
                        alignment: Alignment.center,
                        underline: const SizedBox(),
                        items: [
                          const DropdownMenuItem<int?>(
                            value: null,
                            child: Center(child: Text('--')),
                          ),
                          ...List.generate(10, (n) {
                            return DropdownMenuItem<int?>(
                              value: n,
                              child: Center(
                                child: Text(
                                  '$n',
                                  style: const TextStyle(
                                    fontSize: 26,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            );
                          }),
                        ],
                        onChanged: _numeroGenerado
                            ? (val) {
                                if (val != null) {
                                  setState(() {
                                    digitos[index] = val;
                                    if (!bloqueados[index] &&
                                        bloqueados.where((b) => b).length < 3) {
                                      bloqueados[index] = true;
                                    }
                                  });
                                }
                              }
                            : null,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 48,
                    height: 40,
                    child: IconButton(
                      padding: EdgeInsets.zero,
                      iconSize: 20,
                      icon: Icon(
                        bloqueados[index] ? Icons.lock : Icons.lock_open,
                        color: bloqueados[index] ? Colors.red : Colors.grey,
                      ),
                      onPressed: () => toggleBloqueo(index),
                    ),
                  ),
                ],
              );
            }),
          ),
          const SizedBox(height: 4),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              ElevatedButton.icon(
                onPressed: generarNumero,
                icon: const Icon(Icons.casino),
                label: const Text('GENERAR'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF1B5E20),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 12,
                  ),
                ),
              ),
              OutlinedButton.icon(
                onPressed: numeroActual == null
                    ? null
                    : () => _copiarCombinacion(numeroActual),
                icon: const Icon(Icons.copy),
                label: const Text('COPIAR'),
              ),
              OutlinedButton.icon(
                onPressed: numeroActual == null
                    ? null
                    : () => _guardarCombinacion(numeroActual),
                icon: const Icon(Icons.bookmark_add_outlined),
                label: const Text('GUARDAR'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_seguridadCargando) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_errorSeguridad != null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Cupón Diario ONCE')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(_errorSeguridad!, textAlign: TextAlign.center),
          ),
        ),
      );
    }
    if (!_desbloqueado) {
      return _buildPantallaPin();
    }

    final stats = obtenerEstadisticas();
    final numeroActual = _numeroGenerado ? digitos.join() : null;
    final historialOrdenado = List<Sorteo>.from(historial)
      ..sort((a, b) => b.fecha.compareTo(a.fecha));

    return Scaffold(
      appBar: AppBar(
        title: const Text('Cupón Diario ONCE'),
        backgroundColor: const Color(0xFF1B5E20),
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            tooltip:
                'Combinaciones guardadas (${combinacionesGuardadas.length})',
            icon: const Icon(Icons.bookmarks_outlined),
            onPressed: _abrirCombinacionesGuardadas,
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Chip(
              label: Text(
                enLinea ? 'Online' : 'Local',
                style: const TextStyle(fontSize: 12, color: Colors.white),
              ),
              backgroundColor: enLinea ? Colors.green[700] : Colors.orange[800],
            ),
          ),
          IconButton(icon: const Icon(Icons.refresh), onPressed: cargarDatos),
        ],
      ),
      body: IndexedStack(
        index: _paginaSeleccionada,
        children: [
          _buildGenerador(numeroActual),
          _buildEstadisticasTab(stats),
          _buildHistorialTab(historialOrdenado),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _paginaSeleccionada,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        onDestinationSelected: (index) =>
            setState(() => _paginaSeleccionada = index),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.casino_outlined),
            selectedIcon: Icon(Icons.casino),
            label: 'Generar',
          ),
          NavigationDestination(
            icon: Icon(Icons.bar_chart_outlined),
            selectedIcon: Icon(Icons.bar_chart),
            label: 'Estadísticas',
          ),
          NavigationDestination(
            icon: Icon(Icons.history_outlined),
            selectedIcon: Icon(Icons.history),
            label: 'Historial',
          ),
        ],
      ),
    );
  }

  Widget _buildPantallaPin() {
    final usarHuella = !_necesitaCrearPin &&
        _biometriaDisponible &&
        _keystoreCredential != null;
    final activarHuella = !_necesitaCrearPin &&
        _biometriaDisponible &&
        _keystoreCredential == null;
    final titulo = _necesitaCrearPin
        ? (_confirmandoPin ? 'Confirma tu PIN' : 'Crea tu PIN')
        : (usarHuella ? 'Desbloquea con tu huella' : 'Introduce tu PIN');
    final mensaje = _necesitaCrearPin
        ? 'Elige un PIN de 4 cifras. Se guardará solo en este móvil.'
        : (usarHuella
            ? 'Apoya el dedo en el sensor o introduce tu PIN.'
            : (activarHuella
                  ? 'Introduce tu PIN para activar la huella.'
                  : 'Introduce tu PIN para continuar.'));

    return Scaffold(
      appBar: AppBar(
        title: const Text('Cupón Diario ONCE'),
        backgroundColor: const Color(0xFF1B5E20),
        foregroundColor: Colors.white,
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  usarHuella ? Icons.fingerprint : Icons.lock_outline,
                  size: 56,
                  color: const Color(0xFF1B5E20),
                ),
                const SizedBox(height: 16),
                Text(
                  titulo,
                  style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                Text(mensaje, textAlign: TextAlign.center),
                if (_necesitaCrearPin)
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text(
                      'No se puede recuperar si lo olvidas.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12),
                    ),
                  ),
                const SizedBox(height: 20),
                TextField(
                  controller: _pinController,
                  autofocus: true,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.done,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(4),
                  ],
                  onSubmitted: (_) => _procesarPin(),
                  decoration: const InputDecoration(
                    labelText: 'PIN de 4 cifras',
                    border: OutlineInputBorder(),
                  ),
                ),
                if (_errorPin != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _errorPin!,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: _procesandoPin ? null : _procesarPin,
                    child: _procesandoPin
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('CONTINUAR'),
                  ),
                ),
                if (usarHuella) ...[
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: TextButton.icon(
                      onPressed:
                          _autenticandoBiometria ? null : _autenticarConHuella,
                      icon: _autenticandoBiometria
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.fingerprint),
                      label: Text(
                        _autenticandoBiometria
                            ? 'VERIFICANDO HUELLA'
                            : 'USAR HUELLA DACTILAR',
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class CombinacionesGuardadasScreen extends StatefulWidget {
  const CombinacionesGuardadasScreen({
    required this.combinaciones,
    required this.historial,
    required this.onEliminar,
    super.key,
  });

  final List<CombinacionGuardada> combinaciones;
  final List<Sorteo> historial;
  final Future<void> Function(String) onEliminar;

  @override
  State<CombinacionesGuardadasScreen> createState() =>
      _CombinacionesGuardadasScreenState();
}

class _CombinacionesGuardadasScreenState
    extends State<CombinacionesGuardadasScreen> {
  late List<CombinacionGuardada> _combinaciones;

  @override
  void initState() {
    super.initState();
    _combinaciones = List<CombinacionGuardada>.from(widget.combinaciones);
  }

  List<Sorteo> _coincidenciasPosteriores(CombinacionGuardada guardada) {
    final fechaGuardado = guardada.fechaGuardado;
    final coincidencias = widget.historial.where((sorteo) {
      if (sorteo.numero != guardada.numero) return false;
      if (fechaGuardado == null) return true;
      final diaGuardado = DateTime(
        fechaGuardado.year,
        fechaGuardado.month,
        fechaGuardado.day,
      );
      final diaSorteo = DateTime(
        sorteo.fecha.year,
        sorteo.fecha.month,
        sorteo.fecha.day,
      );
      return !diaSorteo.isBefore(diaGuardado);
    }).toList();
    coincidencias.sort((a, b) => b.fecha.compareTo(a.fecha));
    return coincidencias;
  }

  String _formatearFecha(DateTime? fecha) {
    if (fecha == null) return 'fecha no registrada';
    return '${fecha.day.toString().padLeft(2, '0')}/'
        '${fecha.month.toString().padLeft(2, '0')}/${fecha.year}';
  }

  Future<void> _confirmarEliminacion(String numero) async {
    final confirmado = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Borrar combinación'),
        content: Text(
          '¿Quieres borrar $numero de tus combinaciones guardadas?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('CANCELAR'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('BORRAR'),
          ),
        ],
      ),
    );
    if (confirmado != true) return;

    try {
      await widget.onEliminar(numero);
      if (mounted) {
        setState(() {
          _combinaciones.removeWhere((guardada) => guardada.numero == numero);
        });
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('No se pudo borrar la combinación: $error')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Combinaciones guardadas')),
      body: Column(
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Text(
              'Se guardan en este móvil. Se conservan las últimas 100.\n'
              'Pulsa una combinación para ver coincidencias posteriores.',
            ),
          ),
          Expanded(
            child: _combinaciones.isEmpty
                ? const Center(
                    child: Text('Todavía no has guardado combinaciones.'),
                  )
                : ListView.builder(
                    itemCount: _combinaciones.length,
                    itemBuilder: (context, index) {
                      final guardada = _combinaciones[index];
                      final coincidencias = _coincidenciasPosteriores(guardada);
                      return Card(
                        child: ExpansionTile(
                          leading: const Icon(
                            Icons.confirmation_number_outlined,
                          ),
                          title: Text(
                            guardada.numero,
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          subtitle: Text(
                            'Guardada: ${_formatearFecha(guardada.fechaGuardado)}',
                          ),
                          children: [
                            if (guardada.fechaGuardado == null)
                              const ListTile(
                                dense: true,
                                title: Text(
                                  'Al no tener fecha, se revisa todo el historial.',
                                ),
                              ),
                            if (coincidencias.isEmpty)
                              const ListTile(
                                dense: true,
                                title: Text(
                                  'Sin coincidencias en sorteos posteriores.',
                                ),
                              )
                            else
                              ...coincidencias.map(
                                (sorteo) => ListTile(
                                  dense: true,
                                  title: Text(
                                    '${_formatearFecha(sorteo.fecha)} · ${sorteo.tipo}',
                                  ),
                                  subtitle: Text('Número ${sorteo.numero}'),
                                ),
                              ),
                            Align(
                              alignment: Alignment.centerRight,
                              child: TextButton.icon(
                                onPressed: () =>
                                    _confirmarEliminacion(guardada.numero),
                                icon: const Icon(Icons.delete_outline),
                                label: const Text('BORRAR'),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
