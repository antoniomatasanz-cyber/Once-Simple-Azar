import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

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

class _HomeScreenState extends State<HomeScreen> {
  static const String urlDatosNube =
      'https://raw.githubusercontent.com/antoniomatasanz-cyber/Once-Simple-Azar/main/historial_once.json';

  List<int> digitos = List.filled(5, 0);
  List<bool> bloqueados = List.filled(5, false);
  int diasFiltro = 7;
  bool cargando = true;
  bool enLinea = false;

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
    generarNumero();
    cargarDatos();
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
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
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
                const SizedBox(width: 12),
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
}
