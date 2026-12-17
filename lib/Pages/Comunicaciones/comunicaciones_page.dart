
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';

import '../../common/main_layout.dart';
import 'package:provider/provider.dart';
import '../../providers/operador_provider.dart';
import 'categorias_comunicados_page.dart';
import 'historial_comunicados_page.dart';

class ComunicacionesPage extends StatefulWidget {
  const ComunicacionesPage({super.key});

  @override
  State<ComunicacionesPage> createState() =>
      _ComunicacionesPageState();
}

class _ComunicacionesPageState extends State<ComunicacionesPage> {
  final _formKey = GlobalKey<FormState>();

  final _busquedaController = TextEditingController();
  final _tituloController = TextEditingController();
  final _mensajeController = TextEditingController();
  final _contenidoController = TextEditingController();

  final _firestore = FirebaseFirestore.instance;

  final _functions = FirebaseFunctions.instanceFor(
    region: 'us-central1',
  );

  // Protección temporal durante el desarrollo.
  // No habilitar hasta completar Meta X Conductor.
  static const bool _enviosHabilitados = true;

  List<QueryDocumentSnapshot<Map<String, dynamic>>> _conductores = [];

  QueryDocumentSnapshot<Map<String, dynamic>>? _seleccionado;

  bool _cargando = true;
  bool _enviando = false;
  bool _resultadoIncierto = false;

  String? _errorCarga;
  String? _operacionId;

  String _busqueda = '';
  String _accion = 'ninguna';

  // Modalidades y segmentación de destinatarios.
  String _modalidadDestinatarios = 'individual';

  List<Map<String, dynamic>> _categoriasActivas = [];

  String? _categoriaSeleccionadaId;

  Map<String, dynamic>? _resumenDestinatarios;

  bool _cargandoCategorias = false;
  bool _calculandoDestinatarios = false;

  String? _errorCategorias;
  String? _errorDestinatarios;

// Evita aplicar respuestas de consultas anteriores.
  int _versionConsultaDestinatarios = 0;
  int _versionConsultaCategorias = 0;

  bool get _puedeEnvioMasivo {
    final rol = (
        context.read<OperadorProvider>().rolActual ?? ''
    ).trim();

    return rol == 'Master' || rol == 'operadorFull';
  }

  @override
  void initState() {
    super.initState();
    _cargarConductores();
  }

  @override
  void dispose() {
    _busquedaController.dispose();
    _tituloController.dispose();
    _mensajeController.dispose();
    _contenidoController.dispose();
    super.dispose();
  }

  // =========================================================
  // CARGAR CONDUCTORES ACTIVADOS
  // =========================================================

  Future<void> _cargarConductores() async {
    debugPrint('[COMUNICADOS] Cargando conductores activados');

    try {
      final snapshot = await _firestore
          .collection('Drivers')
          .where('Verificacion_Status', isEqualTo: 'activado')
          .get();

      final conductores = snapshot.docs.toList();

      conductores.sort(
            (a, b) => _nombreConductor(a.data())
            .toLowerCase()
            .compareTo(_nombreConductor(b.data()).toLowerCase()),
      );

      if (!mounted) return;

      setState(() {
        _conductores = conductores;
        _cargando = false;
        _errorCarga = null;
      });

      debugPrint(
        '[COMUNICADOS] Conductores cargados: ${conductores.length}',
      );
    } catch (error) {
      debugPrint('[COMUNICADOS] Error cargando conductores');

      if (!mounted) return;

      setState(() {
        _cargando = false;
        _errorCarga = 'No fue posible cargar los conductores.';
      });
    }
  }

  // =========================================================
// CATEGORÍAS Y SEGMENTACIÓN DE DESTINATARIOS
// =========================================================

  Future<void> _cargarCategoriasActivas() async {
    if (!mounted || !_puedeEnvioMasivo) return;

    final version = ++_versionConsultaCategorias;

    setState(() {
      _cargandoCategorias = true;
      _errorCategorias = null;
      _categoriasActivas = [];
      _categoriaSeleccionadaId = null;
      _resumenDestinatarios = null;
      _errorDestinatarios = null;
      _calculandoDestinatarios = false;
      _versionConsultaDestinatarios++;
    });

    debugPrint('[COMUNICADOS] Cargando categorías activas');

    try {
      final respuesta = await _functions
          .httpsCallable('listarCategoriasComunicados')
          .call();

      final datos = Map<String, dynamic>.from(
        respuesta.data as Map,
      );

      final categorias = (datos['categorias'] as List)
          .map((item) => Map<String, dynamic>.from(item as Map))
          .where((item) => item['habilitada'] == true)
          .toList();

      if (!mounted ||
          version != _versionConsultaCategorias ||
          !_puedeEnvioMasivo ||
          _modalidadDestinatarios != 'categoria') {
        return;
      }

      setState(() {
        _categoriasActivas = categorias;
        _cargandoCategorias = false;
      });

      debugPrint(
        '[COMUNICADOS] Categorías activas: ${categorias.length}',
      );
    } catch (_) {
      if (!mounted ||
          version != _versionConsultaCategorias ||
          !_puedeEnvioMasivo) {
        return;
      }

      setState(() {
        _cargandoCategorias = false;
        _errorCategorias =
        'No fue posible cargar las categorías.';
      });

      debugPrint('[COMUNICADOS] Error cargando categorías');
    }
  }

  Future<void> _cambiarModalidadDestinatarios(
      String modalidad,
      ) async {
    if (_formularioBloqueado) return;

    if (!const {
      'individual',
      'categoria',
      'general',
    }.contains(modalidad)) {
      return;
    }

    if (modalidad != 'individual' && !_puedeEnvioMasivo) {
      return;
    }

    if (_modalidadDestinatarios == modalidad) return;

    _busquedaController.clear();

    setState(() {
      _modalidadDestinatarios = modalidad;
      _seleccionado = null;
      _busqueda = '';

      _categoriasActivas = [];
      _categoriaSeleccionadaId = null;
      _resumenDestinatarios = null;

      _errorCategorias = null;
      _errorDestinatarios = null;

      _cargandoCategorias = false;
      _calculandoDestinatarios = false;

      _versionConsultaDestinatarios++;
      _versionConsultaCategorias++;
    });

    debugPrint(
      '[COMUNICADOS] Modalidad seleccionada: $modalidad',
    );

    if (modalidad == 'categoria') {
      await _cargarCategoriasActivas();
    } else if (modalidad == 'general') {
      await _calcularDestinatarios();
    }
  }

  Future<void> _seleccionarCategoria(String? categoriaId) async {
    if (_formularioBloqueado ||
        !_puedeEnvioMasivo ||
        _modalidadDestinatarios != 'categoria') {
      return;
    }

    if (categoriaId != null &&
        !_categoriasActivas.any(
              (categoria) => categoria['id'] == categoriaId,
        )) {
      return;
    }

    setState(() {
      _categoriaSeleccionadaId = categoriaId;
      _resumenDestinatarios = null;
      _errorDestinatarios = null;
      _calculandoDestinatarios = false;
      _versionConsultaDestinatarios++;
    });

    if (categoriaId != null) {
      await _calcularDestinatarios();
    }
  }

  Future<void> _calcularDestinatarios() async {
    if (!mounted ||
        !_puedeEnvioMasivo ||
        _formularioBloqueado ||
        _modalidadDestinatarios == 'individual') {
      return;
    }

    final modalidad = _modalidadDestinatarios;
    final categoriaId = _categoriaSeleccionadaId;

    if (modalidad == 'categoria' && categoriaId == null) {
      return;
    }

    final version = ++_versionConsultaDestinatarios;

    setState(() {
      _calculandoDestinatarios = true;
      _resumenDestinatarios = null;
      _errorDestinatarios = null;
    });

    final datos = <String, dynamic>{
      'tipo': modalidad == 'general'
          ? 'general'
          : 'guardada',
      if (modalidad == 'categoria')
        'categoriaId': categoriaId,
    };

    debugPrint(
      '[COMUNICADOS] Calculando destinatarios: $modalidad',
    );

    try {
      final respuesta = await _functions
          .httpsCallable('previsualizarDestinatariosComunicados')
          .call(datos);

      final resultado = Map<String, dynamic>.from(
        respuesta.data as Map,
      );

      const campos = [
        'total_consultados',
        'total_destinatarios',
        'total_con_token',
        'total_sin_token',
        'excluidos_no_elegibles',
        'excluidos_condiciones',
      ];

      for (final campo in campos) {
        final valor = resultado[campo];

        if (valor is! num ||
            !valor.isFinite ||
            valor < 0 ||
            valor != valor.roundToDouble()) {
          throw StateError('Resumen de destinatarios inválido');
        }
      }

      if (resultado['total_destinatarios'] !=
          resultado['total_con_token'] +
              resultado['total_sin_token']) {
        throw StateError('Totales de destinatarios inconsistentes');
      }

      if (!mounted ||
          version != _versionConsultaDestinatarios ||
          !_puedeEnvioMasivo ||
          modalidad != _modalidadDestinatarios ||
          categoriaId != _categoriaSeleccionadaId) {
        return;
      }

      setState(() {
        _resumenDestinatarios = resultado;
        _calculandoDestinatarios = false;
      });

      debugPrint(
        '[COMUNICADOS] Destinatarios calculados: '
            '${resultado['total_destinatarios']}',
      );
    } on FirebaseFunctionsException catch (error) {
      if (!mounted ||
          version != _versionConsultaDestinatarios ||
          !_puedeEnvioMasivo) {
        return;
      }

      setState(() {
        _calculandoDestinatarios = false;
        _errorDestinatarios = error.message ??
            'No fue posible calcular los destinatarios.';
      });

      debugPrint(
        '[COMUNICADOS] Error de segmentación: ${error.code}',
      );
    } catch (_) {
      if (!mounted ||
          version != _versionConsultaDestinatarios ||
          !_puedeEnvioMasivo) {
        return;
      }

      setState(() {
        _calculandoDestinatarios = false;
        _errorDestinatarios =
        'No fue posible confirmar los destinatarios.';
      });

      debugPrint('[COMUNICADOS] Error calculando destinatarios');
    }
  }

  String _cantidadDestinatarios(String campo) {
    if (_calculandoDestinatarios) return 'Calculando...';

    final valor = _resumenDestinatarios?[campo];

    if (valor is! num) return '—';

    return valor.toInt().toString();
  }

  String get _nombreCategoriaSeleccionada {
    for (final categoria in _categoriasActivas) {
      if (categoria['id'] == _categoriaSeleccionadaId) {
        return _texto(categoria['nombre']);
      }
    }

    return 'Sin seleccionar';
  }

  String _texto(dynamic valor) {
    return (valor ?? '').toString().trim();
  }

  String _nombreConductor(Map<String, dynamic> data) {
    final nombre = _texto(data['01_Nombres']);
    final apellido = _texto(data['02_Apellidos']);

    final completo = '$nombre $apellido'.trim();

    return completo.isEmpty ? 'Conductor sin nombre' : completo;
  }

  String _placaConductor(Map<String, dynamic> data) {
    return _texto(data['vehiculoActivoId']);
  }

  List<QueryDocumentSnapshot<Map<String, dynamic>>>
  get _conductoresFiltrados {
    final consulta = _busqueda.trim().toLowerCase();

    if (consulta.isEmpty) return [];

    return _conductores.where((doc) {
      final data = doc.data();

      final campos = [
        _nombreConductor(data),
        _texto(data['03_Numero_Documento']),
        _texto(data['07_Celular']),
        _placaConductor(data),
      ];

      return campos.any(
            (campo) => campo.toLowerCase().contains(consulta),
      );
    }).take(30).toList();
  }

  bool get _formularioBloqueado =>
      _enviando || _resultadoIncierto;

  // =========================================================
  // VALIDACIONES
  // =========================================================

  String? _validarTexto(
      String? valor,
      String nombre,
      int maximo,
      ) {
    final texto = (valor ?? '').trim();

    if (texto.isEmpty) {
      return '$nombre es obligatorio.';
    }

    if (texto.length > maximo) {
      return 'Máximo $maximo caracteres.';
    }

    return null;
  }

  void _mostrarMensaje(String mensaje) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(mensaje)),
    );
  }

  bool _validarFormulario() {
    final valido = _formKey.currentState?.validate() ?? false;

    if (!valido) return false;

    if (_modalidadDestinatarios == 'individual') {
      if (_seleccionado == null) {
        _mostrarMensaje('Debes seleccionar un conductor.');
        return false;
      }

      return true;
    }

    if (!_puedeEnvioMasivo) {
      _mostrarMensaje('No tienes permiso para realizar envíos masivos.');
      return false;
    }

    if (_modalidadDestinatarios == 'categoria' &&
        _categoriaSeleccionadaId == null) {
      _mostrarMensaje('Debes seleccionar una categoría.');
      return false;
    }

    if (_calculandoDestinatarios ||
        _resumenDestinatarios == null) {
      _mostrarMensaje('Debes confirmar los destinatarios.');
      return false;
    }

    final total =
        _resumenDestinatarios?['total_destinatarios'] as num? ?? 0;

    if (total <= 0) {
      _mostrarMensaje('No hay destinatarios elegibles.');
      return false;
    }

    return true;
  }

  // =========================================================
  // CONFIRMAR ENVÍO
  // =========================================================

  Future<void> _confirmarEnvio() async {
    if (!_enviosHabilitados || _formularioBloqueado) {
      return;
    }

    if (!_validarFormulario()) return;

    final individual =
        _modalidadDestinatarios == 'individual';

    final total = individual
        ? 1
        : (_resumenDestinatarios?['total_destinatarios']
    as num? ?? 0).toInt();

    final String destinatario;

    if (individual) {
      destinatario = _nombreConductor(_seleccionado!.data());
    } else if (_modalidadDestinatarios == 'categoria') {
      destinatario = 'la categoría $_nombreCategoriaSeleccionada';
    } else {
      destinatario = 'todos los conductores elegibles';
    }

    final confirmado = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Confirmar envío'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '¿Deseas enviar este comunicado a $destinatario?',
              ),
              const SizedBox(height: 12),
              Text(
                'Destinatarios: $total',
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                ),
              ),
              if (!individual) ...[
                const SizedBox(height: 12),
                const Text(
                  'La cantidad definitiva se verificará '
                      'al realizar el envío.',
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () =>
                  Navigator.pop(dialogContext, false),
              child: const Text('Cancelar'),
            ),
            ElevatedButton(
              onPressed: () =>
                  Navigator.pop(dialogContext, true),
              child: const Text('Confirmar envío'),
            ),
          ],
        );
      },
    );

    if (confirmado != true || !mounted) return;

    await _enviarComunicado();
  }

  // =========================================================
  // ENVIAR COMUNICADO
  // =========================================================

  Future<void> _enviarComunicado() async {
    if (!_enviosHabilitados || _formularioBloqueado) {
      return;
    }

    if (!_validarFormulario()) return;

    final individual =
        _modalidadDestinatarios == 'individual';

    // Genera un ID local de 20 caracteres.
    // No crea ningún documento en Firestore.
    _operacionId ??=
        _firestore.collection('comunicados').doc().id;

    final datos = <String, dynamic>{
      'operacion_id': _operacionId,
      'tipo_envio': individual ? 'individual' : 'masivo',

      if (individual)
        'conductor_id': _seleccionado!.id,

      if (!individual)
        'segmento': _modalidadDestinatarios,

      if (_modalidadDestinatarios == 'categoria')
        'categoria_id': _categoriaSeleccionadaId,

      'titulo': _tituloController.text.trim(),
      'mensaje_corto': _mensajeController.text.trim(),
      'contenido': _contenidoController.text.trim(),
      'accion': _accion,
      'imagen_url': null,
    };

    setState(() {
      _enviando = true;
    });

    debugPrint(
      '[COMUNICADOS] Iniciando envío: $_modalidadDestinatarios',
    );

    try {
      final callable = _functions.httpsCallable(
        'enviarComunicado',
        options: HttpsCallableOptions(
          timeout: const Duration(seconds: 540),
        ),
      );

      final respuesta = await callable.call(datos);

      final resultado = Map<String, dynamic>.from(
        respuesta.data as Map,
      );

      if (resultado['guardado'] != true) {
        throw StateError('Resultado no confirmado');
      }

      if (!mounted) return;

      if (resultado['estado'] != 'procesado') {
        setState(() {
          _resultadoIncierto = true;
        });

        _mostrarMensaje(
          'El comunicado está registrado, pero su '
              'procesamiento aún no está confirmado.',
        );

        return;
      }

      if (!individual) {
        final total = resultado['total_destinatarios'] ?? 0;
        final enviados = resultado['total_enviados_fcm'] ?? 0;
        final fallidos = resultado['total_fallidos'] ?? 0;
        final sinToken = resultado['total_sin_token'] ?? 0;
        final inciertos = resultado['total_inciertos'] ?? 0;
        final noElegibles = resultado['total_no_elegibles'] ?? 0;

        _limpiarFormulario();

        await showDialog<void>(
          context: context,
          builder: (dialogContext) {
            return AlertDialog(
              title: const Text('Resultado del envío'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _filaResumen('Destinatarios', '$total'),
                  const Divider(),
                  _filaResumen('Aceptados por Firebase', '$enviados'),
                  _filaResumen('Fallidos', '$fallidos'),
                  _filaResumen('Sin token', '$sinToken'),
                  _filaResumen('Sin confirmar', '$inciertos'),
                  _filaResumen('No elegibles', '$noElegibles'),
                  const SizedBox(height: 12),
                  const Text(
                    'La recepción y lectura se confirmarán '
                        'desde Meta X Conductor.',
                    style: TextStyle(fontSize: 12),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('Cerrar'),
                ),
              ],
            );
          },
        );

        return;
      }

      final estadoEnvio = resultado['estado_envio'];

      String mensaje;

      switch (estadoEnvio) {
        case 'enviado_fcm':
          mensaje =
          'Comunicado guardado y notificación aceptada por FCM.';
          break;

        case 'sin_token':
          mensaje =
          'Comunicado guardado. El conductor no tiene token.';
          break;

        case 'fallido':
          mensaje =
          'Comunicado guardado. La notificación no pudo enviarse.';
          break;

        default:
          mensaje =
          'Comunicado registrado y procesado anteriormente.';
      }

      debugPrint('[COMUNICADOS] Procesamiento confirmado');

      _limpiarFormulario();
      _mostrarMensaje(mensaje);
    } on FirebaseFunctionsException catch (error) {
      debugPrint(
        '[COMUNICADOS] Error backend: ${error.code}',
      );

      if (!mounted) return;

      const erroresDefinitivos = {
        'unauthenticated',
        'permission-denied',
        'invalid-argument',
        'not-found',
        'failed-precondition',
      };

      if (erroresDefinitivos.contains(error.code) &&
          !_resultadoIncierto) {
        _operacionId = null;

        _mostrarMensaje(
          error.message ?? 'No fue posible enviar el comunicado.',
        );
      } else {
        setState(() {
          _resultadoIncierto = true;
        });

        _mostrarMensaje(
          'No se pudo confirmar el resultado. '
              'No se generará un nuevo envío automáticamente.',
        );
      }
    } catch (_) {
      debugPrint('[COMUNICADOS] Resultado de envío no confirmado');

      if (!mounted) return;

      setState(() {
        _resultadoIncierto = true;
      });

      _mostrarMensaje(
        'No fue posible confirmar el resultado del envío.',
      );
    } finally {
      if (mounted) {
        setState(() {
          _enviando = false;
        });
      }
    }
  }

  void _limpiarFormulario() {
    _busquedaController.clear();
    _tituloController.clear();
    _mensajeController.clear();
    _contenidoController.clear();

    setState(() {
      _seleccionado = null;
      _busqueda = '';
      _accion = 'ninguna';
      _operacionId = null;
      _resultadoIncierto = false;
      _modalidadDestinatarios = 'individual';
      _categoriaSeleccionadaId = null;
      _categoriasActivas = [];
      _resumenDestinatarios = null;

      _cargandoCategorias = false;
      _calculandoDestinatarios = false;

      _errorCategorias = null;
      _errorDestinatarios = null;

      _versionConsultaDestinatarios++;
      _versionConsultaCategorias++;
    });
  }

  // =========================================================
  // INTERFAZ: DESTINATARIO
  // =========================================================

  Widget _construirDestinatario() {
    if (_cargando) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Center(
          child: CircularProgressIndicator(),
        ),
      );
    }

    if (_errorCarga != null) {
      return Text(
        _errorCarga!,
        style: const TextStyle(color: Colors.red),
      );
    }

    final filtrados = _conductoresFiltrados;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${_conductores.length} conductores activados',
          style: const TextStyle(color: Colors.grey),
        ),
        const SizedBox(height: 12),
        if (_seleccionado == null) ...[
          TextField(
            controller: _busquedaController,
            enabled: !_formularioBloqueado,
            decoration: const InputDecoration(
              labelText: 'Buscar conductor',
              hintText: 'Nombre, documento, celular o placa',
              prefixIcon: Icon(Icons.search),
              border: OutlineInputBorder(),
            ),
            onChanged: (valor) {
              setState(() {
                _busqueda = valor;
              });
            },
          ),
          if (_busqueda.trim().isNotEmpty) ...[
            const SizedBox(height: 8),
            if (filtrados.isEmpty)
              const Padding(
                padding: EdgeInsets.all(12),
                child: Text('No se encontraron conductores.'),
              )
            else
              Container(
                constraints: const BoxConstraints(
                  maxHeight: 280,
                ),
                decoration: BoxDecoration(
                  border: Border.all(
                    color: Colors.grey.shade300,
                  ),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: filtrados.length,
                  separatorBuilder: (_, __) =>
                  const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final doc = filtrados[index];
                    final data = doc.data();

                    return ListTile(
                      leading: const CircleAvatar(
                        child: Icon(Icons.person),
                      ),
                      title: Text(_nombreConductor(data)),
                      subtitle: Text(
                        'Documento: '
                            '${_texto(data['03_Numero_Documento'])}'
                            '\nPlaca: ${_placaConductor(data)}',
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: _formularioBloqueado
                          ? null
                          : () {
                        setState(() {
                          _seleccionado = doc;
                          _busqueda = '';
                          _busquedaController.clear();
                        });

                        FocusScope.of(context).unfocus();
                      },
                    );
                  },
                ),
              ),
          ],
        ] else
          Card(
            color: Colors.green.shade50,
            child: ListTile(
              leading: const Icon(
                Icons.check_circle,
                color: Colors.green,
              ),
              title: Text(
                _nombreConductor(_seleccionado!.data()),
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                ),
              ),
              subtitle: Text(
                'Placa: '
                    '${_placaConductor(_seleccionado!.data())}',
              ),
              trailing: IconButton(
                tooltip: 'Cambiar conductor',
                icon: const Icon(Icons.close),
                onPressed: _formularioBloqueado
                    ? null
                    : () {
                  setState(() {
                    _seleccionado = null;
                  });
                },
              ),
            ),
          ),
      ],
    );
  }

  // =========================================================
  // INTERFAZ: FORMULARIO
  // =========================================================

  Widget _panelComunicaciones({
    required IconData icono,
    required String titulo,
    String? descripcion,
    required Widget contenido,
  }) {
    final tema = Theme.of(context);
    final colores = tema.colorScheme;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: tema.cardColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: tema.dividerColor.withOpacity(0.25),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: Colors.amber.withOpacity(0.15),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  icono,
                  color: Colors.amber.shade800,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      titulo,
                      style: tema.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (descripcion != null) ...[
                      const SizedBox(height: 3),
                      Text(
                        descripcion,
                        style: tema.textTheme.bodySmall?.copyWith(
                          color: colores.onSurface.withOpacity(0.65),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          contenido,
        ],
      ),
    );
  }

  InputDecoration _decoracionCampo({
    required String titulo,
    String? ayuda,
    IconData? icono,
  }) {
    return InputDecoration(
      labelText: titulo,
      hintText: ayuda,
      prefixIcon: icono == null ? null : Icon(icono),
      alignLabelWithHint: true,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: 14,
        vertical: 16,
      ),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
      ),
    );
  }

  Widget _panelDestinatarios() {
    final modalidad = _puedeEnvioMasivo
        ? _modalidadDestinatarios
        : 'individual';

    return _panelComunicaciones(
      icono: Icons.people_outline,
      titulo: 'Destinatarios',
      descripcion: 'Selecciona quién recibirá el comunicado.',
      contenido: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_puedeEnvioMasivo)
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _opcionModalidad(
                  'individual',
                  'Individual',
                  Icons.person_outline,
                ),
                _opcionModalidad(
                  'categoria',
                  'Por categoría',
                  Icons.category_outlined,
                ),
                _opcionModalidad(
                  'general',
                  'Todos los conductores',
                  Icons.groups_outlined,
                ),
              ],
            )
          else
            const Row(
              children: [
                Icon(Icons.person_outline, size: 18),
                SizedBox(width: 8),
                Text(
                  'Envío individual',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),

          const SizedBox(height: 18),

          if (modalidad == 'individual')
            _construirDestinatario(),

          if (modalidad == 'categoria')
            _construirSelectorCategorias(),

          if (modalidad == 'general')
            _avisoComunicaciones(
              'El comunicado estará dirigido a todos los '
                  'conductores activados y no bloqueados que '
                  'cumplan las condiciones de elegibilidad.',
            ),

          if (modalidad != 'individual') ...[
            const SizedBox(height: 14),

            if (_calculandoDestinatarios) ...[
              const LinearProgressIndicator(),
              const SizedBox(height: 10),
              const Text('Calculando destinatarios...'),
            ],

            if (_errorDestinatarios != null)
              Text(
                _errorDestinatarios!,
                style: const TextStyle(color: Colors.red),
              ),

            if (_resumenDestinatarios != null)
              _indicadorDestinatarios(),
          ],
        ],
      ),
    );
  }

  Widget _opcionModalidad(
      String modalidad,
      String titulo,
      IconData icono,
      ) {
    final seleccionada =
        _modalidadDestinatarios == modalidad;

    return ChoiceChip(
      avatar: Icon(icono, size: 18),
      label: Text(titulo),
      selected: seleccionada,
      selectedColor: Colors.amber.withOpacity(0.25),
      onSelected: _formularioBloqueado
          ? null
          : (seleccionar) {
        if (seleccionar) {
          _cambiarModalidadDestinatarios(modalidad);
        }
      },
    );
  }

  Widget _construirSelectorCategorias() {
    if (_cargandoCategorias) {
      return const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LinearProgressIndicator(),
          SizedBox(height: 10),
          Text('Cargando categorías activas...'),
        ],
      );
    }

    if (_errorCategorias != null) {
      return Text(
        _errorCategorias!,
        style: const TextStyle(color: Colors.red),
      );
    }

    if (_categoriasActivas.isEmpty) {
      return _avisoComunicaciones(
        'No hay categorías activas. Puedes habilitar o crear '
            'una desde Gestionar categorías.',
      );
    }

    return DropdownButtonFormField<String>(
      key: ValueKey(_categoriaSeleccionadaId),
      value: _categoriaSeleccionadaId,
      isExpanded: true,
      decoration: _decoracionCampo(
        titulo: 'Seleccionar categoría',
        icono: Icons.category_outlined,
      ),
      items: _categoriasActivas.map((categoria) {
        final nombre = _texto(categoria['nombre']);

        final tipo = categoria['tipo'] == 'dinamica'
            ? 'Dinámica'
            : 'Manual';

        return DropdownMenuItem<String>(
          value: categoria['id'] as String,
          child: Text(
            '$nombre ($tipo)',
            overflow: TextOverflow.ellipsis,
          ),
        );
      }).toList(),
      onChanged: _formularioBloqueado
          ? null
          : (valor) {
        _seleccionarCategoria(valor);
      },
    );
  }

  Widget _indicadorDestinatarios() {
    final total = (
        _resumenDestinatarios?['total_destinatarios'] as num?
    )?.toInt() ?? 0;

    final color = total > 0
        ? Colors.green
        : Colors.orange;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: color.withOpacity(0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: color.withOpacity(0.35),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.groups_outlined, color: color),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '$total destinatarios elegibles',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: color,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Con token: '
                '${_cantidadDestinatarios('total_con_token')}',
          ),
          Text(
            'Sin token: '
                '${_cantidadDestinatarios('total_sin_token')}',
          ),
          if (total == 0) ...[
            const SizedBox(height: 8),
            const Text(
              'No hay conductores que cumplan las condiciones.',
            ),
          ],
          const SizedBox(height: 8),
          const Text(
            'Cálculo preliminar. No se ha enviado '
                'ningún comunicado.',
            style: TextStyle(fontSize: 12),
          ),
        ],
      ),
    );
  }

  Widget _panelContenido() {
    return _panelComunicaciones(
      icono: Icons.edit_note_outlined,
      titulo: 'Contenido del comunicado',
      descripcion: 'Redacta la información para el conductor.',
      contenido: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextFormField(
            controller: _tituloController,
            enabled: !_formularioBloqueado,
            maxLength: 100,
            decoration: _decoracionCampo(
              titulo: 'Título',
              ayuda: 'Ej. Renueva tu suscripción',
            ),
            validator: (valor) =>
                _validarTexto(valor, 'El título', 100),
          ),
          const SizedBox(height: 10),
          TextFormField(
            controller: _mensajeController,
            enabled: !_formularioBloqueado,
            maxLength: 200,
            minLines: 2,
            maxLines: 3,
            decoration: _decoracionCampo(
              titulo: 'Mensaje de notificación',
              ayuda: 'Texto que aparecerá en el celular',
            ),
            validator: (valor) =>
                _validarTexto(valor, 'El mensaje corto', 200),
          ),
          const SizedBox(height: 10),
          TextFormField(
            controller: _contenidoController,
            enabled: !_formularioBloqueado,
            maxLength: 10000,
            minLines: 5,
            maxLines: 12,
            decoration: _decoracionCampo(
              titulo: 'Contenido completo',
              ayuda: 'Escribe aquí toda la información...',
            ),
            validator: (valor) =>
                _validarTexto(valor, 'El contenido', 10000),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            value: _accion,
            isExpanded: true,
            decoration: _decoracionCampo(
              titulo: 'Acción del comunicado',
              icono: Icons.touch_app_outlined,
            ),
            items: const [
              DropdownMenuItem(
                value: 'ninguna',
                child: Text('Solo información'),
              ),
              DropdownMenuItem(
                value: 'adquirir_suscripcion',
                child: Text('Adquirir suscripción'),
              ),
              DropdownMenuItem(
                value: 'postular_vip',
                child: Text('Quiero ser VIP'),
              ),
            ],
            onChanged: _formularioBloqueado
                ? null
                : (valor) {
              if (valor == null) return;

              setState(() {
                _accion = valor;
              });
            },
          ),
        ],
      ),
    );
  }

  Widget _panelVistaPrevia() {
    final tema = Theme.of(context);
    final colores = tema.colorScheme;

    return _panelComunicaciones(
      icono: Icons.smartphone_outlined,
      titulo: 'Vista previa en vivo',
      descripcion: 'Representación del comunicado en el celular.',
      contenido: AnimatedBuilder(
        animation: Listenable.merge([
          _tituloController,
          _mensajeController,
          _contenidoController,
        ]),
        builder: (context, child) {
          final titulo = _tituloController.text.trim();
          final mensaje = _mensajeController.text.trim();
          final contenido = _contenidoController.text.trim();

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'NOTIFICACIÓN PUSH',
                style: tema.textTheme.labelSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1.1,
                ),
              ),
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: colores.onSurface.withOpacity(0.045),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: tema.dividerColor.withOpacity(0.25),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            color: Colors.amber,
                            borderRadius: BorderRadius.circular(7),
                          ),
                          child: const Icon(
                            Icons.local_taxi,
                            size: 18,
                            color: Colors.black,
                          ),
                        ),
                        const SizedBox(width: 8),
                        const Expanded(
                          child: Text(
                            'Meta X Conductor',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        Text(
                          'Ahora',
                          style: tema.textTheme.bodySmall,
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      titulo.isEmpty
                          ? 'Título del comunicado'
                          : titulo,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      mensaje.isEmpty
                          ? 'Aquí aparecerá el mensaje corto.'
                          : mensaje,
                      maxLines: 5,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 22),
              Text(
                'CONTENIDO EN LA APLICACIÓN',
                style: tema.textTheme.labelSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1.1,
                ),
              ),
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: tema.dividerColor.withOpacity(0.35),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      titulo.isEmpty
                          ? 'Título del comunicado'
                          : titulo,
                      style: tema.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      mensaje.isEmpty
                          ? 'Resumen del comunicado.'
                          : mensaje,
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 14),
                    ConstrainedBox(
                      constraints: const BoxConstraints(
                        maxHeight: 260,
                      ),
                      child: SingleChildScrollView(
                        primary: false,
                        child: Text(
                          contenido.isEmpty
                              ? 'El contenido completo aparecerá aquí.'
                              : contenido,
                          style: const TextStyle(height: 1.5),
                        ),
                      ),
                    ),
                    if (_accion == 'adquirir_suscripcion' ||
                        _accion == 'postular_vip') ...[
                      const SizedBox(height: 18),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(13),
                        decoration: BoxDecoration(
                          color: Colors.amber,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          _accion == 'postular_vip'
                              ? 'Quiero ser VIP'
                              : 'Adquirir suscripción',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.black,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _filaResumen(String etiqueta, String valor) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(etiqueta),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              valor,
              textAlign: TextAlign.end,
              style: const TextStyle(
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _panelResumen() {
    final modalidad = _puedeEnvioMasivo
        ? _modalidadDestinatarios
        : 'individual';

    final individual = modalidad == 'individual';

    final tipoEnvio = individual
        ? 'Individual'
        : modalidad == 'categoria'
        ? 'Por categoría'
        : 'General';

    return _panelComunicaciones(
      icono: Icons.analytics_outlined,
      titulo: 'Resumen del envío',
      contenido: Column(
        children: [
          _filaResumen(
            'Tipo de envío',
            tipoEnvio,
          ),

          const Divider(height: 16),

          _filaResumen(
            'Destinatarios',
            individual
                ? (_seleccionado == null ? '0' : '1')
                : _cantidadDestinatarios(
              'total_destinatarios',
            ),
          ),

          if (individual) ...[
            const Divider(height: 16),
            _filaResumen(
              'Conductor',
              _seleccionado == null
                  ? 'Sin seleccionar'
                  : _nombreConductor(_seleccionado!.data()),
            ),
          ],

          if (modalidad == 'categoria') ...[
            const Divider(height: 16),
            _filaResumen(
              'Categoría',
              _nombreCategoriaSeleccionada,
            ),
          ],

          if (!individual) ...[
            const Divider(height: 16),
            _filaResumen(
              'Consultados',
              _cantidadDestinatarios('total_consultados'),
            ),

            const Divider(height: 16),
            _filaResumen(
              'Con token',
              _cantidadDestinatarios('total_con_token'),
            ),

            const Divider(height: 16),
            _filaResumen(
              'Sin token',
              _cantidadDestinatarios('total_sin_token'),
            ),

            const Divider(height: 16),
            _filaResumen(
              'No elegibles',
              _cantidadDestinatarios(
                'excluidos_no_elegibles',
              ),
            ),

            const Divider(height: 16),
            _filaResumen(
              'No cumplen condiciones',
              _cantidadDestinatarios(
                'excluidos_condiciones',
              ),
            ),
          ],

          const Divider(height: 16),

          _filaResumen(
            'Acción',
            _accion == 'postular_vip'
                ? 'Quiero ser VIP'
                : _accion == 'adquirir_suscripcion'
                ? 'Adquirir suscripción'
                : 'Solo información',
          ),
        ],
      ),
    );
  }

  Widget _avisoComunicaciones(String mensaje) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.amber.withOpacity(0.12),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: Colors.amber.withOpacity(0.5),
        ),
      ),
      child: Row(
        children: [
          Icon(
            Icons.info_outline,
            color: Colors.amber.shade800,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(mensaje),
          ),
        ],
      ),
    );
  }

  Widget _panelAcciones() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!_enviosHabilitados) ...[
          _avisoComunicaciones(
            'Los envíos están temporalmente deshabilitados '
                'durante el desarrollo.',
          ),
          const SizedBox(height: 12),
        ],
        if (_resultadoIncierto) ...[
          _avisoComunicaciones(
            'El resultado del envío no está confirmado. '
                'Se conserva el identificador de la operación '
                'para evitar duplicados.',
          ),
          const SizedBox(height: 12),
        ],
        Wrap(
          alignment: WrapAlignment.end,
          spacing: 10,
          runSpacing: 10,
          children: [
            ElevatedButton.icon(
              onPressed: !_enviosHabilitados ||
                  _enviando ||
                  _resultadoIncierto
                  ? null
                  : _confirmarEnvio,
              icon: _enviando
                  ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                ),
              )
                  : const Icon(Icons.send_outlined),
              label: Text(
                _enviando
                    ? 'Procesando...'
                    : 'Enviar comunicado',
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.amber,
                foregroundColor: Colors.black,
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 16,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _construirFormulario() {
    return Form(
      key: _formKey,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final dosColumnas = constraints.maxWidth >= 850;

          final editor = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _panelDestinatarios(),
              const SizedBox(height: 14),
              _panelContenido(),
            ],
          );

          final vistaPrevia = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _panelVistaPrevia(),
              const SizedBox(height: 14),
              _panelResumen(),
            ],
          );

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (dosColumnas)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      flex: 6,
                      child: editor,
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      flex: 4,
                      child: vistaPrevia,
                    ),
                  ],
                )
              else ...[
                editor,
                const SizedBox(height: 14),
                vistaPrevia,
              ],
              const SizedBox(height: 18),
              _panelAcciones(),
            ],
          );
        },
      ),
    );
  }

  // =========================================================
  // PANTALLA PRINCIPAL
  // =========================================================

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);

    final rol = (
        context.watch<OperadorProvider>().rolActual ?? ''
    ).trim();

    final puedeGestionarCategorias =
        rol == 'Master' || rol == 'operadorFull';

    final puedeVerHistorial =
        rol == 'Master' ||
            rol == 'operadorFull' ||
            rol == 'operador1' ||
            rol == 'operador2';

    return MainLayout(
      pageTitle: 'Comunicaciones',
      content: LayoutBuilder(
        builder: (context, constraints) {
          final compacto = constraints.maxWidth < 600;

          return SingleChildScrollView(
            padding: EdgeInsets.all(compacto ? 12 : 22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 16,
                  runSpacing: 12,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Centro de comunicaciones',
                          style: tema.textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                            fontSize: compacto ? 22 : 28,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          'Gestiona la información de tus conductores.',
                          style: tema.textTheme.bodyMedium,
                        ),
                      ],
                    ),
                    if (puedeVerHistorial)
                        OutlinedButton.icon(
                          onPressed: _formularioBloqueado
                              ? null
                              : () async {
                            await Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) =>
                                const HistorialComunicadosPage(),
                              ),
                            );
                          },
                          icon: const Icon(Icons.history),
                          label: const Text('Historial de comunicados'),
                        ),
                    if (puedeGestionarCategorias)
                      OutlinedButton.icon(
                        onPressed: _formularioBloqueado
                            ? null
                            : () async {
                          await Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) =>
                              const CategoriasComunicadosPage(),
                            ),
                          );

                          if (!mounted || !_puedeEnvioMasivo) return;

                          if (_modalidadDestinatarios == 'categoria') {
                            await _cargarCategoriasActivas();
                          } else if (_modalidadDestinatarios == 'general') {
                            await _calcularDestinatarios();
                          }
                        },
                        icon: const Icon(Icons.category_outlined),
                        label: const Text('Gestionar categorías'),
                      ),
                  ],
                ),
                const SizedBox(height: 22),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Container(
                    padding: const EdgeInsets.only(
                      bottom: 10,
                      left: 2,
                      right: 2,
                    ),
                    decoration: const BoxDecoration(
                      border: Border(
                        bottom: BorderSide(
                          color: Colors.amber,
                          width: 3,
                        ),
                      ),
                    ),
                    child: const Text(
                      'Nuevo comunicado',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                _construirFormulario(),
              ],
            ),
          );
        },
      ),
    );
  }
}
