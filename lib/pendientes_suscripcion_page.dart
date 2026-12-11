import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

class PendientesSuscripcionPage extends StatefulWidget {
  const PendientesSuscripcionPage({super.key});

  @override
  State<PendientesSuscripcionPage> createState() =>
      _PendientesSuscripcionPageState();
}

class _PendientesSuscripcionPageState
    extends State<PendientesSuscripcionPage> {
  final _firestore = FirebaseFirestore.instance;

  final _formatoMoneda = NumberFormat.currency(
    locale: 'es_CO',
    symbol: '\$',
    decimalDigits: 0,
  );

  List<Map<String, dynamic>> _conductores = [];

  bool _cargando = true;
  String? _error;
  String _busqueda = '';

  @override
  void initState() {
    super.initState();
    _cargarConductores();
  }

  Future<void> _cargarConductores() async {
    setState(() {
      _cargando = true;
      _error = null;
      _conductores = [];
    });

    try {
      final snapshot = await _firestore
          .collection('Drivers')
          .where(
        'Verificacion_Status',
        isEqualTo: 'activado',
      )
          .get(const GetOptions(source: Source.server));

      final ahora = DateTime.now();
      final resultados = <Map<String, dynamic>>[];

      for (final doc in snapshot.docs) {
        final data = doc.data();

        final saldoRaw = data['32_Saldo_Recarga'];
        final viajesRaw = data['30_Numero_viajes'];

        final saldo = saldoRaw is num
            ? saldoRaw.toInt()
            : 0;

        final viajes = viajesRaw is num
            ? viajesRaw.toInt()
            : 0;

        if (saldo <= 0 || viajes <= 0) {
          continue;
        }

        final suscripcion = data['suscripcion'];

        if (suscripcion != null && suscripcion is! Map) {
          continue;
        }

        final vigenteHasta = suscripcion is Map
            ? suscripcion['vigente_hasta']
            : null;

        if (vigenteHasta != null &&
            vigenteHasta is! Timestamp) {
          continue;
        }

        if (vigenteHasta is Timestamp &&
            vigenteHasta.toDate().isAfter(ahora)) {
          continue;
        }

        final nombres =
        (data['01_Nombres'] ?? '').toString();

        final apellidos =
        (data['02_Apellidos'] ?? '').toString();

        resultados.add({
          'id': doc.id,
          'placa': (data['vehiculoActivoId'] ?? '').toString(),
          'nombre': '$nombres $apellidos'.trim(),
          'celular':
          (data['07_Celular'] ?? '').toString(),
          'viajes': viajes,
          'saldo': saldo,
        });
      }

      resultados.sort(
            (a, b) => (b['viajes'] as int)
            .compareTo(a['viajes'] as int),
      );

      if (!mounted) return;

      setState(() {
        _conductores = resultados;
        _cargando = false;
      });

      debugPrint(
        '[PENDIENTES SUSCRIPCION] '
            'Conductores encontrados: ${resultados.length}',
      );
    } catch (e) {
      debugPrint(
        '[PENDIENTES SUSCRIPCION] Error: $e',
      );

      if (!mounted) return;

      setState(() {
        _error = 'No se pudo consultar la información.';
        _cargando = false;
      });
    }
  }

  List<Map<String, dynamic>> get _filtrados {
    final texto = _busqueda.trim().toLowerCase();

    if (texto.isEmpty) {
      return _conductores;
    }

    return _conductores.where((conductor) {
      final nombre =
      conductor['nombre'].toString().toLowerCase();

      final celular =
      conductor['celular'].toString();

      final placa =
      conductor['placa'].toString().toLowerCase();

      return nombre.contains(texto) ||
          celular.contains(texto) ||
          placa.contains(texto);
    }).toList();
  }


  Future<void> _copiarCelular(String celular) async {
    if (celular.trim().isEmpty) return;

    await Clipboard.setData(
      ClipboardData(text: celular),
    );

    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Número de celular copiado'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  Widget _tarjetaResumen({
    required String titulo,
    required String valor,
    required IconData icono,
    required Color color,
  }) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Icon(icono, color: color, size: 32),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment:
                CrossAxisAlignment.start,
                children: [
                  Text(titulo),
                  const SizedBox(height: 5),
                  Text(
                    valor,
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                      color: color,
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

  @override
  Widget build(BuildContext context) {
    final filtrados = _filtrados;

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Pendientes de suscripción',
        ),
        actions: [
          IconButton(
            tooltip: 'Actualizar información',
            onPressed:
            _cargando ? null : _cargarConductores,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _cargando
          ? const Center(
        child: CircularProgressIndicator(),
      )
          : _error != null
          ? Center(child: Text(_error!))
          : Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: 80,
          vertical: 16,
        ),
        child: Column(
          crossAxisAlignment:
          CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                SizedBox(
                  width: 300,
                  child: _tarjetaResumen(
                    titulo:
                    'Conductores por contactar',
                    valor:
                    '${_conductores.length}',
                    icono: Icons.people,
                    color: Colors.blue,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            TextField(
              onChanged: (valor) {
                setState(() {
                  _busqueda = valor;
                });
              },
              decoration: const InputDecoration(
                hintText:
                'Buscar por nombre, placa o celular',
                prefixIcon: Icon(Icons.search),
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              '${filtrados.length} conductores',
              style: const TextStyle(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: filtrados.isEmpty
                  ? const Center(
                child: Text(
                  'No se encontraron conductores',
                ),
              )
                  : LayoutBuilder(
                builder:
                    (context, constraints) {
                  return SingleChildScrollView(
                    child:
                    SingleChildScrollView(
                      scrollDirection:
                      Axis.horizontal,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          minWidth: 0,
                        ),
                        child: DataTable(
                          columnSpacing: 32,
                          horizontalMargin: 16,
                          columns: const [
                            DataColumn(
                              label: Text('N.º'),
                            ),
                            DataColumn(
                              label: Text(
                                'Conductor',
                              ),
                            ),
                            DataColumn(
                              label: Text('Placa'),
                            ),
                            DataColumn(
                              label: Text(
                                'Celular', style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 18
                              ),
                              ),
                            ),
                            DataColumn(
                              label: Text(
                                'Viajes',
                              ),
                              numeric: true,
                            ),
                            DataColumn(
                              label: Text(
                                'Saldo',
                              ),
                              numeric: true,
                            ),
                          ],
                          rows: List.generate(
                            filtrados.length,
                                (index) {
                              final conductor =
                              filtrados[index];

                              final celular =
                              conductor['celular']
                                  .toString();

                              return DataRow(
                                cells: [
                                  DataCell(
                                    Text(
                                      '${index + 1}',
                                    ),
                                  ),
                                  DataCell(
                                    Text(
                                      conductor['nombre']
                                          .toString(),
                                      style:
                                      const TextStyle(
                                        fontWeight:
                                        FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                  DataCell(
                                    Text(
                                      conductor['placa'].toString().isEmpty
                                          ? 'Sin placa'
                                          : conductor['placa'].toString().toUpperCase(),
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                  DataCell(
                                    Row(
                                      children: [
                                        Text(celular),
                                        IconButton(
                                          tooltip:
                                          'Copiar celular',
                                          icon:
                                          const Icon(
                                            Icons.copy,
                                            size: 18,
                                          ),
                                          onPressed:
                                          celular.isEmpty
                                              ? null
                                              : () =>
                                              _copiarCelular(
                                                celular,
                                              ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  DataCell(
                                    Text(
                                      '${conductor['viajes']}',
                                    ),
                                  ),
                                  DataCell(
                                    Text(
                                      _formatoMoneda.format(
                                        conductor['saldo'],
                                      ),
                                      style:
                                      const TextStyle(
                                        color: Colors.green,
                                        fontWeight:
                                        FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                ],
                              );
                            },
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}