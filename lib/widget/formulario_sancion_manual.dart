import 'dart:math';

import 'package:flutter/material.dart';
import 'package:cloud_functions/cloud_functions.dart';

class FormularioSancionManual extends StatefulWidget {
  final String conductorId;
  final String nombreConductor;

  const FormularioSancionManual({
    super.key,
    required this.conductorId,
    required this.nombreConductor,
  });

  static Future<bool?> mostrar(
      BuildContext context, {
        required String conductorId,
        required String nombreConductor,
      }) {
    return showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => FormularioSancionManual(
        conductorId: conductorId,
        nombreConductor: nombreConductor,
      ),
    );
  }

  @override
  State<FormularioSancionManual> createState() =>
      _FormularioSancionManualState();
}

class _FormularioSancionManualState
    extends State<FormularioSancionManual> {
  final _formKey = GlobalKey<FormState>();

  final _horasController = TextEditingController();
  final _comentariosController = TextEditingController();
  final _otroMotivoController = TextEditingController();

  static const Map<String, int?> _motivos = {
    'Abandono del servicio': 12,
    'Reportar puerta en sitio equivocado': 3,
    'Recoger un usuario sin tener asignado el servicio': 12,
    'Otro motivo': null,
  };

  String? _motivoSeleccionado;
  String? _solicitudId;
  Map<String, dynamic>? _solicitudEnviada;

  bool _procesando = false;
  bool _resultadoIncierto = false;

  String? _mensajeError;

  @override
  void dispose() {
    _horasController.dispose();
    _comentariosController.dispose();
    _otroMotivoController.dispose();
    super.dispose();
  }

  String _generarSolicitudId() {
    final random = Random.secure();

    final codigo = List.generate(
      16,
          (_) => random.nextInt(256)
          .toRadixString(16)
          .padLeft(2, '0'),
    ).join();

    return 'admin_$codigo';
  }

  void _seleccionarMotivo(String? motivo) {
    setState(() {
      _motivoSeleccionado = motivo;
      _mensajeError = null;

      final horas = _motivos[motivo];

      _horasController.text =
      horas == null ? '' : horas.toString();

      _otroMotivoController.clear();
    });
  }

  double? _obtenerHoras() {
    return double.tryParse(
      _horasController.text.trim().replaceAll(',', '.'),
    );
  }

  String _obtenerMotivo() {
    if (_motivoSeleccionado == 'Otro motivo') {
      return _otroMotivoController.text.trim();
    }

    return _motivoSeleccionado ?? '';
  }

  Future<void> _confirmarYAplicar() async {
    if (_procesando) return;

    if (!_resultadoIncierto) {
      if (!_formKey.currentState!.validate()) return;
    }

    setState(() {
      _procesando = true;
      _mensajeError = null;
    });

    try {
      if (!_resultadoIncierto) {
        final motivo = _obtenerMotivo();
        final horas = _obtenerHoras()!;
        final comentarios =
        _comentariosController.text.trim();

        final confirmar = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Confirmar sanción'),
            content: Text(
              'Conductor: ${widget.nombreConductor}\n\n'
                  'Motivo: $motivo\n'
                  'Duración: $horas horas\n\n'
                  'Si el conductor está en servicio, '
                  'la sanción se aplicará al finalizarlo. '
                  'De lo contrario, será inmediata.\n\n'
                  '¿Confirmas la aplicación de esta sanción?',
            ),
            actions: [
              TextButton(
                onPressed: () =>
                    Navigator.pop(dialogContext, false),
                child: const Text('Volver'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.red.shade700,
                  foregroundColor: Colors.white,
                ),
                onPressed: () =>
                    Navigator.pop(dialogContext, true),
                child: const Text('Confirmar sanción'),
              ),
            ],
          ),
        );

        if (!mounted || confirmar != true) return;

        _solicitudId = _generarSolicitudId();

        _solicitudEnviada = {
          'conductorId': widget.conductorId,
          'motivo': motivo,
          'comentarios': comentarios,
          'horasSancion': horas,
          'solicitudId': _solicitudId,
        };
      }

      debugPrint(
        '[DISCIPLINA][ADMIN] Enviando sanción manual.',
      );

      final callable = FirebaseFunctions.instanceFor(
        region: 'us-central1',
      ).httpsCallable('aplicarSancionManual');

      final resultado = await callable.call(
        _solicitudEnviada!,
      );

      final datos = Map<String, dynamic>.from(
        resultado.data as Map,
      );

      if (datos['registrada'] != true) {
        throw StateError(
          'No se pudo confirmar el registro.',
        );
      }

      final pendiente = datos['pendiente'] == true;
      final aplicada = datos['sancionAplicada'] == true;

      if (!pendiente && !aplicada) {
        throw StateError(
          'Estado de sanción no confirmado.',
        );
      }

      debugPrint(
        '[DISCIPLINA][ADMIN] Sanción registrada. '
            'Pendiente: $pendiente.',
      );

      if (!mounted) return;

      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => AlertDialog(
          icon: Icon(
            pendiente
                ? Icons.schedule
                : Icons.check_circle_outline,
            color: pendiente
                ? Colors.orange.shade700
                : Colors.green.shade700,
            size: 48,
          ),
          title: Text(
            pendiente
                ? 'Sanción pendiente'
                : 'Sanción aplicada',
          ),
          content: Text(
            pendiente
                ? 'La sanción quedó registrada y se '
                'aplicará cuando el conductor '
                'finalice su servicio.'
                : 'La sanción fue registrada y '
                'aplicada correctamente.',
            textAlign: TextAlign.center,
          ),
          actions: [
            TextButton(
              onPressed: () =>
                  Navigator.pop(dialogContext),
              child: const Text('Aceptar'),
            ),
          ],
        ),
      );

      if (!mounted) return;

      Navigator.pop(context, true);
    } on FirebaseFunctionsException catch (e) {
      debugPrint(
        '[DISCIPLINA][ADMIN] Error: ${e.code}',
      );

      if (!mounted) return;

      final rechazoConfirmado = [
        'invalid-argument',
        'permission-denied',
        'unauthenticated',
        'not-found',
        'failed-precondition',
        'already-exists',
      ].contains(e.code);

      setState(() {
        if (rechazoConfirmado && !_resultadoIncierto) {
          _solicitudId = null;
          _solicitudEnviada = null;

          _mensajeError =
              e.message ?? 'La sanción fue rechazada.';
        } else {
          _resultadoIncierto = true;

          _mensajeError =
          'No fue posible confirmar el resultado. '
              'Verifica la misma solicitud para evitar '
              'registrar una sanción duplicada.';
        }
      });
    } catch (e) {
      debugPrint(
        '[DISCIPLINA][ADMIN] Resultado no confirmado.',
      );

      if (!mounted) return;

      setState(() {
        _resultadoIncierto =
            _solicitudEnviada != null;

        _mensajeError =
        'No fue posible confirmar la operación.';
      });
    } finally {
      if (mounted) {
        setState(() {
          _procesando = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bloqueado =
        _procesando || _resultadoIncierto;

    return PopScope(
      canPop: !_procesando && !_resultadoIncierto,
      child: AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
        ),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.red.shade50,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                Icons.gavel,
                color: Colors.red.shade700,
              ),
            ),
            const SizedBox(width: 12),
            const Expanded(
              child: Text(
                'Aplicar sanción manual',
                style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Form(
              key: _formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment:
                CrossAxisAlignment.start,
                children: [
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: Colors.grey.shade100,
                      borderRadius:
                      BorderRadius.circular(10),
                    ),
                    child: Column(
                      crossAxisAlignment:
                      CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'CONDUCTOR',
                          style: TextStyle(
                            fontSize: 11,
                            color: Colors.black54,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          widget.nombreConductor,
                          style: const TextStyle(
                            fontSize: 16,
                            color: Colors.black87,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),

                  DropdownButtonFormField<String>(
                    value: _motivoSeleccionado,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Motivo de la sanción',
                      border: OutlineInputBorder(),
                    ),
                    items: _motivos.keys.map((motivo) {
                      return DropdownMenuItem<String>(
                        value: motivo,
                        child: Text(
                          motivo,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13,
                          ),
                        ),
                      );
                    }).toList(),
                    onChanged: bloqueado
                        ? null
                        : _seleccionarMotivo,
                    validator: (value) {
                      if (value == null) {
                        return 'Selecciona un motivo.';
                      }
                      return null;
                    },
                  ),

                  if (_motivoSeleccionado ==
                      'Otro motivo') ...[
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _otroMotivoController,
                      enabled: !bloqueado,
                      decoration: const InputDecoration(
                        labelText: 'Especificar motivo',
                        border: OutlineInputBorder(),
                      ),
                      validator: (value) {
                        if (value == null ||
                            value.trim().isEmpty) {
                          return 'Especifica el motivo.';
                        }
                        return null;
                      },
                    ),
                  ],

                  const SizedBox(height: 16),

                  TextFormField(
                    controller: _horasController,
                    enabled: !bloqueado,
                    keyboardType:
                    const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Duración de la sanción',
                      suffixText: 'horas',
                      prefixIcon: Icon(Icons.schedule),
                      border: OutlineInputBorder(),
                    ),
                    validator: (_) {
                      final horas = _obtenerHoras();

                      if (horas == null ||
                          !horas.isFinite ||
                          horas <= 0) {
                        return 'Ingresa una duración válida.';
                      }

                      return null;
                    },
                  ),

                  const SizedBox(height: 16),

                  TextFormField(
                    controller: _comentariosController,
                    enabled: !bloqueado,
                    minLines: 3,
                    maxLines: 5,
                    decoration: const InputDecoration(
                      labelText: 'Comentarios',
                      hintText: 'Describe lo sucedido...',
                      alignLabelWithHint: true,
                      border: OutlineInputBorder(),
                    ),
                    validator: (value) {
                      if (value == null ||
                          value.trim().isEmpty) {
                        return 'Los comentarios son obligatorios.';
                      }

                      return null;
                    },
                  ),

                  const SizedBox(height: 16),

                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.blue.shade50,
                      borderRadius:
                      BorderRadius.circular(10),
                    ),
                    child: Row(
                      crossAxisAlignment:
                      CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.info_outline,
                          color: Colors.blue.shade700,
                          size: 20,
                        ),
                        const SizedBox(width: 10),
                        const Expanded(
                          child: Text(
                            'Si el conductor está en servicio, '
                                'la sanción quedará pendiente '
                                'hasta que lo finalice.',
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.black87,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  if (_mensajeError != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      _mensajeError!,
                      style: TextStyle(
                        color: Colors.red.shade700,
                        fontSize: 13,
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
            onPressed: bloqueado
                ? null
                : () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: Colors.red.shade700,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(
                horizontal: 18,
                vertical: 14,
              ),
            ),
            onPressed:
            _procesando ? null : _confirmarYAplicar,
            icon: _procesando
                ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2,
              ),
            )
                : const Icon(Icons.gavel, size: 18),
            label: Text(
              _procesando
                  ? 'Procesando...'
                  : _resultadoIncierto
                  ? 'Verificar solicitud'
                  : 'Aplicar sanción',
            ),
          ),
        ],
      ),
    );
  }
}