
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';

import '../../common/main_layout.dart';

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
  static const bool _enviosHabilitados = false;

  List<QueryDocumentSnapshot<Map<String, dynamic>>> _conductores = [];

  QueryDocumentSnapshot<Map<String, dynamic>>? _seleccionado;

  bool _cargando = true;
  bool _enviando = false;
  bool _resultadoIncierto = false;

  String? _errorCarga;
  String? _operacionId;

  String _busqueda = '';
  String _accion = 'ninguna';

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

    if (_seleccionado == null) {
      _mostrarMensaje('Debes seleccionar un conductor.');
      return false;
    }

    return valido;
  }

  // =========================================================
  // VISTA PREVIA
  // =========================================================

  Future<void> _mostrarVistaPrevia() async {
    if (!_validarFormulario()) return;

    final conductor = _seleccionado!.data();

    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Vista previa del comunicado'),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'DESTINATARIO',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(_nombreConductor(conductor)),
                  Text(
                    'Placa: ${_placaConductor(conductor)}',
                  ),
                  const SizedBox(height: 20),
                  const Text(
                    'NOTIFICACIÓN EN EL CELULAR',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.notifications),
                      title: Text(
                        _tituloController.text.trim(),
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      subtitle: Text(
                        _mensajeController.text.trim(),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  const Text(
                    'CONTENIDO DEL COMUNICADO',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    _tituloController.text.trim(),
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    _mensajeController.text.trim(),
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(_contenidoController.text.trim()),
                  if (_accion == 'adquirir_suscripcion') ...[
                    const SizedBox(height: 20),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.amber,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Center(
                        child: Text(
                          'Adquirir suscripción',
                          style: TextStyle(
                            color: Colors.black,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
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
  }

  // =========================================================
  // CONFIRMAR ENVÍO
  // =========================================================

  Future<void> _confirmarEnvio() async {
    if (!_enviosHabilitados || _enviando) return;

    if (!_validarFormulario()) return;

    final confirmado = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Confirmar envío'),
          content: Text(
            '¿Deseas enviar este comunicado a '
                '${_nombreConductor(_seleccionado!.data())}?',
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
    if (!_enviosHabilitados ||
        _enviando ||
        _seleccionado == null) {
      return;
    }

    // Genera un ID local de 20 caracteres.
    // No crea ningún documento en Firestore.
    _operacionId ??=
        _firestore.collection('comunicados').doc().id;

    final datos = <String, dynamic>{
      'operacion_id': _operacionId,
      'tipo_envio': 'individual',
      'conductor_id': _seleccionado!.id,
      'titulo': _tituloController.text.trim(),
      'mensaje_corto': _mensajeController.text.trim(),
      'contenido': _contenidoController.text.trim(),
      'accion': _accion,
      'imagen_url': null,
    };

    setState(() {
      _enviando = true;
    });

    debugPrint('[COMUNICADOS] Iniciando envío individual');

    try {
      final callable = _functions.httpsCallable(
        'enviarComunicado',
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

  Widget _construirFormulario() {
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Nuevo comunicado',
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Envía información directamente a los conductores.',
            style: TextStyle(color: Colors.grey),
          ),
          const SizedBox(height: 24),

          // DESTINATARIOS
          const Text(
            '1. Destinatario',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 12),
          const ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.person_outline),
            title: Text('Conductor individual'),
          ),
          _construirDestinatario(),

          const SizedBox(height: 20),
          const Divider(),
          const SizedBox(height: 20),

          // CONTENIDO
          const Text(
            '2. Contenido del comunicado',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 16),

          TextFormField(
            controller: _tituloController,
            enabled: !_formularioBloqueado,
            maxLength: 100,
            decoration: const InputDecoration(
              labelText: 'Título',
              hintText: 'Ej. Nuevos planes de suscripción',
              border: OutlineInputBorder(),
            ),
            validator: (valor) =>
                _validarTexto(valor, 'El título', 100),
          ),

          const SizedBox(height: 12),

          TextFormField(
            controller: _mensajeController,
            enabled: !_formularioBloqueado,
            maxLength: 200,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: 'Mensaje corto',
              hintText: 'Escribe un resumen del comunicado',
              border: OutlineInputBorder(),
            ),
            validator: (valor) =>
                _validarTexto(valor, 'El mensaje corto', 200),
          ),

          const SizedBox(height: 12),

          TextFormField(
            controller: _contenidoController,
            enabled: !_formularioBloqueado,
            maxLength: 10000,
            minLines: 6,
            maxLines: 12,
            decoration: const InputDecoration(
              labelText: 'Contenido completo',
              hintText: 'Escribe la información para el conductor',
              alignLabelWithHint: true,
              border: OutlineInputBorder(),
            ),
            validator: (valor) =>
                _validarTexto(valor, 'El contenido', 10000),
          ),

          const SizedBox(height: 20),
          const Divider(),
          const SizedBox(height: 20),

          // ACCIÓN
          const Text(
            '3. Acción del comunicado',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 12),

          DropdownButtonFormField<String>(
            value: _accion,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Acción opcional',
              border: OutlineInputBorder(),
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

          const SizedBox(height: 24),

          if (!_enviosHabilitados)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.amber.shade50,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: Colors.amber.shade300,
                ),
              ),
              child: const Row(
                children: [
                  Icon(
                    Icons.info_outline,
                    color: Colors.orange,
                  ),
                  SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Módulo en preparación. '
                          'Los envíos estarán disponibles cuando '
                          'Meta X Conductor esté integrado.',
                    ),
                  ),
                ],
              ),
            ),

          if (_resultadoIncierto)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text(
                'El resultado del envío no está confirmado. '
                    'Se conserva el identificador de la operación '
                    'para evitar duplicados.',
                style: TextStyle(color: Colors.orange),
              ),
            ),

          const SizedBox(height: 24),

          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              OutlinedButton.icon(
                onPressed:
                _enviando ? null : _mostrarVistaPrevia,
                icon: const Icon(Icons.visibility_outlined),
                label: const Text('Vista previa'),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 18,
                  ),
                ),
              ),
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
                    horizontal: 24,
                    vertical: 18,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // =========================================================
  // PANTALLA PRINCIPAL
  // =========================================================

  @override
  Widget build(BuildContext context) {
    return MainLayout(
      pageTitle: 'Comunicaciones',
      content: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: 900,
            ),
            child: Card(
              elevation: 1,
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: _construirFormulario(),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
