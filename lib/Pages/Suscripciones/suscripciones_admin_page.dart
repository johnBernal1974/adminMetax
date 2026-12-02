import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:intl/intl.dart';

import '../../common/main_layout.dart';

class SuscripcionesAdminPage extends StatefulWidget {
  const SuscripcionesAdminPage({super.key});

  @override
  State<SuscripcionesAdminPage> createState() =>
      _SuscripcionesAdminPageState();
}

class _SuscripcionesAdminPageState
    extends State<SuscripcionesAdminPage> {

  final FirebaseFirestore _firestore =
      FirebaseFirestore.instance;

  final formatoMoneda = NumberFormat.currency(
    locale: 'es_CO',
    symbol: '\$',
    decimalDigits: 0,
    customPattern: '¤#,##0',
  );

  final Map<String, Future<String>> _nombres = {};

  String filtroFecha = 'todos';
  String filtroMedio = 'todos';

  DateTime? fechaInicio;
  DateTime? fechaFin;

  late final Stream<QuerySnapshot<Map<String, dynamic>>> _pagos;

  @override
  void initState() {
    super.initState();

    _pagos = _firestore
        .collection('suscripciones_pagos')
        .where('estado', isEqualTo: 'aplicado')
        .snapshots();
  }

  DateTime _ahoraColombia() {
    return DateTime.now()
        .toUtc()
        .subtract(const Duration(hours: 5));
  }

  DateTime? _fechaColombia(dynamic valor) {
    if (valor is! Timestamp) return null;

    return valor
        .toDate()
        .toUtc()
        .subtract(const Duration(hours: 5));
  }

  String _formatearFecha(dynamic valor) {
    final fecha = _fechaColombia(valor);

    if (fecha == null) return 'No disponible';

    return DateFormat(
      'dd/MM/yyyy HH:mm',
      'es_CO',
    ).format(fecha);
  }

  num _numero(dynamic valor) {
    return valor is num ? valor : 0;
  }

  String _moneda(dynamic valor) {
    return formatoMoneda.format(_numero(valor));
  }

  String _medio(dynamic valor) {
    switch (valor) {
      case 'wompi':
        return 'Wompi';
      case 'nequi':
        return 'Nequi';
      case 'efectivo':
        return 'Efectivo';
      case 'credito':
        return 'Crédito';
      default:
        return 'No disponible';
    }
  }

  String _tipo(dynamic valor) {
    switch (valor) {
      case 'promocion':
        return 'Promoción';
      case 'mensual':
        return 'Mensual';
      default:
        return valor?.toString() ?? 'No disponible';
    }
  }

  Future<String> _nombreConductor(String id) {
    if (id.isEmpty) {
      return Future.value('Conductor no identificado');
    }

    return _nombres.putIfAbsent(id, () async {
      try {
        final doc = await _firestore
            .collection('Drivers')
            .doc(id)
            .get();

        final datos = doc.data();

        if (datos == null) {
          return 'Conductor no encontrado';
        }

        final nombre =
        '${datos['01_Nombres'] ?? ''} '
            '${datos['02_Apellidos'] ?? ''}'.trim();

        return nombre.isEmpty
            ? 'Conductor no identificado'
            : nombre;

      } catch (_) {
        return 'Nombre no disponible';
      }
    });
  }

  void _seleccionarFecha(String filtro) {
    final ahora = _ahoraColombia();

    setState(() {
      filtroFecha = filtro;

      switch (filtro) {
        case 'hoy':
          fechaInicio = DateTime.utc(
            ahora.year,
            ahora.month,
            ahora.day,
          );

          fechaFin = fechaInicio!.add(
            const Duration(days: 1),
          );
          break;

        case 'mes':
          fechaInicio = DateTime.utc(
            ahora.year,
            ahora.month,
            1,
          );

          fechaFin = DateTime.utc(
            ahora.year,
            ahora.month + 1,
            1,
          );
          break;

        case 'anio':
          fechaInicio = DateTime.utc(ahora.year);
          fechaFin = DateTime.utc(ahora.year + 1);
          break;

        default:
          fechaInicio = null;
          fechaFin = null;
      }
    });
  }

  Future<void> _seleccionarRango() async {
    final ahora = _ahoraColombia();

    final rango = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2026),
      lastDate: DateTime(
        ahora.year,
        ahora.month,
        ahora.day,
      ),
    );

    if (rango == null || !mounted) return;

    setState(() {
      filtroFecha = 'personalizado';

      fechaInicio = DateTime.utc(
        rango.start.year,
        rango.start.month,
        rango.start.day,
      );

      fechaFin = DateTime.utc(
        rango.end.year,
        rango.end.month,
        rango.end.day + 1,
      );
    });
  }

  bool _cumpleFiltros(Map<String, dynamic> datos) {
    if (filtroMedio != 'todos' &&
        datos['medio_pago'] != filtroMedio) {
      return false;
    }

    if (fechaInicio == null && fechaFin == null) {
      return true;
    }

    final fecha = _fechaColombia(datos['pagado_en']);

    if (fecha == null) return false;

    if (fechaInicio != null &&
        fecha.isBefore(fechaInicio!)) {
      return false;
    }

    if (fechaFin != null &&
        !fecha.isBefore(fechaFin!)) {
      return false;
    }

    return true;
  }

  Widget _botonFecha(String texto, String valor) {
    final activo = filtroFecha == valor;

    return ElevatedButton(
      style: ElevatedButton.styleFrom(
        backgroundColor: activo
            ? Colors.deepPurple
            : Colors.grey.shade200,
        foregroundColor:
        activo ? Colors.white : Colors.black,
      ),
      onPressed: valor == 'personalizado'
          ? _seleccionarRango
          : () => _seleccionarFecha(valor),
      child: Text(texto),
    );
  }

  Widget _indicador(
      String titulo,
      String valor,
      IconData icono,
      Color color,
      ) {
    return Container(
      width: double.infinity,
      height: 125,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withOpacity(0.06),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: color.withOpacity(0.35),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icono, color: color, size: 22),
          const SizedBox(height: 8),
          Text(
            titulo,
            style: TextStyle(
              color: color,
              fontSize: 12,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            valor,
            style: const TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      ),
    );
  }

  Widget _conductor(
      Map<String, dynamic> datos,
      ) {
    return FutureBuilder<String>(
      future: _nombreConductor(
        datos['conductor_id']?.toString() ?? '',
      ),
      builder: (context, snapshot) {
        return Text(
          snapshot.data ?? 'Cargando...',
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.bold,
          ),
        );
      },
    );
  }

  Widget _tabla(
      List<QueryDocumentSnapshot<Map<String, dynamic>>> pagos,
      ) {
    return SingleChildScrollView(
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          headingRowColor: MaterialStateProperty.all(
            Colors.grey.shade200,
          ),
          columnSpacing: 22,
          columns: const [
            DataColumn(label: Text('Fecha')),
            DataColumn(label: Text('Conductor')),
            DataColumn(label: Text('Tipo')),
            DataColumn(label: Text('Valor suscripción')),
            DataColumn(label: Text('Crédito utilizado')),
            DataColumn(label: Text('Dinero recibido')),
            DataColumn(label: Text('Medio de pago')),
            DataColumn(label: Text('Operador')),
            DataColumn(label: Text('Comprobante')),
          ],
          rows: pagos.map((doc) {
            final datos = doc.data();

            return DataRow(
              cells: [
                DataCell(
                  Text(_formatearFecha(datos['pagado_en'])),
                ),
                DataCell(_conductor(datos)),
                DataCell(Text(_tipo(datos['tipo']))),
                DataCell(
                  Text(_moneda(datos['valor_suscripcion'])),
                ),
                DataCell(
                  Text(_moneda(datos['credito_aplicado'])),
                ),
                DataCell(
                  Text(
                    _moneda(datos['valor_pagado']),
                    style: const TextStyle(
                      color: Colors.green,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                DataCell(Text(_medio(datos['medio_pago']))),
                DataCell(
                  Text(
                    datos['operador_nombre']?.toString()
                        ?? 'Automático',
                  ),
                ),
                DataCell(
                  Text(
                    datos['referencia_comprobante']?.toString()
                        ?? datos['wompi_transaction_id']?.toString()
                        ?? datos['referencia']?.toString()
                        ?? doc.id,
                  ),
                ),
              ],
            );
          }).toList(),
        ),
      ),
    );
  }

  Widget _detalle(String titulo, String valor) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              titulo,
              style: const TextStyle(
                fontSize: 12,
                color: Colors.grey,
              ),
            ),
          ),
          Expanded(
            child: Text(
              valor,
              textAlign: TextAlign.right,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _tarjeta(
      QueryDocumentSnapshot<Map<String, dynamic>> doc,
      ) {
    final datos = doc.data();

    return Card(
      color: Colors.white,
      margin: const EdgeInsets.symmetric(vertical: 5),
      child: ExpansionTile(
        title: _conductor(datos),
        subtitle: Text(
          '${_formatearFecha(datos['pagado_en'])}\n'
              '${_tipo(datos['tipo'])} · '
              '${_medio(datos['medio_pago'])}',
          style: const TextStyle(fontSize: 11),
        ),
        trailing: Text(
          _moneda(datos['valor_pagado']),
          style: const TextStyle(
            color: Colors.green,
            fontWeight: FontWeight.bold,
          ),
        ),
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                _detalle(
                  'Valor suscripción',
                  _moneda(datos['valor_suscripcion']),
                ),
                _detalle(
                  'Crédito utilizado',
                  _moneda(datos['credito_aplicado']),
                ),
                _detalle(
                  'Dinero recibido',
                  _moneda(datos['valor_pagado']),
                ),
                _detalle(
                  'Operador',
                  datos['operador_nombre']?.toString()
                      ?? 'Automático',
                ),
                _detalle(
                  'Comprobante',
                  datos['referencia_comprobante']?.toString()
                      ?? datos['wompi_transaction_id']?.toString()
                      ?? datos['referencia']?.toString()
                      ?? doc.id,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final esMovil =
        MediaQuery.of(context).size.width < 800;

    return MainLayout(
      pageTitle: 'Suscripciones',
      content: StreamBuilder<
          QuerySnapshot<Map<String, dynamic>>>(
        stream: _pagos,
        builder: (context, snapshot) {

          if (snapshot.hasError) {
            return const Center(
              child: Text(
                'No fue posible consultar las suscripciones.',
              ),
            );
          }

          if (!snapshot.hasData) {
            return const Center(
              child: CircularProgressIndicator(),
            );
          }

          final pagos = snapshot.data!.docs
              .where((doc) => _cumpleFiltros(doc.data()))
              .toList();

          pagos.sort((a, b) {
            final fechaA =
            _fechaColombia(a.data()['pagado_en']);

            final fechaB =
            _fechaColombia(b.data()['pagado_en']);

            if (fechaA == null && fechaB == null) return 0;
            if (fechaA == null) return 1;
            if (fechaB == null) return -1;

            return fechaB.compareTo(fechaA);
          });

          num totalRecibido = 0;
          num totalCredito = 0;
          num totalWompi = 0;
          num totalNequi = 0;
          num totalEfectivo = 0;

          for (final doc in pagos) {
            final datos = doc.data();

            final recibido =
            _numero(datos['valor_pagado']);

            totalRecibido += recibido;

            totalCredito +=
                _numero(datos['credito_aplicado']);

            switch (datos['medio_pago']) {
              case 'wompi':
                totalWompi += recibido;
                break;
              case 'nequi':
                totalNequi += recibido;
                break;
              case 'efectivo':
                totalEfectivo += recibido;
                break;
            }
          }

          final indicadores = LayoutBuilder(
            builder: (context, constraints) {
              final columnas = constraints.maxWidth < 600 ? 2 : 3;

              final ancho =
                  (constraints.maxWidth - (columnas - 1) * 10) /
                      columnas;

              Widget grupo(List<Widget> tarjetas) {
                return Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: tarjetas.map((tarjeta) {
                    return SizedBox(
                      width: ancho,
                      child: tarjeta,
                    );
                  }).toList(),
                );
              }

              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Resumen general',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                    ),
                  ),

                  const SizedBox(height: 10),

                  grupo([
                    _indicador(
                      'Dinero recibido',
                      _moneda(totalRecibido),
                      Icons.payments_outlined,
                      Colors.green.shade800,
                    ),
                    _indicador(
                      'Suscripciones pagadas',
                      '${pagos.length}',
                      Icons.subscriptions_outlined,
                      Colors.blue.shade800,
                    ),
                    _indicador(
                      'Crédito utilizado',
                      _moneda(totalCredito),
                      Icons.account_balance_wallet_outlined,
                      Colors.orange.shade800,
                    ),
                  ]),

                  const SizedBox(height: 16),

                  const Text(
                    'Dinero recibido por medio de pago',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                    ),
                  ),

                  const SizedBox(height: 10),

                  grupo([
                    _indicador(
                      'Wompi',
                      _moneda(totalWompi),
                      Icons.credit_card,
                      Colors.indigo,
                    ),
                    _indicador(
                      'Nequi',
                      _moneda(totalNequi),
                      Icons.phone_android,
                      Colors.purple,
                    ),
                    _indicador(
                      'Efectivo',
                      _moneda(totalEfectivo),
                      Icons.money,
                      Colors.teal.shade800,
                    ),
                  ]),
                ],
              );
            },
          );

          return Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment:
                  WrapCrossAlignment.center,
                  children: [
                    _botonFecha('Hoy', 'hoy'),
                    _botonFecha('Este mes', 'mes'),
                    _botonFecha('Este año', 'anio'),
                    _botonFecha('Todos', 'todos'),
                    _botonFecha('Rango', 'personalizado'),
                    DropdownButton<String>(
                      value: filtroMedio,
                      items: const [
                        DropdownMenuItem(
                          value: 'todos',
                          child: Text('Todos los medios'),
                        ),
                        DropdownMenuItem(
                          value: 'wompi',
                          child: Text('Wompi'),
                        ),
                        DropdownMenuItem(
                          value: 'nequi',
                          child: Text('Nequi'),
                        ),
                        DropdownMenuItem(
                          value: 'efectivo',
                          child: Text('Efectivo'),
                        ),
                        DropdownMenuItem(
                          value: 'credito',
                          child: Text('Solo crédito'),
                        ),
                      ],
                      onChanged: (valor) {
                        if (valor == null) return;

                        setState(() {
                          filtroMedio = valor;
                        });
                      },
                    ),
                  ],
                ),

                const SizedBox(height: 16),

                Expanded(
                  child: esMovil
                      ? ListView(
                    children: [
                      indicadores,
                      const SizedBox(height: 20),
                      if (pagos.isEmpty)
                        const Center(
                          child: Text(
                            'No hay pagos registrados.',
                          ),
                        ),
                      ...pagos.map(_tarjeta),
                    ],
                  )
                      : Column(
                    crossAxisAlignment:
                    CrossAxisAlignment.start,
                    children: [
                      indicadores,
                      const SizedBox(height: 20),
                      Expanded(
                        child: pagos.isEmpty
                            ? const Center(
                          child: Text(
                            'No hay pagos registrados.',
                          ),
                        )
                            : _tabla(pagos),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}