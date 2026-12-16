import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../providers/operador_provider.dart';

class CategoriaComunicadoForm extends StatefulWidget {
  final Map<String, dynamic>? categoria;

  const CategoriaComunicadoForm({
    super.key,
    this.categoria,
  });

  @override
  State<CategoriaComunicadoForm> createState() =>
      _CategoriaComunicadoFormState();
}

class _CategoriaComunicadoFormState
    extends State<CategoriaComunicadoForm> {
  final _firestore = FirebaseFirestore.instance;

  final _functions = FirebaseFunctions.instanceFor(
    region: 'us-central1',
  );

  final _nombreController = TextEditingController();
  final _busquedaController = TextEditingController();

  String _tipo = 'dinamica';
  String _modo = 'todas';
  String _busqueda = '';

  bool _guardando = false;
  bool _calculando = false;
  bool _cargandoConductores = false;
  bool _conductoresCargados = false;
  bool _resultadoIncierto = false;

  String? _errorConductores;
  String? _operacionId;

  Map<String, dynamic>? _datosPendientes;
  Map<String, dynamic>? _resultado;

  final List<Map<String, dynamic>> _condiciones = [];
  final Set<String> _seleccionados = {};

  List<QueryDocumentSnapshot<Map<String, dynamic>>>
  _conductores = [];

  bool get _editando => widget.categoria != null;

  bool get _ocupado =>
      _guardando || _calculando;

  bool get _bloqueado =>
      _ocupado || _resultadoIncierto;

  static const _campos = <String, String>{
    'estado_suscripcion': 'Estado de suscripción',
    'tipo_suscripcion': 'Tipo de suscripción',
    'saldo_recarga': 'Saldo de recarga',
    'numero_viajes': 'Número de viajes',
    'fecha_registro': 'Fecha de registro',
    'calificacion': 'Calificación',
    'conectado': 'Conectado',
    'ultima_actividad': 'Última actividad',
    'app_version': 'Versión de la aplicación',
    'app_build_number': 'Número de compilación',
    'numero_cancelaciones': 'Número de cancelaciones',
    'elite': 'Conductor Elite',
    'escuadron': 'Escuadrón',
    'capitan': 'Capitán',
    'promocion_utilizada': 'Promoción utilizada',
    'prueba_utilizada': 'Prueba utilizada',
    'vehiculo_asignado': 'Vehículo asignado',
    'modelo_vehiculo_activo': 'Modelo del vehículo activo',
  };

  static const _operadores = <String, String>{
    'igual': 'Igual a',
    'mayor': 'Mayor que',
    'menor': 'Menor que',
    'mayor_igual': 'Mayor o igual a',
    'menor_igual': 'Menor o igual a',
    'antes': 'Antes de',
    'despues': 'Después de',
    'entre': 'Entre',
  };

  static const _estados = <String, String>{
    'sin_suscripcion': 'Sin suscripción registrada',
    'vencida': 'Vencida',
    'proxima': 'Próxima a vencer',
    'vigente': 'Vigente',
    'sin_vigencia': 'Sin vigencia',
  };

  static const _booleanos = {
    'conectado',
    'elite',
    'capitan',
    'promocion_utilizada',
    'prueba_utilizada',
    'vehiculo_asignado',
  };

  static const _fechas = {
    'fecha_registro',
    'ultima_actividad',
  };

  static const _enteros = {
    'numero_viajes',
    'app_build_number',
    'numero_cancelaciones',
    'escuadron',
    'modelo_vehiculo_activo',
  };

  static const _numericos = {
    'saldo_recarga',
    'calificacion',
    'numero_viajes',
    'app_build_number',
    'numero_cancelaciones',
    'modelo_vehiculo_activo',
  };

  static const _textos = {
    'tipo_suscripcion',
    'app_version',
  };

  @override
  void initState() {
    super.initState();

    final categoria = widget.categoria;

    if (categoria != null) {
      _nombreController.text =
          categoria['nombre'].toString();

      _tipo = categoria['tipo'].toString();

      _modo = categoria['modo_condiciones']
          ?.toString() ??
          'todas';

      final condiciones =
          categoria['condiciones'] as List? ?? [];

      for (final condicion in condiciones) {
        _condiciones.add(
          Map<String, dynamic>.from(condicion as Map),
        );
      }

      final ids =
          categoria['conductores_ids'] as List? ?? [];

      _seleccionados.addAll(
        ids.map((id) => id.toString()),
      );
    }

    if (_condiciones.isEmpty) {
      _condiciones.add(_nuevaCondicion());
    }

    final rol = (
        context.read<OperadorProvider>().rolActual ?? ''
    ).trim();

    if (_tipo == 'manual' &&
        (rol == 'Master' || rol == 'operadorFull')) {
      _cargarConductores();
    }
  }

  @override
  void dispose() {
    _nombreController.dispose();
    _busquedaController.dispose();
    super.dispose();
  }

  // =========================================================
  // CONDICIONES
  // =========================================================

  Map<String, dynamic> _nuevaCondicion() {
    return {
      'campo': 'estado_suscripcion',
      'operador': 'igual',
      'valor': 'vencida',
    };
  }

  List<String> _operadoresPermitidos(String campo) {
    if (_fechas.contains(campo)) {
      return ['antes', 'despues', 'entre'];
    }

    if (_numericos.contains(campo)) {
      return [
        'igual',
        'mayor',
        'menor',
        'mayor_igual',
        'menor_igual',
      ];
    }

    return ['igual'];
  }

  dynamic _valorInicial(String campo) {
    if (campo == 'estado_suscripcion') {
      return 'vencida';
    }

    if (_booleanos.contains(campo)) {
      return true;
    }

    return '';
  }

  void _actualizar(VoidCallback cambio) {
    if (_bloqueado) return;

    setState(() {
      cambio();
      _resultado = null;
    });
  }

  void _cambiarCampo(int indice, String campo) {
    _actualizar(() {
      _condiciones[indice] = {
        'campo': campo,
        'operador': _operadoresPermitidos(campo).first,
        'valor': _valorInicial(campo),
      };
    });
  }

  void _cambiarOperador(int indice, String operador) {
    _actualizar(() {
      final condicion = _condiciones[indice];

      condicion['operador'] = operador;

      if (_fechas.contains(condicion['campo'])) {
        condicion['valor'] =
        operador == 'entre' ? ['', ''] : '';
      }
    });
  }

  // =========================================================
  // CONDUCTORES
  // =========================================================

  String _texto(dynamic valor) {
    return valor?.toString().trim() ?? '';
  }

  String _nombreConductor(Map<String, dynamic> datos) {
    final nombre = (
        '${_texto(datos['01_Nombres'])} '
            '${_texto(datos['02_Apellidos'])}'
    ).trim();

    return nombre.isEmpty
        ? 'Conductor sin nombre'
        : nombre;
  }

  Future<void> _cargarConductores() async {
    if (_cargandoConductores ||
        _conductoresCargados) {
      return;
    }

    setState(() {
      _cargandoConductores = true;
      _errorConductores = null;
    });

    debugPrint('[CATEGORIAS] Cargando conductores elegibles');

    try {
      final snapshot = await _firestore
          .collection('Drivers')
          .where(
        'Verificacion_Status',
        isEqualTo: 'activado',
      )
          .where(
        '38_Esta_bloqueado',
        isEqualTo: false,
      )
          .get();

      final conductores = snapshot.docs.toList();

      conductores.sort((a, b) {
        return _nombreConductor(a.data())
            .toLowerCase()
            .compareTo(
          _nombreConductor(b.data()).toLowerCase(),
        );
      });

      if (!mounted) return;

      setState(() {
        _conductores = conductores;
        _conductoresCargados = true;
        _cargandoConductores = false;
      });

      debugPrint(
        '[CATEGORIAS] Conductores cargados: '
            '${conductores.length}',
      );
    } catch (error) {
      if (!mounted) return;

      setState(() {
        _cargandoConductores = false;
        _errorConductores =
        'No fue posible consultar los conductores.';
      });

      debugPrint('[CATEGORIAS] Error cargando conductores');
    }
  }

  List<QueryDocumentSnapshot<Map<String, dynamic>>>
  get _conductoresFiltrados {
    final consulta = _busqueda.trim().toLowerCase();

    if (consulta.isEmpty) {
      return _conductores;
    }

    return _conductores.where((documento) {
      final datos = documento.data();

      final campos = [
        _nombreConductor(datos),
        _texto(datos['03_Numero_Documento']),
        _texto(datos['07_Celular']),
        _texto(datos['vehiculoActivoId']),
      ];

      return campos.any(
            (campo) =>
            campo.toLowerCase().contains(consulta),
      );
    }).toList();
  }

  Set<String> get _seleccionadosNoDisponibles {
    if (!_conductoresCargados) return {};

    final disponibles =
    _conductores.map((c) => c.id).toSet();

    return _seleccionados.difference(disponibles);
  }

  // =========================================================
  // VALIDACIÓN Y DATOS
  // =========================================================

  void _mostrarMensaje(String mensaje) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(mensaje)),
    );
  }

  String _mensajeError(Object error) {
    if (error is FirebaseFunctionsException) {
      return error.message ??
          'No fue posible completar la operación.';
    }

    return 'No fue posible confirmar la operación.';
  }

  bool _fechaValida(String valor) {
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$')
        .hasMatch(valor)) {
      return false;
    }

    final fecha = DateTime.tryParse(valor);

    if (fecha == null) return false;

    return fecha.toIso8601String().substring(0, 10)
        == valor;
  }

  Map<String, dynamic>? _prepararDatos() {
    final nombre = _nombreController.text.trim();

    if (nombre.isEmpty || nombre.length > 100) {
      _mostrarMensaje(
        'Escribe un nombre válido para la categoría.',
      );
      return null;
    }

    final datos = <String, dynamic>{
      'nombre': nombre,
      'tipo': _tipo,
    };

    if (_tipo == 'manual') {
      if (!_conductoresCargados) {
        _mostrarMensaje(
          'Primero deben cargarse los conductores.',
        );
        return null;
      }

      if (_seleccionados.isEmpty ||
          _seleccionados.length > 2000) {
        _mostrarMensaje(
          'Selecciona entre 1 y 2000 conductores.',
        );
        return null;
      }

      if (_seleccionadosNoDisponibles.isNotEmpty) {
        _mostrarMensaje(
          'Retira los conductores que ya no son elegibles.',
        );
        return null;
      }

      datos['conductores_ids'] =
      _seleccionados.toList()..sort();

      return datos;
    }

    if (_condiciones.isEmpty ||
        _condiciones.length > 20) {
      _mostrarMensaje(
        'Configura entre 1 y 20 condiciones.',
      );
      return null;
    }

    final condiciones = <Map<String, dynamic>>[];

    for (int i = 0; i < _condiciones.length; i++) {
      final condicion = _condiciones[i];

      final campo = condicion['campo'].toString();
      final operador = condicion['operador'].toString();

      dynamic valor = condicion['valor'];

      if (!_campos.containsKey(campo) ||
          !_operadoresPermitidos(campo)
              .contains(operador)) {
        _mostrarMensaje(
          'La condición ${i + 1} no es válida.',
        );
        return null;
      }

      if (_enteros.contains(campo)) {
        final numero = int.tryParse(
          valor.toString().trim(),
        );

        if (numero == null ||
            numero < 0 ||
            numero > 9007199254740991) {
          _mostrarMensaje(
            'Ingresa un número entero válido '
                'en la condición ${i + 1}.',
          );
          return null;
        }

        valor = numero;
      } else if (_numericos.contains(campo)) {
        final numero = double.tryParse(
          valor.toString().trim().replaceAll(',', '.'),
        );

        if (numero == null || !numero.isFinite) {
          _mostrarMensaje(
            'Ingresa un número válido '
                'en la condición ${i + 1}.',
          );
          return null;
        }

        valor = numero;
      } else if (_textos.contains(campo)) {
        valor = valor.toString().trim();

        if (valor.isEmpty || valor.length > 100) {
          _mostrarMensaje(
            'Completa el valor de la condición ${i + 1}.',
          );
          return null;
        }
      } else if (_fechas.contains(campo)) {
        if (operador == 'entre') {
          if (valor is! List ||
              valor.length != 2 ||
              !_fechaValida(valor[0].toString()) ||
              !_fechaValida(valor[1].toString()) ||
              valor[0].toString().compareTo(
                valor[1].toString(),
              ) >
                  0) {
            _mostrarMensaje(
              'Selecciona un rango de fechas válido '
                  'en la condición ${i + 1}.',
            );
            return null;
          }

          valor = [
            valor[0].toString(),
            valor[1].toString(),
          ];
        } else {
          if (!_fechaValida(valor.toString())) {
            _mostrarMensaje(
              'Selecciona una fecha '
                  'en la condición ${i + 1}.',
            );
            return null;
          }
        }
      } else if (_booleanos.contains(campo)) {
        if (valor is! bool) {
          _mostrarMensaje(
            'Completa la condición ${i + 1}.',
          );
          return null;
        }
      } else if (campo == 'estado_suscripcion') {
        if (!_estados.containsKey(valor)) {
          _mostrarMensaje(
            'Selecciona un estado de suscripción.',
          );
          return null;
        }
      }

      condiciones.add({
        'campo': campo,
        'operador': operador,
        'valor': valor,
      });
    }

    datos['modo_condiciones'] = _modo;
    datos['condiciones'] = condiciones;

    return datos;
  }

  // =========================================================
  // CALCULAR DESTINATARIOS
  // =========================================================

  Future<void> _calcularDestinatarios() async {
    if (_bloqueado) return;

    final datos = _prepararDatos();

    if (datos == null) return;

    setState(() {
      _calculando = true;
      _resultado = null;
    });

    debugPrint('[CATEGORIAS] Calculando destinatarios');

    try {
      final respuesta = await _functions
          .httpsCallable(
        'previsualizarDestinatariosComunicados',
      )
          .call({
        'tipo': 'personalizada',
        'categoria': datos,
      });

      final resultado = Map<String, dynamic>.from(
        respuesta.data as Map,
      );

      if (!mounted) return;

      setState(() => _resultado = resultado);

      debugPrint(
        '[CATEGORIAS] Destinatarios: '
            '${resultado['total_destinatarios']}',
      );
    } catch (error) {
      _mostrarMensaje(_mensajeError(error));
    } finally {
      if (mounted) {
        setState(() => _calculando = false);
      }
    }
  }

  // =========================================================
  // GUARDAR CATEGORÍA
  // =========================================================

  Future<void> _guardar() async {
    if (_ocupado) return;

    final datos = _datosPendientes ?? _prepararDatos();

    if (datos == null) return;

    final Map<String, dynamic> solicitud;

    if (_editando) {
      solicitud = {
        ...datos,
        'categoriaId': widget.categoria!['id'],
      };
    } else {
      _operacionId ??= _firestore
          .collection('comunicados_categorias')
          .doc()
          .id;

      solicitud = {
        ...datos,
        'operacionId': _operacionId,
      };
    }

    setState(() {
      _guardando = true;
      _datosPendientes = datos;
    });

    debugPrint(
      '[CATEGORIAS] ${_editando ? "Editando" : "Creando"}',
    );

    try {
      final respuesta = await _functions
          .httpsCallable(
        _editando
            ? 'editarCategoriaComunicados'
            : 'crearCategoriaComunicados',
      )
          .call(solicitud);

      final resultado = Map<String, dynamic>.from(
        respuesta.data as Map,
      );

      final confirmado = _editando
          ? resultado['actualizado'] == true
          : resultado['creado'] == true;

      if (!confirmado) {
        throw StateError('Resultado no confirmado');
      }

      if (!mounted) return;

      setState(() {
        _guardando = false;
        _resultadoIncierto = false;
        _datosPendientes = null;
      });

      debugPrint('[CATEGORIAS] Operación confirmada');

      Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;

      final rechazoConfirmado =
          error is FirebaseFunctionsException &&
              {
                'invalid-argument',
                'permission-denied',
                'unauthenticated',
                'not-found',
                'failed-precondition',
                'already-exists',
              }.contains(error.code);

      setState(() {
        _guardando = false;

        if (rechazoConfirmado &&
            !_resultadoIncierto) {
          _datosPendientes = null;
          _operacionId = null;
        } else {
          _resultadoIncierto = true;
        }
      });

      _mostrarMensaje(
        rechazoConfirmado
            ? _mensajeError(error)
            : 'No se pudo confirmar el guardado. '
            'Se conservará la misma operación.',
      );

      debugPrint('[CATEGORIAS] Guardado no confirmado');
    }
  }

  // =========================================================
  // COMPONENTES VISUALES
  // =========================================================

  InputDecoration _decoracion(
      String etiqueta, {
        IconData? icono,
      }) {
    return InputDecoration(
      labelText: etiqueta,
      prefixIcon: icono == null ? null : Icon(icono),
      isDense: true,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(9),
      ),
    );
  }

  Widget _panel({
    required String titulo,
    required IconData icono,
    required Widget contenido,
    String? descripcion,
  }) {
    final tema = Theme.of(context);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: tema.cardColor,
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
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: Colors.amber.withOpacity(0.15),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(
                  icono,
                  color: Colors.amber.shade800,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment:
                  CrossAxisAlignment.start,
                  children: [
                    Text(
                      titulo,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (descripcion != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        descripcion,
                        style: tema.textTheme.bodySmall,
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

  Widget _selectorTipo({
    required String tipo,
    required String titulo,
    required String descripcion,
    required IconData icono,
  }) {
    final seleccionado = _tipo == tipo;
    final tema = Theme.of(context);

    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: _bloqueado
          ? null
          : () {
        _actualizar(() => _tipo = tipo);

        if (tipo == 'manual') {
          _cargarConductores();
        }
      },
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: seleccionado
              ? Colors.amber.withOpacity(0.12)
              : tema.cardColor,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: seleccionado
                ? Colors.amber
                : tema.dividerColor.withOpacity(0.4),
            width: seleccionado ? 1.5 : 1,
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icono, size: 26),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment:
                CrossAxisAlignment.start,
                children: [
                  Text(
                    titulo,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    descripcion,
                    style: tema.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            Icon(
              seleccionado
                  ? Icons.radio_button_checked
                  : Icons.radio_button_unchecked,
              color: seleccionado
                  ? Colors.amber.shade800
                  : Colors.grey,
              size: 20,
            ),
          ],
        ),
      ),
    );
  }

  Widget _panelConfiguracion() {
    return _panel(
      titulo: 'Información de la categoría',
      icono: Icons.category_outlined,
      contenido: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _nombreController,
            enabled: !_bloqueado,
            maxLength: 100,
            decoration: _decoracion(
              'Nombre de la categoría',
            ),
            onChanged: (_) => _actualizar(() {}),
          ),
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (context, constraints) {
              final dinamica = _selectorTipo(
                tipo: 'dinamica',
                titulo: 'Dinámica',
                descripcion:
                'Los conductores se seleccionan '
                    'automáticamente según las condiciones.',
                icono: Icons.filter_alt_outlined,
              );

              final manual = _selectorTipo(
                tipo: 'manual',
                titulo: 'Manual',
                descripcion:
                'Selecciona personalmente '
                    'los conductores del grupo.',
                icono: Icons.groups_outlined,
              );

              if (constraints.maxWidth >= 560) {
                return Row(
                  crossAxisAlignment:
                  CrossAxisAlignment.start,
                  children: [
                    Expanded(child: dinamica),
                    const SizedBox(width: 12),
                    Expanded(child: manual),
                  ],
                );
              }

              return Column(
                children: [
                  dinamica,
                  const SizedBox(height: 10),
                  manual,
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  // =========================================================
  // SELECTOR DE FECHAS
  // =========================================================

  Future<void> _seleccionarFecha(
      int indice, {
        int? posicion,
      }) async {
    if (_bloqueado) return;

    final valor = _condiciones[indice]['valor'];

    final actual = posicion == null
        ? valor.toString()
        : (valor as List)[posicion].toString();

    final primera = DateTime(1900);
    final ultima = DateTime(2100, 12, 31);

    var inicial =
        DateTime.tryParse(actual) ?? DateTime.now();

    if (inicial.isBefore(primera)) {
      inicial = primera;
    }

    if (inicial.isAfter(ultima)) {
      inicial = ultima;
    }

    final fecha = await showDatePicker(
      context: context,
      initialDate: inicial,
      firstDate: primera,
      lastDate: ultima,
    );

    if (!mounted || fecha == null) return;

    final texto =
    fecha.toIso8601String().substring(0, 10);

    _actualizar(() {
      if (posicion == null) {
        _condiciones[indice]['valor'] = texto;
      } else {
        final rango = List<dynamic>.from(
          _condiciones[indice]['valor'] as List,
        );

        rango[posicion] = texto;
        _condiciones[indice]['valor'] = rango;
      }
    });
  }

  Widget _botonFecha(
      int indice,
      String valor,
      String etiqueta, {
        int? posicion,
      }) {
    return OutlinedButton.icon(
      onPressed: _bloqueado
          ? null
          : () => _seleccionarFecha(
        indice,
        posicion: posicion,
      ),
      icon: const Icon(Icons.calendar_today_outlined),
      label: Text(
        valor.isEmpty ? etiqueta : valor,
      ),
    );
  }

  // =========================================================
  // EDITOR DE VALORES
  // =========================================================

  Widget _editorValor(int indice) {
    final condicion = _condiciones[indice];

    final campo = condicion['campo'].toString();
    final operador = condicion['operador'].toString();
    final valor = condicion['valor'];

    if (campo == 'estado_suscripcion') {
      return DropdownButtonFormField<String>(
        value: valor.toString(),
        isExpanded: true,
        decoration: _decoracion('Estado'),
        items: _estados.entries.map((entrada) {
          return DropdownMenuItem(
            value: entrada.key,
            child: Text(entrada.value),
          );
        }).toList(),
        onChanged: _bloqueado
            ? null
            : (nuevo) {
          if (nuevo == null) return;

          _actualizar(() {
            condicion['valor'] = nuevo;
          });
        },
      );
    }

    if (_booleanos.contains(campo)) {
      return DropdownButtonFormField<bool>(
        value: valor == true,
        isExpanded: true,
        decoration: _decoracion('Valor'),
        items: const [
          DropdownMenuItem(
            value: true,
            child: Text('Sí'),
          ),
          DropdownMenuItem(
            value: false,
            child: Text('No'),
          ),
        ],
        onChanged: _bloqueado
            ? null
            : (nuevo) {
          if (nuevo == null) return;

          _actualizar(() {
            condicion['valor'] = nuevo;
          });
        },
      );
    }

    if (_fechas.contains(campo)) {
      if (operador == 'entre') {
        final rango = valor as List;

        return Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _botonFecha(
              indice,
              rango[0].toString(),
              'Desde',
              posicion: 0,
            ),
            _botonFecha(
              indice,
              rango[1].toString(),
              'Hasta',
              posicion: 1,
            ),
          ],
        );
      }

      return _botonFecha(
        indice,
        valor.toString(),
        'Seleccionar fecha',
      );
    }

    return TextFormField(
      key: ObjectKey(condicion),
      initialValue: valor.toString(),
      enabled: !_bloqueado,
      keyboardType: _enteros.contains(campo)
          ? TextInputType.number
          : _numericos.contains(campo)
          ? const TextInputType.numberWithOptions(
        decimal: true,
        signed: true,
      )
          : TextInputType.text,
      decoration: _decoracion('Valor'),
      onChanged: (nuevo) {
        _actualizar(() {
          condicion['valor'] = nuevo;
        });
      },
    );
  }

  Widget _tarjetaCondicion(int indice) {
    final condicion = _condiciones[indice];

    final campo = condicion['campo'].toString();

    final selectorCampo = DropdownButtonFormField<String>(
      value: campo,
      isExpanded: true,
      decoration: _decoracion('Campo'),
      items: _campos.entries.map((entrada) {
        return DropdownMenuItem(
          value: entrada.key,
          child: Text(entrada.value),
        );
      }).toList(),
      onChanged: _bloqueado
          ? null
          : (valor) {
        if (valor == null) return;
        _cambiarCampo(indice, valor);
      },
    );

    final selectorOperador =
    DropdownButtonFormField<String>(
      value: condicion['operador'].toString(),
      isExpanded: true,
      decoration: _decoracion('Comparación'),
      items: _operadoresPermitidos(campo).map((valor) {
        return DropdownMenuItem(
          value: valor,
          child: Text(_operadores[valor]!),
        );
      }).toList(),
      onChanged: _bloqueado
          ? null
          : (valor) {
        if (valor == null) return;
        _cambiarOperador(indice, valor);
      },
    );

    return Container(
      key: ObjectKey(condicion),
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: Theme.of(context)
              .dividerColor
              .withOpacity(0.35),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Condición ${indice + 1}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Eliminar condición',
                onPressed: _bloqueado ||
                    _condiciones.length == 1
                    ? null
                    : () {
                  _actualizar(() {
                    _condiciones.removeAt(indice);
                  });
                },
                icon: const Icon(
                  Icons.delete_outline,
                  color: Colors.red,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth >= 650) {
                return Row(
                  crossAxisAlignment:
                  CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      flex: 4,
                      child: selectorCampo,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 3,
                      child: selectorOperador,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 4,
                      child: _editorValor(indice),
                    ),
                  ],
                );
              }

              return Column(
                crossAxisAlignment:
                CrossAxisAlignment.stretch,
                children: [
                  selectorCampo,
                  const SizedBox(height: 12),
                  selectorOperador,
                  const SizedBox(height: 12),
                  _editorValor(indice),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _panelCondiciones() {
    return _panel(
      titulo: 'Condiciones de selección',
      icono: Icons.filter_alt_outlined,
      descripcion:
      'Define qué conductores pertenecen a la categoría.',
      contenido: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DropdownButtonFormField<String>(
            value: _modo,
            isExpanded: true,
            decoration: _decoracion(
              'Regla de coincidencia',
            ),
            items: const [
              DropdownMenuItem(
                value: 'todas',
                child: Text(
                  'Cumplir TODAS las condiciones',
                ),
              ),
              DropdownMenuItem(
                value: 'alguna',
                child: Text(
                  'Cumplir AL MENOS UNA condición',
                ),
              ),
            ],
            onChanged: _bloqueado
                ? null
                : (valor) {
              if (valor == null) return;
              _actualizar(() => _modo = valor);
            },
          ),
          const SizedBox(height: 18),
          ...List.generate(
            _condiciones.length,
            _tarjetaCondicion,
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: _bloqueado ||
                  _condiciones.length >= 20
                  ? null
                  : () {
                _actualizar(() {
                  _condiciones.add(
                    _nuevaCondicion(),
                  );
                });
              },
              icon: const Icon(Icons.add),
              label: const Text('Agregar condición'),
            ),
          ),
        ],
      ),
    );
  }

  // =========================================================
  // SELECCIÓN MANUAL
  // =========================================================

  Widget _panelConductores() {
    final conductores = _conductoresFiltrados;
    final noDisponibles = _seleccionadosNoDisponibles;

    return _panel(
      titulo: 'Seleccionar conductores',
      icono: Icons.groups_outlined,
      descripcion:
      'Solo conductores activados y no bloqueados.',
      contenido: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_cargandoConductores)
            const LinearProgressIndicator()
          else if (_errorConductores != null)
            Text(_errorConductores!)
          else ...[
              TextField(
                controller: _busquedaController,
                enabled: !_bloqueado,
                decoration: _decoracion(
                  'Nombre, documento, celular o placa',
                  icono: Icons.search,
                ),
                onChanged: (valor) {
                  setState(() => _busqueda = valor);
                },
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 12,
                runSpacing: 8,
                crossAxisAlignment:
                WrapCrossAlignment.center,
                children: [
                  Text(
                    '${_seleccionados.length} seleccionados',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    '${conductores.length} resultados',
                  ),
                  TextButton(
                    onPressed: _bloqueado ||
                        conductores.isEmpty
                        ? null
                        : () {
                      final nuevos = {
                        ..._seleccionados,
                        ...conductores.map((c) => c.id),
                      };

                      if (nuevos.length > 2000) {
                        _mostrarMensaje(
                          'Máximo 2000 conductores.',
                        );
                        return;
                      }

                      _actualizar(() {
                        _seleccionados.addAll(nuevos);
                      });
                    },
                    child: const Text(
                      'Seleccionar resultados',
                    ),
                  ),
                  TextButton(
                    onPressed: _bloqueado ||
                        _seleccionados.isEmpty
                        ? null
                        : () {
                      _actualizar(
                        _seleccionados.clear,
                      );
                    },
                    child: const Text('Limpiar selección'),
                  ),
                ],
              ),
              if (noDisponibles.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  '${noDisponibles.length} conductores '
                      'seleccionados ya no son elegibles.',
                  style: const TextStyle(
                    color: Colors.red,
                  ),
                ),
                TextButton(
                  onPressed: _bloqueado
                      ? null
                      : () {
                    _actualizar(() {
                      _seleccionados.removeAll(
                        noDisponibles,
                      );
                    });
                  },
                  child: const Text(
                    'Retirar conductores no elegibles',
                  ),
                ),
              ],
              const SizedBox(height: 10),
              if (conductores.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(
                    child: Text(
                      'No se encontraron conductores.',
                    ),
                  ),
                )
              else
                SizedBox(
                  height: 390,
                  child: ListView.separated(
                    primary: false,
                    itemCount: conductores.length,
                    separatorBuilder: (_, __) =>
                    const Divider(height: 1),
                    itemBuilder: (context, indice) {
                      final conductor = conductores[indice];
                      final datos = conductor.data();

                      return CheckboxListTile(
                        dense: true,
                        controlAffinity:
                        ListTileControlAffinity.leading,
                        value: _seleccionados.contains(
                          conductor.id,
                        ),
                        title: Text(
                          _nombreConductor(datos),
                        ),
                        subtitle: Text(
                          'Documento: '
                              '${_texto(datos['03_Numero_Documento'])}'
                              ' · Placa: '
                              '${_texto(datos['vehiculoActivoId'])}',
                        ),
                        onChanged: _bloqueado
                            ? null
                            : (seleccionado) {
                          if (seleccionado == true &&
                              _seleccionados.length >=
                                  2000) {
                            _mostrarMensaje(
                              'Máximo 2000 conductores.',
                            );
                            return;
                          }

                          _actualizar(() {
                            if (seleccionado == true) {
                              _seleccionados.add(
                                conductor.id,
                              );
                            } else {
                              _seleccionados.remove(
                                conductor.id,
                              );
                            }
                          });
                        },
                      );
                    },
                  ),
                ),
            ],
        ],
      ),
    );
  }

  // =========================================================
  // RESUMEN
  // =========================================================

  Widget _filaResumen(String etiqueta, String valor) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: Text(etiqueta)),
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
    return _panel(
      titulo: 'Resumen de categoría',
      icono: Icons.analytics_outlined,
      contenido: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _filaResumen(
            'Nombre',
            _nombreController.text.trim().isEmpty
                ? 'Sin definir'
                : _nombreController.text.trim(),
          ),
          const Divider(height: 1),
          _filaResumen(
            'Tipo',
            _tipo == 'dinamica' ? 'Dinámica' : 'Manual',
          ),
          const Divider(height: 1),
          if (_tipo == 'dinamica') ...[
            _filaResumen(
              'Condiciones',
              '${_condiciones.length}',
            ),
            const Divider(height: 1),
            _filaResumen(
              'Coincidencia',
              _modo == 'todas' ? 'Todas' : 'Alguna',
            ),
          ] else
            _filaResumen(
              'Seleccionados',
              '${_seleccionados.length}',
            ),
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: Colors.amber.withOpacity(0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Column(
              children: [
                const Text(
                  'DESTINATARIOS ELEGIBLES',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  _resultado == null
                      ? '—'
                      : '${_resultado!['total_destinatarios']}',
                  style: const TextStyle(
                    fontSize: 44,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if (_resultado == null)
                  const Text(
                    'Pendiente de calcular',
                    style: TextStyle(fontSize: 12),
                  ),
              ],
            ),
          ),
          if (_resultado != null) ...[
            const SizedBox(height: 14),
            _filaResumen(
              'Con token',
              '${_resultado!['total_con_token']}',
            ),
            _filaResumen(
              'Sin token',
              '${_resultado!['total_sin_token']}',
            ),
            _filaResumen(
              'No elegibles',
              '${_resultado!['excluidos_no_elegibles']}',
            ),
            _filaResumen(
              'No cumplen condiciones',
              '${_resultado!['excluidos_condiciones']}',
            ),
          ],
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: _bloqueado
                ? null
                : _calcularDestinatarios,
            icon: _calculando
                ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2,
              ),
            )
                : const Icon(Icons.groups_outlined),
            label: Text(
              _calculando
                  ? 'Calculando...'
                  : 'Calcular destinatarios',
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            'La cantidad de destinatarios se calcula '
                'con la información disponible en Firebase. '
                'Puede variar antes de un envío.',
            style: TextStyle(fontSize: 12),
          ),
        ],
      ),
    );
  }

  Widget _panelInformacion() {
    return _panel(
      titulo: 'Funcionamiento',
      icono: Icons.info_outline,
      contenido: Text(
        _tipo == 'dinamica'
            ? 'La categoría se actualizará automáticamente '
            'según las condiciones configuradas. '
            'No es necesario agregar o retirar '
            'conductores manualmente.'
            : 'La categoría conservará los conductores '
            'seleccionados. Antes de cada envío, '
            'el sistema comprobará nuevamente '
            'que sean elegibles.',
        style: const TextStyle(height: 1.5),
      ),
    );
  }

  Widget _acciones() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_resultadoIncierto) ...[
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.amber.withOpacity(0.15),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Text(
              'El guardado no pudo confirmarse. '
                  'Los datos permanecen bloqueados para '
                  'conservar la misma operación y evitar '
                  'duplicados.',
            ),
          ),
          const SizedBox(height: 14),
        ],
        Wrap(
          alignment: WrapAlignment.end,
          spacing: 12,
          runSpacing: 10,
          children: [
            OutlinedButton(
              onPressed: _bloqueado
                  ? null
                  : () => Navigator.pop(context),
              child: const Text('Cancelar'),
            ),
            ElevatedButton.icon(
              onPressed: _ocupado ? null : _guardar,
              icon: _guardando
                  ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                ),
              )
                  : const Icon(Icons.save_outlined),
              label: Text(
                _guardando
                    ? 'Guardando...'
                    : _resultadoIncierto
                    ? 'Confirmar guardado'
                    : _editando
                    ? 'Guardar cambios'
                    : 'Crear categoría',
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.amber,
                foregroundColor: Colors.black,
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 16,
                ),
              ),
            ),
          ],
        ),
      ],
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

    final autorizado =
        rol == 'Master' || rol == 'operadorFull';

    if (!autorizado) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('Categorías'),
        ),
        body: const Center(
          child: Text('No tienes permiso para esta operación.'),
        ),
      );
    }

    return PopScope(
      canPop: !_bloqueado,
      child: Scaffold(
        backgroundColor: tema.scaffoldBackgroundColor,
        appBar: AppBar(
          title: Text(
            _editando
                ? 'Editar categoría'
                : 'Nueva categoría',
          ),
          backgroundColor: Colors.amber,
          foregroundColor: Colors.black,
          automaticallyImplyLeading: !_bloqueado,
        ),
        body: LayoutBuilder(
          builder: (context, constraints) {
            final compacto = constraints.maxWidth < 600;

            return SingleChildScrollView(
              padding: EdgeInsets.all(
                compacto ? 12 : 24,
              ),
              child: LayoutBuilder(
                builder: (context, espacio) {
                  final dosColumnas =
                      espacio.maxWidth >= 1000;

                  final editor = Column(
                    crossAxisAlignment:
                    CrossAxisAlignment.stretch,
                    children: [
                      _panelConfiguracion(),
                      const SizedBox(height: 16),
                      if (_tipo == 'dinamica')
                        _panelCondiciones()
                      else
                        _panelConductores(),
                    ],
                  );

                  final resumen = Column(
                    crossAxisAlignment:
                    CrossAxisAlignment.stretch,
                    children: [
                      _panelResumen(),
                      const SizedBox(height: 16),
                      _panelInformacion(),
                    ],
                  );

                  return Column(
                    crossAxisAlignment:
                    CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        _editando
                            ? 'Configurar categoría'
                            : 'Crear grupo de destinatarios',
                        style: tema.textTheme.headlineSmall
                            ?.copyWith(
                          fontWeight: FontWeight.w800,
                          fontSize: compacto ? 22 : 28,
                        ),
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'Personaliza los destinatarios '
                            'de tus comunicaciones.',
                      ),
                      const SizedBox(height: 22),
                      if (dosColumnas)
                        Row(
                          crossAxisAlignment:
                          CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              flex: 7,
                              child: editor,
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              flex: 3,
                              child: resumen,
                            ),
                          ],
                        )
                      else ...[
                        editor,
                        const SizedBox(height: 16),
                        resumen,
                      ],
                      const SizedBox(height: 20),
                      _acciones(),
                    ],
                  );
                },
              ),
            );
          },
        ),
      ),
    );
  }
}