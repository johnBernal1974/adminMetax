import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:intl/intl.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:file_picker/file_picker.dart';
import 'dart:typed_data';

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

  dynamic _fechaRegistro(Map<String, dynamic> datos) {
    if (datos['tipo'] == 'cortesia') {
      return datos['aplicado_en'] ?? datos['creado_en'];
    }

    return datos['pagado_en'];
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
      case 'semanal':
        return 'Semanal';
      case 'quincenal':
        return 'Quincenal';
      case 'mensual':
        return 'Mensual';
      case 'promocion':
        return 'Promoción';
      case 'cortesia':
        return 'Cortesía';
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

    final fecha = _fechaColombia(_fechaRegistro(datos));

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
      constraints: const BoxConstraints(
        minHeight: 125,
      ),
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
          columns: [
            const DataColumn(label: Text('Fecha')),
            const DataColumn(label: Text('Conductor')),
            const DataColumn(label: Text('Tipo')),
            const DataColumn(label: Text('Valor suscripción')),
            const DataColumn(label: Text('Crédito utilizado')),
            const DataColumn(label: Text('Dinero recibido')),
            const DataColumn(label: Text('Medio de pago')),
            const DataColumn(label: Text('Operador')),
            const DataColumn(label: Text('Comprobante')),

            if (_puedeVerSoportes)
              const DataColumn(
                label: Text('Soporte de pago'),
              ),

          ],
          rows: pagos.map((doc) {
            final datos = doc.data();

            return DataRow(
              cells: [
                DataCell(
                  Text(_formatearFecha(_fechaRegistro(datos))),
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
                if (_puedeVerSoportes)
                  DataCell(_botonSoporte(doc)),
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
          '${_formatearFecha(_fechaRegistro(datos))}\n'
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
                if (_puedeVerSoportes) ...[
                  const SizedBox(height: 8),
                  _botonSoporte(doc),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  static const String _uidMaster = 'jKuQARsT4hNwGDo9oi9GqpVkH5t2';

  static const String _uidContador = 'u8Tl3T6fJTP8Hpe47nOQVy7cJ1J3';

  final Set<String> _soportesSubiendo = {};

  bool get _esMaster =>
      FirebaseAuth.instance.currentUser?.uid == _uidMaster;

  bool get _puedeVerSoportes {
    final uid = FirebaseAuth.instance.currentUser?.uid;

    return uid == _uidMaster || uid == _uidContador;
  }

  Future<void> _subirSoporte(
      QueryDocumentSnapshot<Map<String, dynamic>> doc,
      ) async {
    if (!_esMaster || _soportesSubiendo.contains(doc.id)) return;

    setState(() {
      _soportesSubiendo.add(doc.id);
    });

    try {
      final resultado = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['jpg', 'jpeg', 'png'],
        allowMultiple: false,
        withData: true,
      );

      if (resultado == null || !mounted) return;

      final archivo = resultado.files.single;
      final Uint8List? bytes = archivo.bytes;

      if (bytes == null || bytes.isEmpty) {
        throw Exception('No fue posible leer la imagen.');
      }

      if (bytes.length > 5 * 1024 * 1024) {
        throw Exception('La imagen no puede superar los 5 MB.');
      }

      final extension = archivo.extension?.toLowerCase();

      if (!['jpg', 'jpeg', 'png'].contains(extension)) {
        throw Exception('Selecciona una imagen JPG, JPEG o PNG.');
      }

      final uid = FirebaseAuth.instance.currentUser?.uid;

      if (uid != _uidMaster) {
        throw Exception('No tienes autorización.');
      }

      // Verificar que el pago todavía existe y no tiene soporte.
      final pagoActual = await doc.reference.get(
        const GetOptions(source: Source.server),
      );

      final datos = pagoActual.data();

      if (datos == null || datos['estado'] != 'aplicado') {
        throw Exception('El pago no está disponible.');
      }

      if ((datos['soporte_path'] ?? '').toString().isNotEmpty) {
        throw Exception('Este pago ya tiene un soporte registrado.');
      }

      final esPng = extension == 'png';

      final ruta =
          'suscripciones_soportes/${doc.id}/comprobante';
      final referencia = FirebaseStorage.instance.ref(ruta);

      bool soporteExiste = false;

      try {
        await referencia.getMetadata();
        soporteExiste = true;
      } on FirebaseException catch (e) {
        if (e.code != 'object-not-found') {
          rethrow;
        }
      }

      if (!soporteExiste) {
        await referencia.putData(
          bytes,
          SettableMetadata(
            contentType: esPng ? 'image/png' : 'image/jpeg',
          ),
        );
      } else {
        debugPrint(
          '[Suscripciones] Recuperando soporte existente: ${doc.id}',
        );
      }

      await _firestore.runTransaction((transaction) async {
        final pago = await transaction.get(doc.reference);
        final datosPago = pago.data();

        if (datosPago == null ||
            datosPago['estado'] != 'aplicado') {
          throw Exception('El pago no está disponible.');
        }

        if ((datosPago['soporte_path'] ?? '')
            .toString()
            .isNotEmpty) {
          throw Exception('El pago ya tiene un soporte.');
        }

        transaction.update(doc.reference, {
          'soporte_path': ruta,
          'soporte_subido_por': uid,
          'soporte_subido_en': FieldValue.serverTimestamp(),
        });
      });

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            soporteExiste
                ? 'Se recuperó el soporte original. '
                'La nueva imagen no fue utilizada.'
                : 'Soporte guardado correctamente.',
          ),
          backgroundColor: Colors.green,
        ),
      );
    } catch (e) {
      debugPrint('[Suscripciones] Error al guardar soporte: $e');

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('No se pudo guardar el soporte: $e'),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _soportesSubiendo.remove(doc.id);
        });
      }
    }
  }

  Future<void> _verSoporte(
      QueryDocumentSnapshot<Map<String, dynamic>> doc,
      ) async {
    if (!_puedeVerSoportes) return;

    final ruta =
        doc.data()['soporte_path']?.toString() ?? '';

    if (ruta.isEmpty) return;

    final rutaEsperada =
        'suscripciones_soportes/${doc.id}/comprobante';

    if (ruta != rutaEsperada) {
      return;
    }

    final imagen = FirebaseStorage.instance
        .ref(ruta)
        .getData(5 * 1024 * 1024);

    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return Dialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          child: SizedBox(
            width: 850,
            height: MediaQuery.of(dialogContext).size.height * 0.80,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      const Icon(Icons.receipt_long),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text(
                          'Soporte de pago',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Cerrar',
                        icon: const Icon(Icons.close),
                        onPressed: () =>
                            Navigator.of(dialogContext).pop(),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: FutureBuilder<Uint8List?>(
                    future: imagen,
                    builder: (context, snapshot) {
                      if (snapshot.connectionState !=
                          ConnectionState.done) {
                        return const Center(
                          child: CircularProgressIndicator(),
                        );
                      }

                      if (snapshot.hasError ||
                          snapshot.data == null) {
                        return const Center(
                          child: Text(
                            'No fue posible cargar el soporte.',
                          ),
                        );
                      }

                      return InteractiveViewer(
                        minScale: 1,
                        maxScale: 5,
                        child: Center(
                          child: Image.memory(
                            snapshot.data!,
                            fit: BoxFit.contain,
                            errorBuilder: (context, error, stackTrace) {
                              return const Center(
                                child: Text(
                                  'La imagen no es válida.',
                                ),
                              );
                            },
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
      },
    );
  }

  Widget _botonSoporte(
      QueryDocumentSnapshot<Map<String, dynamic>> doc,
      ) {
    if (!_puedeVerSoportes) {
      return const SizedBox.shrink();
    }

    final tieneSoporte =
        (doc.data()['soporte_path'] ?? '')
            .toString()
            .isNotEmpty;

    final subiendo = _soportesSubiendo.contains(doc.id);

    if (subiendo) {
      return const SizedBox(
        width: 22,
        height: 22,
        child: CircularProgressIndicator(
          strokeWidth: 2,
        ),
      );
    }

    if (tieneSoporte) {
      return TextButton.icon(
        onPressed: () => _verSoporte(doc),
        icon: const Icon(
          Icons.image_outlined,
          size: 20,
        ),
        label: const Text('Ver soporte'),
        style: TextButton.styleFrom(
          foregroundColor: Colors.green.shade800,
        ),
      );
    }

    if (!_esMaster) {
      return const Text(
        'Sin soporte',
        style: TextStyle(
          color: Colors.grey,
          fontSize: 12,
        ),
      );
    }

    return TextButton.icon(
      onPressed: () => _subirSoporte(doc),
      icon: const Icon(
        Icons.upload_file,
        size: 20,
      ),
      label: const Text('Subir soporte'),
      style: TextButton.styleFrom(
        foregroundColor: Colors.blue.shade800,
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
            _fechaColombia(_fechaRegistro(a.data()));

            final fechaB =
            _fechaColombia(_fechaRegistro(b.data()));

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
                      '${pagos.where((doc) => doc.data()['tipo'] != 'cortesia').length}',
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