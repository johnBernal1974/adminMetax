import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../providers/operador_provider.dart';
import 'categoria_comunicado_form.dart';

class CategoriasComunicadosPage extends StatefulWidget {
  const CategoriasComunicadosPage({super.key});

  @override
  State<CategoriasComunicadosPage> createState() =>
      _CategoriasComunicadosPageState();
}

class _CategoriasComunicadosPageState
    extends State<CategoriasComunicadosPage> {

  final _functions = FirebaseFunctions.instanceFor(
    region: 'us-central1',
  );

  final _busquedaController = TextEditingController();

  List<Map<String, dynamic>> _categorias = [];

  bool _cargando = true;
  bool _procesando = false;

  String? _error;
  int _totalInvalidas = 0;

  String _busqueda = '';
  String _filtroTipo = 'todas';
  String _filtroEstado = 'todas';

  static const Map<String, String> _nombresCampos = {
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
  };

  static const Map<String, String> _nombresOperadores = {
    'igual': 'Igual a',
    'mayor': 'Mayor que',
    'menor': 'Menor que',
    'mayor_igual': 'Mayor o igual a',
    'menor_igual': 'Menor o igual a',
    'antes': 'Antes de',
    'despues': 'Después de',
    'entre': 'Entre',
  };

  static const Map<String, String> _estadosSuscripcion = {
    'sin_suscripcion': 'Sin suscripción registrada',
    'vencida': 'Vencida',
    'proxima': 'Próxima a vencer',
    'vigente': 'Vigente',
    'sin_vigencia': 'Sin vigencia',
  };

  @override
  void initState() {
    super.initState();

    final rol = (
        context.read<OperadorProvider>().rolActual ?? ''
    ).trim();

    if (rol == 'Master' || rol == 'operadorFull') {
      _cargarCategorias();
    } else {
      _cargando = false;
    }
  }

  @override
  void dispose() {
    _busquedaController.dispose();
    super.dispose();
  }

  // =========================================================
  // COMUNICACIÓN CON BACKEND
  // =========================================================

  Future<Map<String, dynamic>> _llamarFuncion(
      String nombre,
      Map<String, dynamic> datos,
      ) async {
    final respuesta = await _functions
        .httpsCallable(nombre)
        .call(datos);

    return Map<String, dynamic>.from(
      respuesta.data as Map,
    );
  }

  String _mensajeError(Object error) {
    if (error is FirebaseFunctionsException) {
      return error.message ??
          'No fue posible completar la operación.';
    }

    return 'Ocurrió un error inesperado.';
  }

  void _mostrarMensaje(String mensaje) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(mensaje)),
    );
  }

  Future<void> _cargarCategorias() async {
    if (!mounted) return;

    setState(() {
      _cargando = true;
      _error = null;
    });

    debugPrint('[CATEGORIAS] Consultando categorías');

    try {
      final resultado = await _llamarFuncion(
        'listarCategoriasComunicados',
        {},
      );

      final lista = resultado['categorias'] as List;

      final categorias = lista.map((item) {
        return Map<String, dynamic>.from(item as Map);
      }).toList();

      if (!mounted) return;

      setState(() {
        _categorias = categorias;
        _totalInvalidas =
            (resultado['total_invalidas'] as num?)?.toInt() ?? 0;

        _cargando = false;
      });

      debugPrint(
        '[CATEGORIAS] Consulta completada: '
            '${categorias.length}',
      );
    } catch (error) {
      debugPrint('[CATEGORIAS] Error consultando categorías');

      if (!mounted) return;

      setState(() {
        _cargando = false;
        _error = _mensajeError(error);
      });
    }
  }

  // =========================================================
  // FILTROS E INDICADORES
  // =========================================================

  int get _totalActivas => _categorias
      .where((c) => c['habilitada'] == true)
      .length;

  int get _totalDeshabilitadas =>
      _categorias.length - _totalActivas;

  int get _totalDinamicas => _categorias
      .where((c) => c['tipo'] == 'dinamica')
      .length;

  int get _totalManuales => _categorias
      .where((c) => c['tipo'] == 'manual')
      .length;

  List<Map<String, dynamic>> get _categoriasFiltradas {
    final consulta = _busqueda.trim().toLowerCase();

    return _categorias.where((categoria) {
      final nombre = (
          categoria['nombre'] ?? ''
      ).toString().toLowerCase();

      if (consulta.isNotEmpty &&
          !nombre.contains(consulta)) {
        return false;
      }

      if (_filtroTipo != 'todas' &&
          categoria['tipo'] != _filtroTipo) {
        return false;
      }

      if (_filtroEstado == 'activas' &&
          categoria['habilitada'] != true) {
        return false;
      }

      if (_filtroEstado == 'deshabilitadas' &&
          categoria['habilitada'] == true) {
        return false;
      }

      return true;
    }).toList();
  }

  Future<void> _abrirFormularioCategoria({
    Map<String, dynamic>? categoria,
  }) async {
    if (_procesando || _cargando) return;

    final resultado = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => CategoriaComunicadoForm(
          categoria: categoria,
        ),
      ),
    );

    if (!mounted) return;

    if (resultado == true) {
      _mostrarMensaje(
        categoria == null
            ? 'Categoría creada correctamente.'
            : 'Categoría actualizada correctamente.',
      );

      await _cargarCategorias();
    }
  }

  String _formatearCondicion(Map condicion) {
    final campo = condicion['campo'].toString();
    final operador = condicion['operador'].toString();

    final valor = condicion['valor'];

    String textoValor;

    if (valor is bool) {
      textoValor = valor ? 'Sí' : 'No';
    } else if (valor is List) {
      textoValor = valor.join(' y ');
    } else if (campo == 'estado_suscripcion') {
      textoValor = _estadosSuscripcion[valor] ??
          valor.toString();
    } else {
      textoValor = valor.toString();
    }

    return '${_nombresCampos[campo] ?? campo} '
        '${_nombresOperadores[operador] ?? operador} '
        '$textoValor';
  }

  // =========================================================
  // CAMBIAR ESTADO
  // =========================================================

  Future<void> _cambiarEstado(
      Map<String, dynamic> categoria,
      ) async {
    if (_procesando || _cargando) return;

    final habilitar = categoria['habilitada'] != true;

    final confirmado = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(
            habilitar
                ? 'Habilitar categoría'
                : 'Deshabilitar categoría',
          ),
          content: Text(
            habilitar
                ? '¿Deseas habilitar "${categoria['nombre']}"?'
                : 'La categoría "${categoria['nombre']}" '
                'dejará de estar disponible para nuevos '
                'envíos, pero conservará su información.',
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
              child: const Text('Confirmar'),
            ),
          ],
        );
      },
    );

    if (!mounted ||
        confirmado != true ||
        _procesando ||
        _cargando) {
      return;
    }

    setState(() => _procesando = true);

    debugPrint('[CATEGORIAS] Cambiando estado');

    try {
      final resultado = await _llamarFuncion(
        'cambiarEstadoCategoriaComunicados',
        {
          'categoriaId': categoria['id'],
          'habilitada': habilitar,
        },
      );

      if (resultado['actualizado'] != true) {
        throw StateError('Resultado no confirmado');
      }

      if (!mounted) return;

      _mostrarMensaje(
        habilitar
            ? 'Categoría habilitada correctamente.'
            : 'Categoría deshabilitada correctamente.',
      );
    } catch (error) {
      if (!mounted) return;

      _mostrarMensaje(
        '${_mensajeError(error)} '
            'Se consultará nuevamente el estado.',
      );
    } finally {
      if (mounted) {
        await _cargarCategorias();

        if (mounted) {
          setState(() => _procesando = false);
        }
      }
    }
  }

  // =========================================================
  // PREVISUALIZAR DESTINATARIOS
  // =========================================================

  Future<void> _previsualizarCategoria(
      Map<String, dynamic> categoria,
      ) async {
    if (_procesando ||
        _cargando ||
        categoria['habilitada'] != true) {
      return;
    }

    setState(() => _procesando = true);

    debugPrint('[CATEGORIAS] Calculando destinatarios');

    try {
      final resultado = await _llamarFuncion(
        'previsualizarDestinatariosComunicados',
        {
          'tipo': 'guardada',
          'categoriaId': categoria['id'],
        },
      );

      if (!mounted) return;

      await showDialog<void>(
        context: context,
        builder: (dialogContext) {
          return AlertDialog(
            title: Text(
              categoria['nombre'].toString(),
            ),
            content: SizedBox(
              width: 440,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment:
                  CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: Colors.amber.withOpacity(0.12),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Column(
                        children: [
                          const Text(
                            'DESTINATARIOS ELEGIBLES',
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 12,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            '${resultado['total_destinatarios']}',
                            style: const TextStyle(
                              fontSize: 42,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    _filaDato(
                      'Conductores consultados',
                      resultado['total_consultados'],
                    ),
                    _filaDato(
                      'Con token de notificación',
                      resultado['total_con_token'],
                    ),
                    _filaDato(
                      'Sin token de notificación',
                      resultado['total_sin_token'],
                    ),
                    _filaDato(
                      'No elegibles',
                      resultado['excluidos_no_elegibles'],
                    ),
                    _filaDato(
                      'No cumplen las condiciones',
                      resultado['excluidos_condiciones'],
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Resultado calculado en este momento. '
                          'Los destinatarios pueden cambiar antes '
                          'de realizar un envío.',
                      style: TextStyle(fontSize: 12),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () =>
                    Navigator.pop(dialogContext),
                child: const Text('Cerrar'),
              ),
            ],
          );
        },
      );
    } catch (error) {
      _mostrarMensaje(_mensajeError(error));
    } finally {
      if (mounted) {
        setState(() => _procesando = false);
      }
    }
  }

  Widget _filaDato(String etiqueta, dynamic valor) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Expanded(child: Text(etiqueta)),
          const SizedBox(width: 12),
          Text(
            valor.toString(),
            style: const TextStyle(
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }

  // =========================================================
  // COMPONENTES VISUALES
  // =========================================================

  Widget _superficie({
    required Widget child,
    EdgeInsetsGeometry padding =
    const EdgeInsets.all(16),
  }) {
    final tema = Theme.of(context);

    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: tema.cardColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: tema.dividerColor.withOpacity(0.25),
        ),
      ),
      child: child,
    );
  }

  Widget _indicador({
    required String titulo,
    required int valor,
    required IconData icono,
    required Color color,
  }) {
    return _superficie(
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: color.withOpacity(0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              icono,
              color: color,
              size: 22,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment:
              CrossAxisAlignment.start,
              children: [
                Text(
                  '$valor',
                  style: const TextStyle(
                    fontSize: 25,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  titulo,
                  style: const TextStyle(fontSize: 12),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _indicadores() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final ancho = constraints.maxWidth;

        final columnas = ancho >= 1050
            ? 5
            : ancho >= 650
            ? 3
            : ancho >= 350
            ? 2
            : 1;

        final anchoTarjeta =
            (ancho - (columnas - 1) * 12) / columnas;

        final indicadores = [
          _indicador(
            titulo: 'Total categorías',
            valor: _categorias.length,
            icono: Icons.category_outlined,
            color: Colors.blue,
          ),
          _indicador(
            titulo: 'Activas',
            valor: _totalActivas,
            icono: Icons.check_circle_outline,
            color: Colors.green,
          ),
          _indicador(
            titulo: 'Deshabilitadas',
            valor: _totalDeshabilitadas,
            icono: Icons.pause_circle_outline,
            color: Colors.grey,
          ),
          _indicador(
            titulo: 'Dinámicas',
            valor: _totalDinamicas,
            icono: Icons.filter_alt_outlined,
            color: Colors.deepPurple,
          ),
          _indicador(
            titulo: 'Manuales',
            valor: _totalManuales,
            icono: Icons.people_outline,
            color: Colors.orange,
          ),
        ];

        return Wrap(
          spacing: 12,
          runSpacing: 12,
          children: indicadores.map((widget) {
            return SizedBox(
              width: anchoTarjeta,
              child: widget,
            );
          }).toList(),
        );
      },
    );
  }

  InputDecoration _decoracion({
    required String etiqueta,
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

  Widget _filtros() {
    return _superficie(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final amplio = constraints.maxWidth >= 650;

          final buscador = TextField(
            controller: _busquedaController,
            decoration: _decoracion(
              etiqueta: 'Buscar categoría',
              icono: Icons.search,
            ),
            onChanged: (valor) {
              setState(() => _busqueda = valor);
            },
          );

          final tipo = DropdownButtonFormField<String>(
            value: _filtroTipo,
            isExpanded: true,
            decoration: _decoracion(
              etiqueta: 'Tipo',
            ),
            items: const [
              DropdownMenuItem(
                value: 'todas',
                child: Text('Todos los tipos'),
              ),
              DropdownMenuItem(
                value: 'dinamica',
                child: Text('Dinámicas'),
              ),
              DropdownMenuItem(
                value: 'manual',
                child: Text('Manuales'),
              ),
            ],
            onChanged: (valor) {
              if (valor == null) return;

              setState(() => _filtroTipo = valor);
            },
          );

          final estado = DropdownButtonFormField<String>(
            value: _filtroEstado,
            isExpanded: true,
            decoration: _decoracion(
              etiqueta: 'Estado',
            ),
            items: const [
              DropdownMenuItem(
                value: 'todas',
                child: Text('Todos los estados'),
              ),
              DropdownMenuItem(
                value: 'activas',
                child: Text('Activas'),
              ),
              DropdownMenuItem(
                value: 'deshabilitadas',
                child: Text('Deshabilitadas'),
              ),
            ],
            onChanged: (valor) {
              if (valor == null) return;

              setState(() => _filtroEstado = valor);
            },
          );

          if (amplio) {
            return Row(
              children: [
                Expanded(flex: 4, child: buscador),
                const SizedBox(width: 12),
                Expanded(flex: 2, child: tipo),
                const SizedBox(width: 12),
                Expanded(flex: 2, child: estado),
              ],
            );
          }

          return Column(
            children: [
              buscador,
              const SizedBox(height: 12),
              tipo,
              const SizedBox(height: 12),
              estado,
            ],
          );
        },
      ),
    );
  }

  Widget _etiqueta(String texto, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 10,
        vertical: 5,
      ),
      decoration: BoxDecoration(
        color: color.withOpacity(0.12),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: color.withOpacity(0.35),
        ),
      ),
      child: Text(
        texto,
        style: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _tarjetaCategoria(
      Map<String, dynamic> categoria,
      ) {
    final dinamica = categoria['tipo'] == 'dinamica';
    final activa = categoria['habilitada'] == true;

    final condiciones =
        categoria['condiciones'] as List? ?? [];

    final conductores =
        categoria['conductores_ids'] as List? ?? [];

    final tema = Theme.of(context);

    return _superficie(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment:
            CrossAxisAlignment.start,
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: Colors.amber.withOpacity(0.15),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  dinamica
                      ? Icons.filter_alt_outlined
                      : Icons.groups_outlined,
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
                      categoria['nombre'].toString(),
                      style: tema.textTheme.titleMedium
                          ?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 7),
                    Wrap(
                      spacing: 7,
                      runSpacing: 7,
                      children: [
                        _etiqueta(
                          dinamica ? 'Dinámica' : 'Manual',
                          dinamica
                              ? Colors.deepPurple
                              : Colors.orange,
                        ),
                        _etiqueta(
                          activa
                              ? 'Activa'
                              : 'Deshabilitada',
                          activa
                              ? Colors.green
                              : Colors.grey,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              PopupMenuButton<String>(
                enabled: !_procesando && !_cargando,
                tooltip: 'Acciones de categoría',
                onSelected: (accion) {
                  if (accion == 'editar') {
                    _abrirFormularioCategoria(
                      categoria: categoria,
                    );
                  } else if (accion == 'previsualizar') {
                    _previsualizarCategoria(categoria);
                  } else if (accion == 'estado') {
                    _cambiarEstado(categoria);
                  }
                },
                itemBuilder: (context) => [
                  const PopupMenuItem(
                    value: 'editar',
                    child: Row(
                      children: [
                        Icon(Icons.edit_outlined, size: 19),
                        SizedBox(width: 10),
                        Text('Editar categoría'),
                      ],
                    ),
                  ),
                  if (activa)
                    const PopupMenuItem(
                      value: 'previsualizar',
                      child: Text('Calcular destinatarios'),
                    ),
                  PopupMenuItem(
                    value: 'estado',
                    child: Text(
                      activa
                          ? 'Deshabilitar'
                          : 'Habilitar',
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 16),
          const Divider(height: 1),
          const SizedBox(height: 14),

          if (dinamica) ...[
            Text(
              categoria['modo_condiciones'] == 'todas'
                  ? 'Debe cumplir todas las condiciones'
                  : 'Debe cumplir alguna condición',
              style: const TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 12,
              ),
            ),
            const SizedBox(height: 10),
            ...condiciones.map((condicion) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  crossAxisAlignment:
                  CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.check_circle_outline,
                      size: 16,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _formatearCondicion(
                          condicion as Map,
                        ),
                        style: const TextStyle(
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }),
          ] else
            Row(
              children: [
                const Icon(
                  Icons.people_outline,
                  size: 19,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${conductores.length} '
                        'conductores seleccionados',
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),

          const SizedBox(height: 12),
          const Divider(height: 1),
          const SizedBox(height: 12),

          Text(
            'Actualizado por: '
                '${categoria['actualizado_por_nombre'] ?? ''}',
            style: tema.textTheme.bodySmall,
          ),

          if (activa) ...[
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerRight,
              child: OutlinedButton.icon(
                onPressed: _procesando || _cargando
                    ? null
                    : () =>
                    _previsualizarCategoria(categoria),
                icon: const Icon(
                  Icons.groups_outlined,
                  size: 18,
                ),
                label: const Text('Calcular destinatarios'),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _estadoVacio() {
    final sinCategorias = _categorias.isEmpty;

    return _superficie(
      padding: const EdgeInsets.all(36),
      child: Column(
        children: [
          Icon(
            sinCategorias
                ? Icons.category_outlined
                : Icons.search_off,
            size: 54,
            color: Colors.grey,
          ),
          const SizedBox(height: 14),
          Text(
            sinCategorias
                ? 'Aún no tienes categorías'
                : 'No se encontraron categorías',
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            sinCategorias
                ? 'Crea categorías para organizar '
                'a tus conductores.'
                : 'Modifica los filtros de búsqueda.',
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  Widget _listadoCategorias() {
    final categorias = _categoriasFiltradas;

    if (categorias.isEmpty) {
      return _estadoVacio();
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final ancho = constraints.maxWidth;

        final columnas = ancho >= 1350
            ? 3
            : ancho >= 800
            ? 2
            : 1;

        final anchoTarjeta =
            (ancho - (columnas - 1) * 14) / columnas;

        return Wrap(
          spacing: 14,
          runSpacing: 14,
          children: categorias.map((categoria) {
            return SizedBox(
              width: anchoTarjeta,
              child: _tarjetaCategoria(categoria),
            );
          }).toList(),
        );
      },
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
          child: Text(
            'No tienes permiso para gestionar categorías.',
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: tema.scaffoldBackgroundColor,
      appBar: AppBar(
        title: const Text('Gestión de categorías'),
        backgroundColor: Colors.amber,
        foregroundColor: Colors.black,
        actions: [
          IconButton(
            tooltip: 'Actualizar categorías',
            onPressed: _cargando || _procesando
                ? null
                : _cargarCategorias,
            icon: const Icon(Icons.refresh),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final compacto = constraints.maxWidth < 600;

          return SingleChildScrollView(
            padding: EdgeInsets.all(
              compacto ? 12 : 24,
            ),
            child: Column(
              crossAxisAlignment:
              CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment:
                  WrapCrossAlignment.center,
                  spacing: 16,
                  runSpacing: 14,
                  children: [
                    Column(
                      crossAxisAlignment:
                      CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Categorías de comunicación',
                          style: tema.textTheme.headlineSmall
                              ?.copyWith(
                            fontWeight: FontWeight.w800,
                            fontSize: compacto ? 22 : 28,
                          ),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'Organiza y segmenta '
                              'los destinatarios de tus comunicados.',
                        ),
                      ],
                    ),
                    ElevatedButton.icon(
                      onPressed: _cargando || _procesando
                          ? null
                          : () => _abrirFormularioCategoria(),
                      icon: const Icon(Icons.add),
                      label: const Text('Nueva categoría'),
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
                const SizedBox(height: 22),

                if (_cargando || _procesando) ...[
                  const LinearProgressIndicator(),
                  const SizedBox(height: 16),
                ],

                if (_error != null)
                  _superficie(
                    child: Row(
                      children: [
                        const Icon(
                          Icons.error_outline,
                          color: Colors.red,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(_error!),
                        ),
                      ],
                    ),
                  )
                else if (!_cargando) ...[
                  _indicadores(),
                  const SizedBox(height: 18),

                  if (_totalInvalidas > 0) ...[
                    _superficie(
                      child: Text(
                        'Atención: $_totalInvalidas categorías '
                            'no pudieron mostrarse porque '
                            'contienen información inválida.',
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],

                  _filtros(),
                  const SizedBox(height: 20),
                  Text(
                    '${_categoriasFiltradas.length} '
                        'categorías encontradas',
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 12),
                  _listadoCategorias(),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}