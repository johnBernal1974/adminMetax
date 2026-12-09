import 'dart:convert';
import 'dart:html' as html;

import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:file_picker/file_picker.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../common/main_layout.dart';
import '../../providers/operador_provider.dart';
import 'package:excel/excel.dart' as excel;

class GastosPage extends StatefulWidget {
  const GastosPage({super.key});

  @override
  State<GastosPage> createState() => _GastosPageState();
}

class _GastosPageState extends State<GastosPage> {
  final FirebaseFunctions _functions =
      FirebaseFunctions.instanceFor(region: 'us-central1');

  final NumberFormat _formatoMoneda = NumberFormat.currency(
    locale: 'es_CO',
    symbol: '\$',
    decimalDigits: 0,
    customPattern: '¤#,##0',
  );

  final List<String> _meses = [
    'Enero',
    'Febrero',
    'Marzo',
    'Abril',
    'Mayo',
    'Junio',
    'Julio',
    'Agosto',
    'Septiembre',
    'Octubre',
    'Noviembre',
    'Diciembre',
  ];

  late int _mes;
  late int _anio;

  List<Map<String, dynamic>> _gastos = [];

  num _total = 0;

  bool _cargando = true;
  bool _procesando = false;

  String? _error;

  int _consultaId = 0;

  bool get _esMaster {
    final operador = context.read<OperadorProvider>();

    return operador.activoActual && operador.rolActual == 'Master';
  }

  DateTime _ahoraColombia() {
    return DateTime.now().toUtc().subtract(const Duration(hours: 5));
  }

  @override
  void initState() {
    super.initState();

    final ahora = _ahoraColombia();

    _mes = ahora.month;
    _anio = ahora.year;

    _consultarGastos();
  }

  String _moneda(dynamic valor) {
    return _formatoMoneda.format(
      valor is num ? valor : 0,
    );
  }

  DateTime _fechaDesdeMillis(dynamic valor) {
    return DateTime.fromMillisecondsSinceEpoch(
      (valor as num).toInt(),
      isUtc: true,
    ).subtract(const Duration(hours: 5));
  }

  String _formatearFecha(dynamic valor) {
    if (valor is! num) return 'Sin fecha';

    return DateFormat('dd/MM/yyyy').format(
      _fechaDesdeMillis(valor),
    );
  }

  void _mensaje(String mensaje) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(mensaje)),
    );
  }

  String _mensajeError(Object error) {
    if (error is FirebaseFunctionsException) {
      return error.message ?? 'No fue posible completar la operación.';
    }

    return 'No fue posible completar la operación.';
  }

  Future<void> _consultarGastos() async {
    final consultaId = ++_consultaId;

    setState(() {
      _cargando = true;
      _error = null;
      _gastos = [];
      _total = 0;
    });

    try {
      final resultado = await _functions.httpsCallable('consultarGastos').call({
        'mes': _mes,
        'anio': _anio,
      });

      final datos = Map<String, dynamic>.from(
        resultado.data as Map,
      );

      final gastos = (datos['gastos'] as List)
          .map(
            (gasto) => Map<String, dynamic>.from(
              gasto as Map,
            ),
          )
          .toList();

      if (!mounted || consultaId != _consultaId) {
        return;
      }

      setState(() {
        _gastos = gastos;
        _total = datos['total'] as num;
      });
    } catch (e) {
      debugPrint('Error consultando gastos: $e');

      if (!mounted || consultaId != _consultaId) {
        return;
      }

      setState(() {
        _error = _mensajeError(e);
      });
    } finally {
      if (mounted && consultaId == _consultaId) {
        setState(() {
          _cargando = false;
        });
      }
    }
  }

  // ==================================================
  // REGISTRAR Y EDITAR GASTOS
  // ==================================================

  Future<void> _mostrarFormulario({
    Map<String, dynamic>? gasto,
  }) async {
    if (!_esMaster || _procesando) return;

    final editando = gasto != null;

    final operacionId =
        FirebaseFirestore.instance.collection('Gastos').doc().id;

    final conceptoController = TextEditingController(
      text: gasto?['concepto']?.toString() ?? '',
    );

    final valorController = TextEditingController(
      text: gasto?['valor']?.toString() ?? '',
    );

    DateTime fecha =
        editando ? _fechaDesdeMillis(gasto!['fecha_gasto']) : _ahoraColombia();

    final formKey = GlobalKey<FormState>();

    bool guardando = false;

    String? errorFormulario;

    final guardado = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return PopScope(
              canPop: !guardando,
              child: AlertDialog(
                title: Text(
                  editando ? 'Editar gasto' : 'Registrar gasto',
                ),
                content: SizedBox(
                  width: 450,
                  child: SingleChildScrollView(
                    child: Form(
                      key: formKey,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          OutlinedButton.icon(
                            icon: const Icon(
                              Icons.calendar_today,
                            ),
                            label: Text(
                              DateFormat('dd/MM/yyyy').format(fecha),
                            ),
                            onPressed: guardando
                                ? null
                                : () async {
                                    final seleccionada = await showDatePicker(
                                      context: context,
                                      initialDate: DateTime(
                                        fecha.year,
                                        fecha.month,
                                        fecha.day,
                                      ),
                                      firstDate: DateTime(2000),
                                      lastDate: DateTime(
                                        2100,
                                        12,
                                        31,
                                      ),
                                    );

                                    if (seleccionada != null &&
                                        context.mounted) {
                                      setDialogState(() {
                                        fecha = seleccionada;
                                      });
                                    }
                                  },
                          ),
                          const SizedBox(height: 16),
                          TextFormField(
                            controller: conceptoController,
                            enabled: !guardando,
                            maxLength: 300,
                            maxLines: 2,
                            decoration: const InputDecoration(
                              labelText: 'Concepto',
                              border: OutlineInputBorder(),
                            ),
                            validator: (value) {
                              if (value == null || value.trim().isEmpty) {
                                return 'Ingrese el concepto.';
                              }

                              return null;
                            },
                          ),
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: valorController,
                            enabled: !guardando,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Valor del gasto',
                              prefixText: '\$ ',
                              border: OutlineInputBorder(),
                            ),
                            validator: (value) {
                              final valor = int.tryParse(
                                value?.trim() ?? '',
                              );

                              if (valor == null ||
                                  valor <= 0 ||
                                  valor > 9007199254740991) {
                                return 'Ingrese un valor válido.';
                              }

                              return null;
                            },
                          ),
                          if (!editando) ...[
                            const SizedBox(height: 16),
                            const Text(
                              'El soporte es opcional. '
                              'Puede adjuntarlo después '
                              'de guardar el gasto.',
                              style: TextStyle(
                                color: Colors.grey,
                              ),
                            ),
                          ],
                          if (errorFormulario != null) ...[
                            const SizedBox(height: 12),
                            Text(
                              errorFormulario!,
                              style: const TextStyle(
                                color: Colors.red,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: guardando
                        ? null
                        : () {
                            Navigator.pop(
                              dialogContext,
                              false,
                            );
                          },
                    child: const Text('Cancelar'),
                  ),
                  ElevatedButton(
                    onPressed: guardando
                        ? null
                        : () async {
                            if (!formKey.currentState!.validate()) {
                              return;
                            }

                            setDialogState(() {
                              guardando = true;
                              errorFormulario = null;
                            });

                            try {
                              final datos = {
                                'concepto': conceptoController.text.trim(),
                                'valor': int.parse(
                                  valorController.text.trim(),
                                ),
                                'fechaGasto':
                                    DateFormat('yyyy-MM-dd').format(fecha),
                                if (editando)
                                  'gastoId': gasto!['id']
                                else
                                  'operacionId': operacionId,
                              };

                              await _functions
                                  .httpsCallable(
                                    editando ? 'editarGasto' : 'registrarGasto',
                                  )
                                  .call(datos);

                              if (!dialogContext.mounted) {
                                return;
                              }

                              Navigator.pop(
                                dialogContext,
                                true,
                              );
                            } catch (e) {
                              if (!dialogContext.mounted) {
                                return;
                              }

                              setDialogState(() {
                                guardando = false;
                                errorFormulario = _mensajeError(e);
                              });
                            }
                          },
                    child: guardando
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                            ),
                          )
                        : const Text('Guardar'),
                  ),
                ],
              ),
            );
          },
        );
      },
    );

    conceptoController.dispose();
    valorController.dispose();

    if (guardado == true && mounted) {
      _mensaje(
        editando
            ? 'Gasto actualizado correctamente.'
            : 'Gasto registrado correctamente.',
      );

      setState(() {
        _mes = fecha.month;
        _anio = fecha.year;
      });

      await _consultarGastos();
    }
  }

  // ==================================================
  // ADJUNTAR O REEMPLAZAR SOPORTE
  // ==================================================

  Future<void> _adjuntarSoporte(
    Map<String, dynamic> gasto,
  ) async {
    if (!_esMaster || _procesando) return;

    setState(() {
      _procesando = true;
    });

    try {
      if (gasto['tiene_soporte'] == true) {
        final confirmar = await showDialog<bool>(
          context: context,
          builder: (context) {
            return AlertDialog(
              title: const Text('Reemplazar soporte'),
              content: const Text(
                'El nuevo archivo reemplazará '
                'el soporte actual. ¿Desea continuar?',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('Cancelar'),
                ),
                ElevatedButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: const Text('Reemplazar'),
                ),
              ],
            );
          },
        );

        if (confirmar != true || !mounted) return;
      }

      final resultado = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: [
          'pdf',
          'jpg',
          'jpeg',
          'png',
        ],
        allowMultiple: false,
        withData: true,
      );

      if (resultado == null || !mounted) return;

      final archivo = resultado.files.single;

      if (archivo.size > 5 * 1024 * 1024) {
        _mensaje('El archivo no puede superar los 5 MB.');
        return;
      }

      final bytes = archivo.bytes;

      if (bytes == null || bytes.isEmpty) {
        _mensaje('No fue posible leer el archivo.');
        return;
      }

      await _functions
          .httpsCallable(
        'adjuntarSoporteGasto',
        options: HttpsCallableOptions(
          timeout: const Duration(seconds: 120),
        ),
      )
          .call({
        'gastoId': gasto['id'],
        'nombreArchivo': archivo.name,
        'archivoBase64': base64Encode(bytes),
      });

      if (!mounted) return;

      _mensaje('Soporte guardado correctamente.');

      await _consultarGastos();
    } catch (e) {
      debugPrint('Error adjuntando soporte: $e');

      _mensaje(_mensajeError(e));
    } finally {
      if (mounted) {
        setState(() {
          _procesando = false;
        });
      }
    }
  }

  Future<void> _verSoporte(
    Map<String, dynamic> gasto,
  ) async {
    if (_procesando) return;

    final ventana = html.window.open(
      'about:blank',
      '_blank',
    );

    setState(() {
      _procesando = true;
    });

    String? url;

    try {
      final resultado = await _functions
          .httpsCallable(
        'consultarSoporteGasto',
        options: HttpsCallableOptions(
          timeout: const Duration(seconds: 120),
        ),
      )
          .call({
        'gastoId': gasto['id'],
      });

      if (!mounted) {
        ventana.close();
        return;
      }

      final datos = Map<String, dynamic>.from(
        resultado.data as Map,
      );

      final contentType = datos['contentType']?.toString() ?? '';

      const formatosPermitidos = [
        'application/pdf',
        'image/jpeg',
        'image/png',
      ];

      if (!formatosPermitidos.contains(contentType)) {
        throw Exception('Formato no permitido.');
      }

      final bytes = base64Decode(
        datos['archivoBase64'] as String,
      );

      final blob = html.Blob(
        [bytes],
        contentType,
      );

      url = html.Url.createObjectUrlFromBlob(blob);

      ventana.location.href = url;

      final urlTemporal = url;

      Future<void>.delayed(
        const Duration(minutes: 5),
        () => html.Url.revokeObjectUrl(urlTemporal),
      );
    } catch (e) {
      ventana.close();

      if (url != null) {
        html.Url.revokeObjectUrl(url);
      }

      debugPrint('Error visualizando soporte: $e');

      _mensaje(_mensajeError(e));
    } finally {
      if (mounted) {
        setState(() {
          _procesando = false;
        });
      }
    }
  }

  // ==================================================
  // DESCARGAR SOPORTE
  // ==================================================

  Future<void> _descargarSoporte(
    Map<String, dynamic> gasto,
  ) async {
    if (_procesando) return;

    setState(() {
      _procesando = true;
    });

    try {
      final resultado = await _functions
          .httpsCallable(
        'consultarSoporteGasto',
        options: HttpsCallableOptions(
          timeout: const Duration(seconds: 120),
        ),
      )
          .call({
        'gastoId': gasto['id'],
      });

      if (!mounted) return;

      final datos = Map<String, dynamic>.from(
        resultado.data as Map,
      );

      final bytes = base64Decode(
        datos['archivoBase64'] as String,
      );

      final blob = html.Blob(
        [bytes],
        datos['contentType']?.toString() ?? 'application/octet-stream',
      );

      final url = html.Url.createObjectUrlFromBlob(blob);

      final anchor = html.AnchorElement(href: url)
        ..download = datos['nombreArchivo']?.toString() ?? 'soporte'
        ..style.display = 'none';

      html.document.body?.append(anchor);

      anchor.click();
      anchor.remove();

      Future<void>.delayed(
        const Duration(seconds: 10),
        () => html.Url.revokeObjectUrl(url),
      );
    } catch (e) {
      debugPrint('Error descargando soporte: $e');

      _mensaje(_mensajeError(e));
    } finally {
      if (mounted) {
        setState(() {
          _procesando = false;
        });
      }
    }
  }

  // ==================================================
  // TARJETAS DE RESUMEN
  // ==================================================

  Widget _tarjetaResumen({
    required String titulo,
    required String valor,
    required IconData icono,
    required Color color,
  }) {
    final tema = Theme.of(context);

    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: tema.colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: tema.dividerColor.withOpacity(0.15),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  titulo,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: tema.colorScheme.onSurface.withOpacity(0.75),
                  ),
                ),
              ),
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: color.withOpacity(0.10),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  icono,
                  color: color,
                  size: 23,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            valor,
            style: TextStyle(
              fontSize: 32,
              fontWeight: FontWeight.w800,
              letterSpacing: -1,
              color: color,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '${_meses[_mes - 1]} $_anio',
            style: TextStyle(
              fontSize: 12,
              color: tema.colorScheme.onSurface.withOpacity(0.60),
            ),
          ),
        ],
      ),
    );
  }

  Widget _resumen() {
    final sinSoporte = _gastos
        .where(
          (gasto) => gasto['tiene_soporte'] != true,
        )
        .length;

    return LayoutBuilder(
      builder: (context, constraints) {
        final ancho = constraints.maxWidth;

        final anchoTarjeta = ancho >= 900 ? (ancho - 24) / 3 : ancho;

        return Wrap(
          spacing: 12,
          runSpacing: 8,
          children: [
            SizedBox(
              width: anchoTarjeta,
              child: _tarjetaResumen(
                titulo: 'Total gastos del mes',
                valor: _moneda(_total),
                icono: Icons.account_balance_wallet,
                color: Colors.red.shade700,
              ),
            ),
            SizedBox(
              width: anchoTarjeta,
              child: _tarjetaResumen(
                titulo: 'Gastos registrados',
                valor: '${_gastos.length}',
                icono: Icons.receipt_long,
                color: Colors.blue.shade700,
              ),
            ),
            SizedBox(
              width: anchoTarjeta,
              child: _tarjetaResumen(
                titulo: 'Pendientes de soporte',
                valor: '$sinSoporte',
                icono: Icons.description_outlined,
                color: Colors.orange.shade800,
              ),
            ),
          ],
        );
      },
    );
  }

  // ==================================================
// EXPORTAR GASTOS A EXCEL
// ==================================================

  Future<void> _exportarExcel() async {
    if (_procesando || _cargando || _gastos.isEmpty) {
      return;
    }

    setState(() {
      _procesando = true;
    });

    try {
      final libro = excel.Excel.createExcel();

      final hoja = libro['Gastos'];

      libro.setDefaultSheet('Gastos');

      if (libro.sheets.containsKey('Sheet1')) {
        libro.delete('Sheet1');
      }

      hoja.appendRow([
        excel.TextCellValue('META X - INFORME DE GASTOS'),
      ]);

      hoja.appendRow([
        excel.TextCellValue(
          '${_meses[_mes - 1]} $_anio',
        ),
      ]);

      hoja.appendRow([
        excel.TextCellValue(''),
      ]);

      hoja.appendRow([
        excel.TextCellValue('Fecha'),
        excel.TextCellValue('Concepto'),
        excel.TextCellValue('Valor (COP)'),
        excel.TextCellValue('Estado del soporte'),
        excel.TextCellValue('Archivo de soporte'),
        excel.TextCellValue('Registrado por'),
      ]);

      final estiloEncabezado = excel.CellStyle(
        bold: true,
        backgroundColorHex: excel.ExcelColor.fromHexString(
          '#FFD600',
        ),
        fontColorHex: excel.ExcelColor.fromHexString(
          '#000000',
        ),
      );

      for (int columna = 0; columna < 6; columna++) {
        hoja
            .cell(
              excel.CellIndex.indexByColumnRow(
                columnIndex: columna,
                rowIndex: 3,
              ),
            )
            .cellStyle = estiloEncabezado;
      }

      for (final gasto in _gastos) {
        hoja.appendRow([
          excel.TextCellValue(
            _formatearFecha(gasto['fecha_gasto']),
          ),
          excel.TextCellValue(
            gasto['concepto']?.toString() ?? '',
          ),
          excel.IntCellValue(
            (gasto['valor'] as num).toInt(),
          ),
          excel.TextCellValue(
            gasto['tiene_soporte'] == true ? 'Con soporte' : 'Sin soporte',
          ),
          excel.TextCellValue(
            gasto['soporte_nombre']?.toString() ?? '',
          ),
          excel.TextCellValue(
            gasto['registrado_por_nombre']?.toString() ?? '',
          ),
        ]);
      }

      hoja.appendRow([
        excel.TextCellValue(''),
      ]);

      hoja.appendRow([
        excel.TextCellValue(''),
        excel.TextCellValue('TOTAL GASTOS'),
        excel.IntCellValue(_total.toInt()),
      ]);

      final filaTotal = _gastos.length + 5;

      for (int columna = 1; columna <= 2; columna++) {
        hoja
            .cell(
              excel.CellIndex.indexByColumnRow(
                columnIndex: columna,
                rowIndex: filaTotal,
              ),
            )
            .cellStyle = estiloEncabezado;
      }

      hoja.appendRow([
        excel.TextCellValue('Cantidad de gastos'),
        excel.IntCellValue(_gastos.length),
      ]);

      hoja.appendRow([
        excel.TextCellValue('Pendientes de soporte'),
        excel.IntCellValue(
          _gastos
              .where(
                (gasto) => gasto['tiene_soporte'] != true,
              )
              .length,
        ),
      ]);

      hoja.setColumnWidth(0, 16);
      hoja.setColumnWidth(1, 50);
      hoja.setColumnWidth(2, 20);
      hoja.setColumnWidth(3, 24);
      hoja.setColumnWidth(4, 40);
      hoja.setColumnWidth(5, 35);

      final bytes = libro.encode();

      if (bytes == null || bytes.isEmpty) {
        throw Exception('No fue posible generar el Excel.');
      }

      final blob = html.Blob(
        [bytes],
        'application/vnd.openxmlformats-officedocument'
        '.spreadsheetml.sheet',
      );

      final url = html.Url.createObjectUrlFromBlob(blob);

      final mesArchivo = _mes.toString().padLeft(2, '0');

      final anchor = html.AnchorElement(href: url)
        ..download = 'MetaX_Gastos_${_anio}_$mesArchivo.xlsx'
        ..style.display = 'none';

      html.document.body?.append(anchor);

      anchor.click();
      anchor.remove();

      Future<void>.delayed(
        const Duration(seconds: 10),
        () => html.Url.revokeObjectUrl(url),
      );

      _mensaje('Informe de gastos generado correctamente.');
    } catch (e) {
      debugPrint('Error exportando gastos: $e');

      _mensaje('No fue posible generar el archivo Excel.');
    } finally {
      if (mounted) {
        setState(() {
          _procesando = false;
        });
      }
    }
  }

  Widget _encabezado(bool esMaster) {
    final tema = Theme.of(context);

    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 20,
      runSpacing: 16,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Control de gastos',
              style: TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.8,
                color: tema.colorScheme.onSurface,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Gestiona y consulta los gastos operativos de Meta X.',
              style: TextStyle(
                fontSize: 14,
                color: tema.colorScheme.onSurface.withOpacity(0.65),
              ),
            ),
          ],
        ),
        if (esMaster)
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFFFB800),
              foregroundColor: Colors.black,
              elevation: 0,
              padding: const EdgeInsets.symmetric(
                horizontal: 24,
                vertical: 20,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onPressed:
                _procesando || _cargando ? null : () => _mostrarFormulario(),
            icon: const Icon(Icons.add, size: 22),
            label: const Text(
              'Registrar gasto',
              style: TextStyle(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
      ],
    );
  }

  // ==================================================
  // FILTROS
  // ==================================================

  Widget _filtros(bool esMaster) {
    final anioActual = _ahoraColombia().year;

    final ultimoAnio = anioActual + 1 > _anio ? anioActual + 1 : _anio;

    return Wrap(
      spacing: 12,
      runSpacing: 12,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        SizedBox(
          width: 170,
          child: DropdownButtonFormField<int>(
            value: _mes,
            decoration: const InputDecoration(
              labelText: 'Mes',
              border: OutlineInputBorder(),
              isDense: true,
            ),
            items: List.generate(
              12,
              (index) => DropdownMenuItem<int>(
                value: index + 1,
                child: Text(_meses[index]),
              ),
            ),
            onChanged: _procesando
                ? null
                : (value) {
                    if (value == null) return;

                    setState(() {
                      _mes = value;
                    });

                    _consultarGastos();
                  },
          ),
        ),
        SizedBox(
          width: 120,
          child: DropdownButtonFormField<int>(
            value: _anio,
            decoration: const InputDecoration(
              labelText: 'Año',
              border: OutlineInputBorder(),
              isDense: true,
            ),
            items: List.generate(
              ultimoAnio - 2000 + 1,
              (index) {
                final anio = ultimoAnio - index;

                return DropdownMenuItem<int>(
                  value: anio,
                  child: Text('$anio'),
                );
              },
            ),
            onChanged: _procesando
                ? null
                : (value) {
                    if (value == null) return;

                    setState(() {
                      _anio = value;
                    });

                    _consultarGastos();
                  },
          ),
        ),
        IconButton(
          tooltip: 'Actualizar gastos',
          onPressed: _cargando || _procesando ? null : _consultarGastos,
          icon: const Icon(Icons.refresh),
        ),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            foregroundColor: Colors.green.shade700,
            padding: const EdgeInsets.symmetric(
              horizontal: 20,
              vertical: 16,
            ),
          ),
          onPressed: _procesando || _cargando || _gastos.isEmpty
              ? null
              : _exportarExcel,
          icon: const Icon(Icons.table_chart_outlined),
          label: const Text('Exportar Excel'),
        ),
      ],
    );
  }

  // ==================================================
  // ACCIONES Y ESTADO DEL SOPORTE
  // ==================================================

  Widget _estadoSoporte(Map<String, dynamic> gasto) {
    final tieneSoporte = gasto['tiene_soporte'] == true;

    final color = tieneSoporte ? Colors.green.shade700 : Colors.orange.shade800;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          tieneSoporte ? Icons.check_circle_outline : Icons.pending_outlined,
          size: 18,
          color: color,
        ),
        const SizedBox(width: 5),
        Text(
          tieneSoporte ? 'Con soporte' : 'Sin soporte',
          style: TextStyle(color: color),
        ),
      ],
    );
  }

  Widget _acciones(
    Map<String, dynamic> gasto,
    bool esMaster,
  ) {
    final tieneSoporte = gasto['tiene_soporte'] == true;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (tieneSoporte)
          IconButton(
            tooltip: 'Ver soporte',
            icon: const Icon(
              Icons.visibility_outlined,
              color: Colors.blue,
            ),
            onPressed: _procesando ? null : () => _verSoporte(gasto),
          ),
        if (tieneSoporte)
          IconButton(
            tooltip: 'Descargar soporte',
            icon: const Icon(
              Icons.download,
              color: Colors.blue,
            ),
            onPressed: _procesando ? null : () => _descargarSoporte(gasto),
          ),
        if (esMaster) ...[
          IconButton(
            tooltip: tieneSoporte ? 'Reemplazar soporte' : 'Adjuntar soporte',
            icon: const Icon(
              Icons.attach_file,
              color: Colors.green,
            ),
            onPressed: _procesando ? null : () => _adjuntarSoporte(gasto),
          ),
          IconButton(
            tooltip: 'Editar gasto',
            icon: Icon(
              Icons.edit_outlined,
              color: Colors.orange.shade800,
            ),
            onPressed:
                _procesando ? null : () => _mostrarFormulario(gasto: gasto),
          ),
        ],
      ],
    );
  }

  // ==================================================
  // TABLA PARA COMPUTADORES
  // ==================================================

  Widget _tablaGastos(bool esMaster) {
    return LayoutBuilder(
      builder: (context, constraints) {
        return Card(
          elevation: 1,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minWidth: constraints.maxWidth - 8,
              ),
              child: DataTable(
                headingRowColor: MaterialStateProperty.all(
                  Colors.grey.shade100,
                ),
                columns: const [
                  DataColumn(label: Text('Fecha')),
                  DataColumn(label: Text('Concepto')),
                  DataColumn(
                    label: Text('Valor'),
                    numeric: true,
                  ),
                  DataColumn(label: Text('Soporte')),
                  DataColumn(
                    label: Text('Registrado por'),
                  ),
                  DataColumn(label: Text('Acciones')),
                ],
                rows: _gastos.map((gasto) {
                  return DataRow(
                    cells: [
                      DataCell(
                        Text(
                          _formatearFecha(
                            gasto['fecha_gasto'],
                          ),
                        ),
                      ),
                      DataCell(
                        ConstrainedBox(
                          constraints: const BoxConstraints(
                            maxWidth: 300,
                          ),
                          child: Tooltip(
                            message: gasto['concepto'] ?? '',
                            child: Text(
                              gasto['concepto'] ?? '',
                              overflow: TextOverflow.ellipsis,
                              maxLines: 2,
                            ),
                          ),
                        ),
                      ),
                      DataCell(
                        Text(
                          _moneda(gasto['valor']),
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      DataCell(_estadoSoporte(gasto)),
                      DataCell(
                        Text(
                          gasto['registrado_por_nombre'] ?? '',
                        ),
                      ),
                      DataCell(
                        _acciones(gasto, esMaster),
                      ),
                    ],
                  );
                }).toList(),
              ),
            ),
          ),
        );
      },
    );
  }

  // ==================================================
  // TARJETAS PARA CELULARES
  // ==================================================

  Widget _tarjetaGasto(
    Map<String, dynamic> gasto,
    bool esMaster,
  ) {
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              gasto['concepto'] ?? '',
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              _moneda(gasto['valor']),
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.bold,
                color: Colors.red.shade700,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Fecha: ${_formatearFecha(gasto['fecha_gasto'])}',
            ),
            Text(
              'Registrado por: '
              '${gasto['registrado_por_nombre'] ?? ''}',
            ),
            const Divider(),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              children: [
                _estadoSoporte(gasto),
                _acciones(gasto, esMaster),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ==================================================
  // PANTALLA PRINCIPAL
  // ==================================================

  @override
  Widget build(BuildContext context) {
    final operador = context.watch<OperadorProvider>();

    final rol = operador.rolActual;

    final esMaster = operador.activoActual && rol == 'Master';

    final autorizado =
        operador.activoActual && (rol == 'Master' || rol == 'contador');

    return MainLayout(
      pageTitle: 'Gestión de gastos',
      content: !autorizado
          ? const Center(
              child: Text(
                'No tiene permisos para acceder.',
              ),
            )
          : LayoutBuilder(
              builder: (context, constraints) {
                final esMovil = constraints.maxWidth < 800;

                return SizedBox(
                  height: constraints.maxHeight,
                  width: double.infinity,
                  child: SingleChildScrollView(
                    padding: EdgeInsets.all(
                      esMovil ? 12 : 24,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _encabezado(esMaster),
                        const SizedBox(height: 28),
                        _filtros(esMaster),
                        const SizedBox(height: 24),
                        if (_procesando) const LinearProgressIndicator(),
                        if (_cargando)
                          const Padding(
                            padding: EdgeInsets.all(40),
                            child: Center(
                              child: CircularProgressIndicator(),
                            ),
                          )
                        else if (_error != null)
                          Padding(
                            padding: const EdgeInsets.all(30),
                            child: Center(
                              child: Text(
                                _error!,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: Colors.red,
                                ),
                              ),
                            ),
                          )
                        else ...[
                          _resumen(),
                          const SizedBox(height: 20),
                          Text(
                            'Gastos de '
                            '${_meses[_mes - 1]} $_anio',
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 12),
                          if (_gastos.isEmpty)
                            const Card(
                              child: Padding(
                                padding: EdgeInsets.all(40),
                                child: Column(
                                  children: [
                                    Icon(
                                      Icons.receipt_long,
                                      size: 45,
                                      color: Colors.grey,
                                    ),
                                    SizedBox(height: 12),
                                    Text(
                                      'No hay gastos registrados '
                                      'en este período.',
                                      textAlign: TextAlign.center,
                                    ),
                                  ],
                                ),
                              ),
                            )
                          else if (esMovil)
                            ..._gastos.map(
                              (gasto) => _tarjetaGasto(
                                gasto,
                                esMaster,
                              ),
                            )
                          else
                            _tablaGastos(esMaster),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }
}
