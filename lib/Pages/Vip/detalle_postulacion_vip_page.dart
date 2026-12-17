import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../providers/operador_provider.dart';

class DetallePostulacionVipPage extends StatefulWidget {
  final Map<String, dynamic> postulacion;

  const DetallePostulacionVipPage({
    super.key,
    required this.postulacion,
  });

  @override
  State<DetallePostulacionVipPage> createState() =>
      _DetallePostulacionVipPageState();
}

class _DetallePostulacionVipPageState extends State<DetallePostulacionVipPage> {
  final _functions = FirebaseFunctions.instanceFor(
    region: 'us-central1',
  );

  final _motivoController = TextEditingController();

  Map<String, dynamic>? _detalle;

  final Map<String, Uint8List> _fotos = {};

  bool _cargando = true;
  bool _procesando = false;
  bool _inspeccionAprobada = false;
  bool _cenefaInstalada = false;

  String? _error;

  static const _requisitos = {
    'aire_acondicionado': 'Aire acondicionado funcionando',
    'tapiceria': 'Tapicería en excelente estado',
    'exterior': 'Exterior en excelente estado',
    'interior': 'Interior limpio y bien conservado',
    'baul': 'Baúl disponible',
    'presentacion_personal': 'Buena presentación personal',
    'calidad_servicio': 'Compromiso con la calidad del servicio',
  };

  static const _tiposFotos = {
    'exterior_delantero': 'Exterior delantero',
    'exterior_trasero': 'Exterior trasero',
    'interior_delantero': 'Interior delantero',
    'interior_trasero': 'Interior trasero',
    'baul': 'Baúl',
  };

  String get _postulacionId => _texto(widget.postulacion['postulacion_id']);

  String get _estado => _texto(_detalle?['estado']);

  bool get _pendiente => _estado == 'pendiente';

  bool get _tienePermiso {
    final rol = (context.read<OperadorProvider>().rolActual ?? '').trim();

    return rol == 'Master' || rol == 'operadorFull';
  }

  bool get _puedeAprobar =>
      _pendiente &&
      !_procesando &&
      _inspeccionAprobada &&
      _cenefaInstalada &&
      widget.postulacion['vehiculo_activo'] == true;

  @override
  void initState() {
    super.initState();
    _cargarDetalle();
  }

  @override
  void dispose() {
    _motivoController.dispose();
    super.dispose();
  }

  String _texto(dynamic valor) {
    return (valor ?? '').toString().trim();
  }

  void _mostrarMensaje(String mensaje) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(mensaje)),
    );
  }

  // ======================================================
  // CONSULTAR DETALLE Y FOTOGRAFÍAS
  // ======================================================

  Future<void> _cargarDetalle() async {
    if (!mounted || !_tienePermiso) return;

    try {
      final respuesta = await _functions
          .httpsCallable(
        'obtenerDetallePostulacionVip',
        options: HttpsCallableOptions(
          timeout: const Duration(seconds: 75),
        ),
      )
          .call({
        'postulacion_id': _postulacionId,
      });

      final datos = Map<String, dynamic>.from(
        respuesta.data as Map,
      );

      final fotosRecibidas = Map<String, dynamic>.from(
        datos['fotos'] as Map,
      );

      final fotos = <String, Uint8List>{};

      for (final tipo in _tiposFotos.keys) {
        final contenido = fotosRecibidas[tipo];

        if (contenido is! String || contenido.isEmpty) {
          throw StateError('Fotografía no disponible');
        }

        fotos[tipo] = base64Decode(contenido);
      }

      // No conservar las fotografías duplicadas en Base64.
      datos.remove('fotos');

      if (!mounted || !_tienePermiso) return;

      setState(() {
        _detalle = datos;

        _fotos
          ..clear()
          ..addAll(fotos);

        _inspeccionAprobada = datos['inspeccion_aprobada'] == true;

        _cenefaInstalada = datos['cenefa_instalada'] == true;

        _cargando = false;
        _error = null;
      });
    } on FirebaseFunctionsException catch (error) {
      if (!mounted) return;

      setState(() {
        _cargando = false;
        _error = error.message ?? 'No fue posible consultar la postulación.';
      });
    } catch (_) {
      if (!mounted) return;

      setState(() {
        _cargando = false;
        _error = 'No fue posible cargar la postulación.';
      });
    }
  }

  // ======================================================
  // APROBAR POSTULACIÓN
  // ======================================================

  Future<void> _confirmarAprobacion() async {
    if (!_tienePermiso || !_puedeAprobar) return;

    final placa = _texto(widget.postulacion['placa']);

    final confirmado = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Aprobar postulación VIP'),
          content: Text(
            '¿Confirmas que el vehículo $placa cumple '
            'los requisitos de Meta X VIP, superó la '
            'inspección presencial y tiene instalada '
            'la cenefa oficial?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancelar'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Confirmar aprobación'),
            ),
          ],
        );
      },
    );

    if (!mounted || confirmado != true) return;

    if (!_tienePermiso || !_puedeAprobar) return;

    await _resolverPostulacion('aprobada');
  }

  // ======================================================
  // RECHAZAR POSTULACIÓN
  // ======================================================

  Future<void> _confirmarRechazo() async {
    if (!_tienePermiso || !_pendiente || _procesando) {
      return;
    }

    _motivoController.clear();

    final formKey = GlobalKey<FormState>();

    final confirmado = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Rechazar postulación VIP'),
          content: SizedBox(
            width: 440,
            child: Form(
              key: formKey,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Indica el motivo por el cual el '
                      'vehículo no fue aprobado.',
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _motivoController,
                      maxLength: 1000,
                      minLines: 3,
                      maxLines: 5,
                      decoration: const InputDecoration(
                        labelText: 'Motivo del rechazo',
                        border: OutlineInputBorder(),
                        alignLabelWithHint: true,
                      ),
                      validator: (valor) {
                        if ((valor ?? '').trim().isEmpty) {
                          return 'El motivo es obligatorio.';
                        }

                        return null;
                      },
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'El conductor no podrá volver a '
                      'postularse sin autorización '
                      'administrativa.',
                    ),
                  ],
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancelar'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.red.shade700,
                foregroundColor: Colors.white,
              ),
              onPressed: () {
                if (formKey.currentState?.validate() != true) {
                  return;
                }

                Navigator.pop(dialogContext, true);
              },
              child: const Text('Confirmar rechazo'),
            ),
          ],
        );
      },
    );

    if (!mounted || confirmado != true) return;

    await _resolverPostulacion(
      'rechazada',
      motivo: _motivoController.text.trim(),
    );
  }

  // ======================================================
  // REGISTRAR DECISIÓN
  // ======================================================

  Future<void> _resolverPostulacion(
    String decision, {
    String motivo = '',
  }) async {
    if (!mounted || !_tienePermiso || !_pendiente || _procesando) {
      return;
    }

    if (decision == 'aprobada' && !_puedeAprobar) {
      return;
    }

    setState(() {
      _procesando = true;
    });

    try {
      final respuesta = await _functions
          .httpsCallable(
        'resolverPostulacionVip',
        options: HttpsCallableOptions(
          timeout: const Duration(seconds: 30),
        ),
      )
          .call({
        'postulacion_id': _postulacionId,
        'decision': decision,
        'inspeccion_aprobada': _inspeccionAprobada,
        'cenefa_instalada': _cenefaInstalada,
        if (decision == 'rechazada') 'motivo': motivo,
      });

      final resultado = Map<String, dynamic>.from(
        respuesta.data as Map,
      );

      if (resultado['resuelto'] != true || resultado['estado'] != decision) {
        throw StateError('Resultado no confirmado');
      }

      if (!mounted) return;

      setState(() {
        _procesando = false;
      });

      _mostrarMensaje(
        decision == 'aprobada'
            ? 'Postulación VIP aprobada correctamente.'
            : 'Postulación VIP rechazada correctamente.',
      );

      Navigator.of(context).pop(true);
    } on FirebaseFunctionsException catch (error) {
      if (!mounted) return;

      const erroresDefinitivos = {
        'unauthenticated',
        'permission-denied',
        'invalid-argument',
        'not-found',
      };

      if (erroresDefinitivos.contains(error.code)) {
        setState(() {
          _procesando = false;
        });

        _mostrarMensaje(
          error.message ?? 'No fue posible resolver la postulación.',
        );
      } else {
        await _volverAlListado(
          error.message ?? 'No fue posible confirmar la decisión.',
        );
      }
    } catch (_) {
      if (!mounted) return;

      await _volverAlListado(
        'No fue posible confirmar la decisión.',
      );
    }
  }

  Future<void> _volverAlListado(String mensaje) async {
    if (!mounted) return;

    setState(() {
      _procesando = false;
    });

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Verificar postulación'),
          content: Text(
            '$mensaje\n\n'
            'Se actualizará el listado para consultar '
            'el estado registrado en Firebase.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Aceptar'),
            ),
          ],
        );
      },
    );

    if (!mounted) return;

    Navigator.of(context).pop(true);
  }

  // ======================================================
  // PANEL REUTILIZABLE
  // ======================================================

  Widget _panel({
    required String titulo,
    required IconData icono,
    required Widget contenido,
  }) {
    final tema = Theme.of(context);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: tema.cardColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: tema.dividerColor.withAlpha(65),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                icono,
                color: Colors.amber.shade800,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  titulo,
                  style: tema.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          contenido,
        ],
      ),
    );
  }

  Widget _filaDato(String etiqueta, dynamic valor) {
    final texto = _texto(valor);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(etiqueta),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              texto.isEmpty ? 'Sin información' : texto,
              textAlign: TextAlign.end,
              style: const TextStyle(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ======================================================
  // DATOS DEL CONDUCTOR Y VEHÍCULO
  // ======================================================

  Widget _panelDatos() {
    final datos = widget.postulacion;
    final imagen = _texto(datos['image']);

    return _panel(
      titulo: 'Conductor y vehículo',
      icono: Icons.local_taxi,
      contenido: Column(
        children: [
          CircleAvatar(
            radius: 48,
            backgroundColor: Colors.amber.withAlpha(35),
            foregroundImage: imagen.isNotEmpty ? NetworkImage(imagen) : null,
            child: Icon(
              Icons.person,
              size: 48,
              color: Colors.amber.shade800,
            ),
          ),
          const SizedBox(height: 16),
          _filaDato(
            'Conductor',
            datos['nombre'],
          ),
          _filaDato('Celular', datos['celular']),
          const Divider(),
          _filaDato('Placa', datos['placa']),
          _filaDato('Marca', datos['marca']),
          _filaDato('Modelo', datos['modelo']),
          _filaDato('Color', datos['color']),
          _filaDato(
            'Vidrios polarizados',
            _detalle?['vidrios_polarizados'] == true ? 'Sí' : 'No',
          ),
          if (datos['vehiculo_activo'] != true) ...[
            const Divider(),
            const Text(
              'El vehículo de esta postulación ya no '
              'es el vehículo activo del conductor.',
              style: TextStyle(
                color: Colors.orange,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ======================================================
  // REQUISITOS DECLARADOS
  // ======================================================

  Widget _panelRequisitos() {
    final requisitos = Map<String, dynamic>.from(
      (_detalle?['requisitos'] as Map?) ?? {},
    );

    return _panel(
      titulo: 'Requisitos declarados',
      icono: Icons.checklist,
      contenido: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Información declarada por el conductor. '
            'Debe verificarse durante la inspección.',
          ),
          const SizedBox(height: 12),
          ..._requisitos.entries.map((item) {
            final cumple = requisitos[item.key] == true;

            return ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                cumple ? Icons.check_circle_outline : Icons.cancel_outlined,
                color: cumple ? Colors.green : Colors.red,
              ),
              title: Text(item.value),
            );
          }),
          const Divider(),
          _filaDato(
            'Aceptó inspección y cenefa',
            _detalle?['acepta_inspeccion'] == true ? 'Sí' : 'No',
          ),
        ],
      ),
    );
  }

  // ======================================================
  // VISUALIZAR FOTOGRAFÍA AMPLIADA
  // ======================================================

  Future<void> _ampliarFoto(String tipo) async {
    final foto = _fotos[tipo];

    if (foto == null || !_tienePermiso) return;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        final pantalla = MediaQuery.of(dialogContext).size;

        return Dialog(
          insetPadding: const EdgeInsets.all(16),
          child: SizedBox(
            width: 1000,
            height: pantalla.height * 0.85,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          _tiposFotos[tipo] ?? '',
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 17,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Cerrar',
                        onPressed: () => Navigator.pop(dialogContext),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: InteractiveViewer(
                    minScale: 1,
                    maxScale: 5,
                    child: Center(
                      child: Image.memory(
                        foto,
                        fit: BoxFit.contain,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _tarjetaFoto(String tipo, String titulo) {
    final foto = _fotos[tipo];

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: foto == null ? null : () => _ampliarFoto(tipo),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AspectRatio(
              aspectRatio: 4 / 3,
              child: foto == null
                  ? const Center(
                      child: Icon(Icons.broken_image_outlined),
                    )
                  : Image.memory(
                      foto,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) {
                        return const Center(
                          child: Text(
                            'Fotografía no disponible',
                          ),
                        );
                      },
                    ),
            ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      titulo,
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const Icon(
                    Icons.zoom_in,
                    size: 20,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _panelFotos() {
    return _panel(
      titulo: 'Fotografías del vehículo',
      icono: Icons.photo_library_outlined,
      contenido: LayoutBuilder(
        builder: (context, constraints) {
          final columnas = constraints.maxWidth >= 850
              ? 3
              : constraints.maxWidth >= 450
                  ? 2
                  : 1;

          const espacio = 12.0;

          final ancho =
              (constraints.maxWidth - (columnas - 1) * espacio) / columnas;

          return Wrap(
            spacing: espacio,
            runSpacing: espacio,
            children: _tiposFotos.entries.map((item) {
              return SizedBox(
                width: ancho,
                child: _tarjetaFoto(
                  item.key,
                  item.value,
                ),
              );
            }).toList(),
          );
        },
      ),
    );
  }

  // ======================================================
  // INSPECCIÓN Y DECISIÓN ADMINISTRATIVA
  // ======================================================

  Widget _panelInspeccion() {
    return _panel(
      titulo: 'Inspección presencial',
      icono: Icons.verified_outlined,
      contenido: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: const Text(
              'Inspección presencial aprobada',
            ),
            subtitle: const Text(
              'El vehículo cumple los requisitos '
              'de Meta X VIP.',
            ),
            value: _inspeccionAprobada,
            onChanged: !_pendiente || _procesando
                ? null
                : (valor) {
                    setState(() {
                      _inspeccionAprobada = valor == true;
                    });
                  },
          ),
          const Divider(),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: const Text(
              'Cenefa oficial instalada',
            ),
            subtitle: const Text(
              'Se verificó la instalación de la '
              'identificación oficial Meta X VIP.',
            ),
            value: _cenefaInstalada,
            onChanged: !_pendiente || _procesando
                ? null
                : (valor) {
                    setState(() {
                      _cenefaInstalada = valor == true;
                    });
                  },
          ),
          if (_pendiente) ...[
            const SizedBox(height: 16),
            const Text(
              'Debes confirmar ambas condiciones '
              'para aprobar la postulación.',
            ),
          ],
        ],
      ),
    );
  }

  Widget _panelDecision() {
    if (!_pendiente) {
      final aprobada = _estado == 'aprobada';

      return _panel(
        titulo: aprobada ? 'Postulación aprobada' : 'Postulación rechazada',
        icono: aprobada ? Icons.verified : Icons.cancel_outlined,
        contenido: Text(
          aprobada
              ? 'El vehículo fue aprobado para '
                  'pertenecer a Meta X VIP.'
              : 'La postulación no fue aprobada.',
          style: TextStyle(
            color: aprobada ? Colors.green : Colors.red,
            fontWeight: FontWeight.w600,
          ),
        ),
      );
    }

    return _panel(
      titulo: 'Decisión administrativa',
      icono: Icons.fact_check_outlined,
      contenido: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_procesando) ...[
            const LinearProgressIndicator(),
            const SizedBox(height: 12),
            const Text('Registrando decisión...'),
            const SizedBox(height: 12),
          ],
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 12,
            runSpacing: 12,
            children: [
              OutlinedButton.icon(
                onPressed: _procesando ? null : _confirmarRechazo,
                icon: const Icon(Icons.close),
                label: const Text('Rechazar postulación'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.red.shade700,
                ),
              ),
              ElevatedButton.icon(
                onPressed: _puedeAprobar ? _confirmarAprobacion : null,
                icon: const Icon(Icons.verified),
                label: const Text('Aprobar Meta X VIP'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.green.shade700,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 16,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ======================================================
  // CONTENIDO PRINCIPAL
  // ======================================================

  Widget _contenido() {
    if (_cargando) {
      return const Center(
        child: CircularProgressIndicator(),
      );
    }

    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            _error!,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.red),
          ),
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final compacto = constraints.maxWidth < 600;
        final dosColumnas = constraints.maxWidth >= 900;

        return SingleChildScrollView(
          padding: EdgeInsets.all(compacto ? 12 : 22),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: 1400,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (dosColumnas)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: _panelDatos(),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: _panelRequisitos(),
                        ),
                      ],
                    )
                  else ...[
                    _panelDatos(),
                    const SizedBox(height: 16),
                    _panelRequisitos(),
                  ],
                  const SizedBox(height: 16),
                  _panelFotos(),
                  const SizedBox(height: 16),
                  _panelInspeccion(),
                  const SizedBox(height: 16),
                  _panelDecision(),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final rol = (context.watch<OperadorProvider>().rolActual ?? '').trim();

    final autorizado = rol == 'Master' || rol == 'operadorFull';

    return PopScope(
      canPop: !_procesando,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Postulación Meta X VIP'),
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: _procesando ? null : () => Navigator.of(context).pop(),
          ),
        ),
        body: SafeArea(
          child: autorizado
              ? _contenido()
              : const Center(
                  child: Text(
                    'No tienes permiso para acceder '
                    'a esta postulación.',
                  ),
                ),
        ),
      ),
    );
  }
}
