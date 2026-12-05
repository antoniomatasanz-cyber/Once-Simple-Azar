import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

void main() => runApp(const CuponOnceApp());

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
      home: const HomeScreen(),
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

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  static const String urlDatosNube =
      'https://raw.githubusercontent.com/antoniomatasanz-cyber/Once-Simple-Azar/main/historial_once.json';
  static const String _pinCredentialKey = 'once_pin_credential';
  static const String _combinacionesKey = 'once_combinaciones_guardadas';
  static const int _maxCombinacionesGuardadas = 100;

  List<int> digitos = List.filled(5, 0);
  List<bool> bloqueados = List.filled(5, false);
  int diasFiltro = 7;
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
  List<String> combinacionesGuardadas = [];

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
    generarNumero();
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
    if (state == AppLifecycleState.paused &&
        (_desbloqueado || _pinController.text.isNotEmpty || _confirmandoPin)) {
      Navigator.of(context).popUntil((route) => route.isFirst);
      setState(() {
        _desbloqueado = false;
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
      final guardadas =
          preferencias.getStringList(_combinacionesKey) ?? <String>[];
      if (guardadas.any((numero) => !RegExp(r'^\d{5}$').hasMatch(numero))) {
        throw const FormatException(
          'Hay una combinación guardada con un formato no válido.',
        );
      }
      if (!mounted) return;
      setState(() {
        _pinSalt = sal;
        _pinHash = hash;
        _necesitaCrearPin = sal == null;
        combinacionesGuardadas =
            guardadas.take(_maxCombinacionesGuardadas).toList();
        _seguridadCargando = false;
      });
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
        final sal = _crearSal();
        final hash = _hashPin(pin, sal);
        if (!await preferencias.setString(
          _pinCredentialKey,
          '$sal:$hash',
        )) {
          throw StateError('No se pudo guardar el PIN en este dispositivo.');
        }
        if (!mounted) return;
        setState(() {
          _pinSalt = sal;
          _pinHash = hash;
          _necesitaCrearPin = false;
          _confirmandoPin = false;
          _pinPendiente = null;
          _desbloqueado = true;
          _pinController.clear();
        });
      } else if (_pinSalt != null &&
          _pinHash != null &&
          _hashPin(pin, _pinSalt!) == _pinHash) {
        setState(() {
          _desbloqueado = true;
          _pinController.clear();
        });
      } else {
        setState(() {
          _pinController.clear();
          _errorPin = 'PIN incorrecto.';
        });
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => _errorPin = 'No se pudo guardar el PIN: $error');
    } finally {
      if (mounted) setState(() => _procesandoPin = false);
    }
  }

  Future<void> _guardarCombinacion(String numero) async {
    if (combinacionesGuardadas.contains(numero)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Esa combinación ya está guardada.')),
      );
      return;
    }
    final actualizadas = [
      numero,
      ...combinacionesGuardadas,
    ].take(_maxCombinacionesGuardadas).toList();
    try {
      final preferencias = await SharedPreferences.getInstance();
      if (!await preferencias.setStringList(_combinacionesKey, actualizadas)) {
        throw StateError('No se pudo guardar en este dispositivo.');
      }
      if (!mounted) return;
      setState(() => combinacionesGuardadas = actualizadas);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Combinación $numero guardada.')));
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('No se pudo guardar la combinación: $error')),
      );
    }
  }

  Future<void> _eliminarCombinacion(String numero) async {
    final actualizadas = List<String>.from(combinacionesGuardadas)
      ..remove(numero);
    final preferencias = await SharedPreferences.getInstance();
    if (!await preferencias.setStringList(_combinacionesKey, actualizadas)) {
      throw StateError('No se pudo borrar la combinación del dispositivo.');
    }
    if (mounted) setState(() => combinacionesGuardadas = actualizadas);
  }

  Future<void> _abrirCombinacionesGuardadas() {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CombinacionesGuardadasScreen(
          combinaciones: List<String>.from(combinacionesGuardadas),
          onEliminar: _eliminarCombinacion,
        ),
      ),
    );
  }

  Future<void> cargarDatos() async {
    setState(() => cargando = true);
    try {
      final response = await http
          .get(Uri.parse(urlDatosNube))
          .timeout(const Duration(seconds: 8));
      if (response.statusCode == 200) {
        final List<dynamic> lista = json.decode(response.body);
        setState(() {
          historial = lista.map((e) => Sorteo.fromJson(e)).toList();
          enLinea = true;
          cargando = false;
        });
        return;
      }
    } catch (_) {}
    setState(() {
      enLinea = false;
      cargando = false;
    });
  }

  void generarNumero() {
    final random = Random();
    setState(() {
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
    final numeroActual = digitos.join();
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
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          children: [
            const Text(
              'Fija hasta 3 números con el candado y genera el resto:',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: List.generate(5, (index) {
                return Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      decoration: BoxDecoration(
                        border: Border.all(
                          color: bloqueados[index] ? Colors.red : Colors.green,
                          width: 2,
                        ),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: DropdownButton<int>(
                        value: digitos[index],
                        underline: const SizedBox(),
                        items: List.generate(10, (n) {
                          return DropdownMenuItem(
                            value: n,
                            child: Text(
                              '$n',
                              style: const TextStyle(
                                fontSize: 26,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          );
                        }),
                        onChanged: (val) {
                          if (val != null) {
                            setState(() {
                              digitos[index] = val;
                              if (!bloqueados[index] &&
                                  bloqueados.where((b) => b).length < 3) {
                                bloqueados[index] = true;
                              }
                            });
                          }
                        },
                      ),
                    ),
                    IconButton(
                      icon: Icon(
                        bloqueados[index] ? Icons.lock : Icons.lock_open,
                        color: bloqueados[index] ? Colors.red : Colors.grey,
                      ),
                      onPressed: () => toggleBloqueo(index),
                    ),
                  ],
                );
              }),
            ),
            const SizedBox(height: 12),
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
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: numeroActual));
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('Copiado: $numeroActual')),
                    );
                  },
                  icon: const Icon(Icons.copy),
                  label: const Text('COPIAR'),
                ),
                OutlinedButton.icon(
                  onPressed: () => _guardarCombinacion(numeroActual),
                  icon: const Icon(Icons.bookmark_add_outlined),
                  label: const Text('GUARDAR'),
                ),
              ],
            ),
            const Divider(height: 32),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Más repetidos (Cupón Diario):',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
                SegmentedButton<int>(
                  segments: const [
                    ButtonSegment(value: 7, label: Text('7d')),
                    ButtonSegment(value: 30, label: Text('1m')),
                    ButtonSegment(value: 90, label: Text('3m')),
                  ],
                  selected: {diasFiltro},
                  onSelectionChanged: (s) =>
                      setState(() => diasFiltro = s.first),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Expanded(
              child: cargando
                  ? const Center(child: CircularProgressIndicator())
                  : ListView(
                      children: [
                        ...stats.map(
                          (stat) => ListTile(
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
                          ),
                        ),
                        const Divider(),
                        const ListTile(
                          title: Text(
                            'Historial de sorteos',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                        if (historialOrdenado.isEmpty)
                          const ListTile(
                            title: Text('No hay sorteos disponibles.'),
                          ),
                        ...historialOrdenado.map(
                          (sorteo) => ListTile(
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
                          ),
                        ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPantallaPin() {
    final titulo = _necesitaCrearPin
        ? (_confirmandoPin ? 'Confirma tu PIN' : 'Crea tu PIN')
        : 'Introduce tu PIN';
    final mensaje = _necesitaCrearPin
        ? 'Elige un PIN de 4 cifras. Se guardará solo en este móvil.'
        : 'Introduce tu PIN para continuar.';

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
                const Icon(
                  Icons.lock_outline,
                  size: 56,
                  color: Color(0xFF1B5E20),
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
    required this.onEliminar,
    super.key,
  });

  final List<String> combinaciones;
  final Future<void> Function(String) onEliminar;

  @override
  State<CombinacionesGuardadasScreen> createState() =>
      _CombinacionesGuardadasScreenState();
}

class _CombinacionesGuardadasScreenState
    extends State<CombinacionesGuardadasScreen> {
  late List<String> _combinaciones;

  @override
  void initState() {
    super.initState();
    _combinaciones = List<String>.from(widget.combinaciones);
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
      if (mounted) setState(() => _combinaciones.remove(numero));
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
              'Se guardan en este móvil. Se conservan las últimas 100.',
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
                      final numero = _combinaciones[index];
                      return ListTile(
                        leading: const Icon(Icons.confirmation_number_outlined),
                        title: Text(
                          numero,
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        trailing: IconButton(
                          tooltip: 'Borrar combinación',
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () => _confirmarEliminacion(numero),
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
