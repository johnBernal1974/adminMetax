import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';

class HistorialComunicadosPage extends StatefulWidget {
  const HistorialComunicadosPage({super.key});

  @override
  State<HistorialComunicadosPage> createState() =>
      _HistorialComunicadosPageState();
}

class _HistorialComunicadosPageState extends State<HistorialComunicadosPage> {
  final FirebaseFunctions _functions =
      FirebaseFunctions.instanceFor(region: 'us-central1');

  List<Map<String, dynamic>> _comunicados = [];
  bool _cargando = true;
  bool _abriendoDetalle = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _cargarHistorial();
  }

  Future<void> _cargarHistorial() async {
    if (!mounted) return;

    setState(() {
      _cargando = true;
      _error = null;
    });

    try {
      final resultado = await _functions
          .httpsCallable(
            'listarHistorialComunicados',
            options: HttpsCallableOptions(
              timeout: const Duration(seconds: 30),
            ),
          )
          .call();

      final datos = Map<String, dynamic>.from(
        resultado.data as Map,
      );

      final lista = (datos['comunicados'] as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();

      if (!mounted) return;

      setState(() {
        _comunicados = lista;
      });

      debugPrint(
        '[COMUNICADOS][HISTORIAL] '
        'Consulta completada: ${lista.length}',
      );
    } catch (e) {
      debugPrint('[COMUNICADOS][HISTORIAL] Error: $e');

      if (!mounted) return;

      setState(() {
        _error = 'No fue posible consultar el historial.';
      });
    } finally {
      if (mounted) {
        setState(() {
          _cargando = false;
        });
      }
    }
  }

  String _formatearFecha(dynamic valor) {
    if (valor is! num) return 'Sin registro';

    final fecha = DateTime.fromMillisecondsSinceEpoch(
      valor.toInt(),
      isUtc: true,
    ).subtract(const Duration(hours: 5));

    String dos(int numero) => numero.toString().padLeft(2, '0');

    return '${dos(fecha.day)}/${dos(fecha.month)}/${fecha.year}'
        ' - ${dos(fecha.hour)}:${dos(fecha.minute)}';
  }

  int _numero(dynamic valor) {
    return valor is num ? valor.toInt() : 0;
  }

  String _tipoEnvio(Map<String, dynamic> comunicado) {
    if (comunicado['tipo_envio'] == 'individual') {
      return 'Individual';
    }

    if (comunicado['segmento'] == 'general') {
      return 'Masivo general';
    }

    return 'Masivo';
  }

  Widget _indicador(
    String titulo,
    int cantidad,
    Color color,
    IconData icono,
  ) {
    return Container(
      width: 130,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withAlpha(18),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: color.withAlpha(65),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icono, color: color, size: 20),
          const SizedBox(height: 6),
          Text(
            '$cantidad',
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
          Text(
            titulo,
            style: const TextStyle(fontSize: 12),
          ),
        ],
      ),
    );
  }

  Widget _estadisticas(Map<String, dynamic> comunicado) {
    final total = _numero(
      comunicado['total_destinatarios'],
    );

    final recibidos = _numero(
      comunicado['total_recibidos'],
    );

    final leidos = _numero(
      comunicado['total_leidos'],
    );

    final sinConfirmar = (total - recibidos).clamp(0, total).toInt();

    final porcentaje =
        total > 0 ? (recibidos / total).clamp(0.0, 1.0).toDouble() : 0.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _indicador(
              'Destinatarios',
              total,
              Colors.blue,
              Icons.groups_outlined,
            ),
            _indicador(
              'Recibidos',
              recibidos,
              Colors.green,
              Icons.check_circle_outline,
            ),
            _indicador(
              'Sin confirmar',
              sinConfirmar,
              Colors.orange,
              Icons.schedule,
            ),
            _indicador(
              'Leídos',
              leidos,
              Colors.teal,
              Icons.done_all,
            ),
          ],
        ),
        const SizedBox(height: 14),
        Text(
          'Recepción confirmada: '
          '${(porcentaje * 100).toStringAsFixed(0)}%',
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: porcentaje,
            minHeight: 7,
            color: Colors.green,
            backgroundColor: Colors.grey.withAlpha(40),
          ),
        ),
      ],
    );
  }

  Widget _tarjetaComunicado(
    Map<String, dynamic> comunicado,
  ) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Icon(
                  Icons.campaign_outlined,
                  color: Colors.amber,
                ),
                Text(
                  _tipoEnvio(comunicado),
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  _formatearFecha(comunicado['creado_en']),
                  style: const TextStyle(fontSize: 12),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              comunicado['titulo']?.toString() ?? '',
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 5),
            Text(
              comunicado['mensaje_corto']?.toString() ?? '',
            ),
            const SizedBox(height: 8),
            Text(
              'Enviado por: '
              '${comunicado['creado_por_nombre'] ?? ''}',
              style: const TextStyle(fontSize: 12),
            ),
            const Divider(height: 24),
            _estadisticas(comunicado),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerRight,
              child: OutlinedButton.icon(
                onPressed:
                    _abriendoDetalle ? null : () => _abrirDetalle(comunicado),
                icon: const Icon(Icons.visibility_outlined),
                label: const Text('Ver detalle'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _abrirDetalle(
    Map<String, dynamic> comunicado,
  ) async {
    if (_abriendoDetalle || !mounted) return;

    final id = comunicado['comunicado_id'];

    if (id is! String || id.isEmpty) return;

    setState(() {
      _abriendoDetalle = true;
    });

    try {
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => _DetalleComunicadoPage(
            comunicadoId: id,
            formatearFecha: _formatearFecha,
            estadisticas: _estadisticas,
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _abriendoDetalle = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Historial de comunicados'),
        actions: [
          IconButton(
            tooltip: 'Actualizar historial',
            onPressed: _cargando ? null : _cargarHistorial,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: _cargando
            ? const Center(
                child: CircularProgressIndicator(),
              )
            : _error != null
                ? Center(
                    child: Text(_error!),
                  )
                : _comunicados.isEmpty
                    ? const Center(
                        child: Text(
                          'No hay comunicados registrados.',
                        ),
                      )
                    : Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(
                            maxWidth: 1100,
                          ),
                          child: ListView.builder(
                            padding: const EdgeInsets.all(16),
                            itemCount: _comunicados.length,
                            itemBuilder: (context, index) {
                              return _tarjetaComunicado(
                                _comunicados[index],
                              );
                            },
                          ),
                        ),
                      ),
      ),
    );
  }
}

class _DetalleComunicadoPage extends StatefulWidget {
  final String comunicadoId;
  final String Function(dynamic) formatearFecha;
  final Widget Function(Map<String, dynamic>) estadisticas;

  const _DetalleComunicadoPage({
    required this.comunicadoId,
    required this.formatearFecha,
    required this.estadisticas,
  });

  @override
  State<_DetalleComunicadoPage> createState() => _DetalleComunicadoPageState();
}

class _DetalleComunicadoPageState extends State<_DetalleComunicadoPage> {
  Map<String, dynamic>? _comunicado;
  List<Map<String, dynamic>> _destinatarios = [];

  bool _cargando = true;
  String? _error;

  String _filtro = 'todos';
  String _busqueda = '';

  @override
  void initState() {
    super.initState();
    _cargarDetalle();
  }

  Future<void> _cargarDetalle() async {
    if (!mounted) return;

    setState(() {
      _cargando = true;
      _error = null;
    });

    try {
      final resultado = await FirebaseFunctions.instanceFor(
        region: 'us-central1',
      )
          .httpsCallable(
        'obtenerDetalleComunicadoAdmin',
        options: HttpsCallableOptions(
          timeout: const Duration(seconds: 30),
        ),
      )
          .call({
        'comunicado_id': widget.comunicadoId,
      });

      final datos = Map<String, dynamic>.from(
        resultado.data as Map,
      );

      final comunicado = Map<String, dynamic>.from(
        datos['comunicado'] as Map,
      );

      final destinatarios = (datos['destinatarios'] as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();

      if (!mounted) return;

      setState(() {
        _comunicado = comunicado;
        _destinatarios = destinatarios;
      });

      debugPrint(
        '[COMUNICADOS][DETALLE_ADMIN] '
        'Consulta completada: ${destinatarios.length}',
      );
    } catch (e) {
      debugPrint('[COMUNICADOS][DETALLE_ADMIN] Error: $e');

      if (!mounted) return;

      setState(() {
        _error = 'No fue posible consultar el detalle.';
      });
    } finally {
      if (mounted) {
        setState(() {
          _cargando = false;
        });
      }
    }
  }

  List<Map<String, dynamic>> get _destinatariosFiltrados {
    final busqueda = _busqueda.trim().toLowerCase();

    return _destinatarios.where((destinatario) {
      final leido = destinatario['leido'] == true;
      final recibido = destinatario['recibido'] == true || leido;

      if (_filtro == 'recibidos' && !recibido) {
        return false;
      }

      if (_filtro == 'sin_confirmar' && recibido) {
        return false;
      }

      if (_filtro == 'leidos' && !leido) {
        return false;
      }

      final nombre = (destinatario['nombre'] ?? '').toString().toLowerCase();

      final placa = (destinatario['placa'] ?? '').toString().toLowerCase();

      return nombre.contains(busqueda) || placa.contains(busqueda);
    }).toList();
  }

  String _estadoEnvio(dynamic estado) {
    switch (estado) {
      case 'enviado_fcm':
        return 'Notificación enviada a FCM';
      case 'fallido':
        return 'Falló el envío de la notificación';
      case 'sin_token':
        return 'Sin token de notificaciones';
      case 'incierto':
        return 'Envío de notificación incierto';
      case 'no_elegible':
        return 'Conductor no elegible';
      default:
        return 'Envío pendiente';
    }
  }

  Widget _tarjetaDestinatario(
    Map<String, dynamic> destinatario,
  ) {
    final leido = destinatario['leido'] == true;
    final recibido = destinatario['recibido'] == true || leido;

    final color = leido
        ? Colors.teal
        : recibido
            ? Colors.green
            : Colors.orange;

    final estado = leido
        ? 'Leído'
        : recibido
            ? 'Recibido'
            : 'Sin confirmar';

    final placa = (destinatario['placa'] ?? '').toString();

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  leido
                      ? Icons.done_all
                      : recibido
                          ? Icons.check_circle_outline
                          : Icons.schedule,
                  color: color,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        destinatario['nombre']?.toString() ??
                            'Conductor sin información',
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
                      Text(
                        placa.isEmpty ? 'Sin placa' : placa,
                        style: const TextStyle(fontSize: 12),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  estado,
                  style: TextStyle(
                    color: color,
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              _estadoEnvio(destinatario['estado_envio']),
              style: const TextStyle(fontSize: 12),
            ),
            if (recibido)
              Text(
                'Recepción: '
                '${widget.formatearFecha(destinatario['recibido_en'])}',
                style: const TextStyle(fontSize: 12),
              ),
            if (leido)
              Text(
                'Lectura: '
                '${widget.formatearFecha(destinatario['leido_en'])}',
                style: const TextStyle(fontSize: 12),
              ),
          ],
        ),
      ),
    );
  }

  Widget _opcionFiltro(String valor, String titulo) {
    return ChoiceChip(
      label: Text(titulo),
      selected: _filtro == valor,
      onSelected: (_) {
        setState(() {
          _filtro = valor;
        });
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final destinatarios = _destinatariosFiltrados;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Detalle del comunicado'),
        actions: [
          IconButton(
            tooltip: 'Actualizar detalle',
            onPressed: _cargando ? null : _cargarDetalle,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: _cargando
            ? const Center(
                child: CircularProgressIndicator(),
              )
            : _error != null
                ? Center(
                    child: Text(_error!),
                  )
                : _comunicado == null
                    ? const Center(
                        child: Text('Comunicado no disponible.'),
                      )
                    : Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(
                            maxWidth: 1100,
                          ),
                          child: CustomScrollView(
                            slivers: [
                              SliverToBoxAdapter(
                                child: Padding(
                                  padding: const EdgeInsets.all(16),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        _comunicado!['titulo']?.toString() ??
                                            '',
                                        style: const TextStyle(
                                          fontSize: 22,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        widget.formatearFecha(
                                          _comunicado!['creado_en'],
                                        ),
                                      ),
                                      Text(
                                        'Enviado por: '
                                        '${_comunicado!['creado_por_nombre'] ?? ''}',
                                      ),
                                      const SizedBox(height: 12),
                                      SelectableText(
                                        _comunicado!['contenido']?.toString() ??
                                            '',
                                      ),
                                      const Divider(height: 28),
                                      widget.estadisticas(
                                        _comunicado!,
                                      ),
                                      const Divider(height: 28),
                                      const Text(
                                        'Destinatarios',
                                        style: TextStyle(
                                          fontSize: 18,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                      const SizedBox(height: 12),
                                      TextField(
                                        onChanged: (valor) {
                                          setState(() {
                                            _busqueda = valor;
                                          });
                                        },
                                        decoration: const InputDecoration(
                                          hintText: 'Buscar por nombre o placa',
                                          prefixIcon: Icon(Icons.search),
                                          border: OutlineInputBorder(),
                                          isDense: true,
                                        ),
                                      ),
                                      const SizedBox(height: 12),
                                      Wrap(
                                        spacing: 8,
                                        runSpacing: 6,
                                        children: [
                                          _opcionFiltro(
                                            'todos',
                                            'Todos',
                                          ),
                                          _opcionFiltro(
                                            'recibidos',
                                            'Recibidos',
                                          ),
                                          _opcionFiltro(
                                            'sin_confirmar',
                                            'Sin confirmar',
                                          ),
                                          _opcionFiltro(
                                            'leidos',
                                            'Leídos',
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 12),
                                      Text(
                                        '${destinatarios.length} '
                                        'de ${_destinatarios.length} conductores',
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              if (destinatarios.isEmpty)
                                const SliverToBoxAdapter(
                                  child: Padding(
                                    padding: EdgeInsets.all(24),
                                    child: Center(
                                      child: Text(
                                        'No hay destinatarios '
                                        'para esta consulta.',
                                      ),
                                    ),
                                  ),
                                )
                              else
                                SliverPadding(
                                  padding: const EdgeInsets.fromLTRB(
                                    16,
                                    0,
                                    16,
                                    16,
                                  ),
                                  sliver: SliverList(
                                    delegate: SliverChildBuilderDelegate(
                                      (context, index) {
                                        return _tarjetaDestinatario(
                                          destinatarios[index],
                                        );
                                      },
                                      childCount: destinatarios.length,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
      ),
    );
  }
}
