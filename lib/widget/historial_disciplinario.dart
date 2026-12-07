
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/operador_provider.dart';

class HistorialDisciplinario extends StatefulWidget {
  final String conductorId;
  final String nombreConductor;

  const HistorialDisciplinario({
    super.key,
    required this.conductorId,
    required this.nombreConductor,
  });

  static Future<void> mostrar(
      BuildContext context, {
        required String conductorId,
        required String nombreConductor,
      }) async {
    await showDialog<void>(
      context: context,
      builder: (_) => HistorialDisciplinario(
        conductorId: conductorId,
        nombreConductor: nombreConductor,
      ),
    );
  }

  @override
  State<HistorialDisciplinario> createState() =>
      _HistorialDisciplinarioState();
}

class _HistorialDisciplinarioState
    extends State<HistorialDisciplinario> {
  static const int _limite = 20;
  final Map<String, String> _nombresOperadores = {};
  final Set<String> _operadoresEnConsulta = {};

  final List<QueryDocumentSnapshot<Map<String, dynamic>>>
  _registros = [];

  DocumentSnapshot<Map<String, dynamic>>? _ultimoDocumento;

  bool _cargando = true;
  bool _hayMas = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _cargarRegistros();
  }

  Future<void> _cargarRegistros() async {
    if (!_hayMas) return;

    setState(() {
      _cargando = true;
      _error = null;
    });

    try {
      Query<Map<String, dynamic>> consulta =
      FirebaseFirestore.instance
          .collection('Drivers')
          .doc(widget.conductorId)
          .collection('historial_disciplinario')
          .orderBy('registradoAt', descending: true)
          .limit(_limite);

      if (_ultimoDocumento != null) {
        consulta = consulta.startAfterDocument(
          _ultimoDocumento!,
        );
      }

      debugPrint(
        '[DISCIPLINA][HISTORIAL] Consultando registros.',
      );

      final resultado = await consulta.get(
        const GetOptions(source: Source.server),
      );

      if (!mounted) return;

      setState(() {
        _registros.addAll(resultado.docs);

        if (resultado.docs.isNotEmpty) {
          _ultimoDocumento = resultado.docs.last;
        }

        _hayMas = resultado.docs.length == _limite;
        _cargando = false;
      });

      debugPrint(
        '[DISCIPLINA][HISTORIAL] '
            'Registros obtenidos: ${resultado.docs.length}. '
            'Total cargado: ${_registros.length}.',
      );
    } catch (e) {
      debugPrint(
        '[DISCIPLINA][HISTORIAL] Error de consulta: '
            '${e.runtimeType}',
      );

      if (!mounted) return;

      setState(() {
        _cargando = false;
        _error = 'No fue posible consultar el historial.';
      });
    }
  }

  bool _esManual(Map<String, dynamic> data) {
    return data['origen'] == 'manual' ||
        data['tipoInfraccion'] == 'manual';
  }

  String _formatearFecha(dynamic valor) {
    if (valor is! Timestamp) {
      return 'No registrada';
    }

    final fecha = valor
        .toDate()
        .toUtc()
        .subtract(const Duration(hours: 5));

    String dos(int numero) =>
        numero.toString().padLeft(2, '0');

    return '${dos(fecha.day)}/${dos(fecha.month)}/'
        '${fecha.year} · '
        '${dos(fecha.hour)}:${dos(fecha.minute)}';
  }

  Future<void> _cargarNombreOperador(String uid) async {
    if (uid.isEmpty ||
        _nombresOperadores.containsKey(uid) ||
        _operadoresEnConsulta.contains(uid)) {
      return;
    }

    _operadoresEnConsulta.add(uid);

    try {
      final operador = await context
          .read<OperadorProvider>()
          .getById(uid);

      final nombre = operador == null
          ? ''
          : '${operador.the01Nombres} ${operador.the02Apellidos}'
          .trim();

      if (!mounted) return;

      setState(() {
        _nombresOperadores[uid] =
        nombre.isNotEmpty ? nombre : uid;
      });
    } catch (e) {
      debugPrint(
        '[HISTORIAL DISCIPLINARIO] Error consultando operador: '
            '${e.runtimeType}',
      );
    } finally {
      _operadoresEnConsulta.remove(uid);
    }
  }

  String _formatearDuracion(dynamic valor) {
    if (valor is! num ||
        !valor.isFinite ||
        valor < 0) {
      return 'No registrada';
    }

    if (valor == 0) {
      return 'Sin suspensión';
    }

    final segundos = (valor * 3600).round();

    if (segundos == 0) {
      return 'Menos de 1 segundo';
    }

    final horas = segundos ~/ 3600;
    final minutos = (segundos % 3600) ~/ 60;
    final restantes = segundos % 60;

    final partes = <String>[];

    if (horas > 0) {
      partes.add(
        '$horas ${horas == 1 ? 'hora' : 'horas'}',
      );
    }

    if (minutos > 0) {
      partes.add(
        '$minutos ${minutos == 1 ? 'minuto' : 'minutos'}',
      );
    }

    if (restantes > 0) {
      partes.add(
        '$restantes '
            '${restantes == 1 ? 'segundo' : 'segundos'}',
      );
    }

    return partes.join(' ');
  }

  String _obtenerEstado(Map<String, dynamic> data) {
    if (data['anulada'] == true) {
      return 'Anulada';
    }

    if (data['pendiente'] == true) {
      return 'Pendiente';
    }

    if (data['sancionAplicada'] == false &&
        !_esManual(data)) {
      return 'Sin suspensión';
    }

    if (data['sancionAplicada'] == true) {
      final vencimiento = data['sancionadoHasta'];

      if (vencimiento is Timestamp) {
        return vencimiento
            .toDate()
            .isAfter(DateTime.now())
            ? 'Vigente'
            : 'Cumplida';
      }
    }

    return 'Indeterminado';
  }

  Color _colorEstado(String estado) {
    switch (estado) {
      case 'Vigente':
        return Colors.red.shade700;

      case 'Pendiente':
        return Colors.orange.shade800;

      case 'Cumplida':
        return Colors.green.shade700;

      case 'Anulada':
        return Colors.blueGrey.shade600;

      case 'Sin suspensión':
        return Colors.blue.shade700;

      default:
        return Colors.grey.shade700;
    }
  }

  String _texto(dynamic valor) {
    final texto = valor?.toString().trim() ?? '';

    return texto.isEmpty ? 'No registrado' : texto;
  }

  String _formatearMotivo(dynamic valor, bool manual) {
    final motivo = _texto(valor);

    if (manual) return motivo;

    switch (motivo) {
      case 'cancelacion_antes_de_espera':
        return 'Cancelación injustificada antes del tiempo de espera';

      case 'tiempo_espera_no_cumplido':
        return 'Cancelación sin cumplir el tiempo de espera';

      case 'waiting_time_exceeded':
        return 'Cancelación justificada por tiempo de espera cumplido';

      default:
        return motivo;
    }
  }

  Widget _etiquetaEstado(String estado) {
    final color = _colorEstado(estado);

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 10,
        vertical: 5,
      ),
      decoration: BoxDecoration(
        color: color.withOpacity(0.10),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        estado,
        style: TextStyle(
          color: color,
          fontSize: 12,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  Widget _dato(String titulo, String valor) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              titulo,
              style: TextStyle(
                fontSize: 13,
                color: Colors.grey.shade600,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              valor,
              textAlign: TextAlign.end,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _tarjetaRegistro(
      QueryDocumentSnapshot<Map<String, dynamic>> documento,
      ) {
    final data = documento.data();

    final manual = _esManual(data);
    final estado = _obtenerEstado(data);
    final color = _colorEstado(estado);

    final motivo = _formatearMotivo(data['motivo'], manual);
    final comentarios =
        data['comentarios']?.toString().trim() ?? '';

    final tipoServicio =
        data['tipoServicio']?.toString() ?? '';

    final servicio = tipoServicio == 'radio'
        ? 'Radio'
        : tipoServicio == 'normal'
        ? 'Normal'
        : _texto(tipoServicio);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: color.withOpacity(0.30),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment:
              CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: color.withOpacity(0.10),
                    borderRadius:
                    BorderRadius.circular(10),
                  ),
                  child: Icon(
                    manual
                        ? Icons.gavel_rounded
                        : Icons.warning_amber_rounded,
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
                        motivo,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _formatearFecha(
                          data['registradoAt'],
                        ),
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.grey.shade600,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),

            const SizedBox(height: 10),

            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment:
              WrapCrossAlignment.center,
              children: [
                _etiquetaEstado(estado),
                Text(
                  manual ? 'Manual' : 'Automática',
                  style: TextStyle(
                    fontSize: 12,
                    color: Colors.grey.shade600,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),

            const Divider(height: 24),

            if (manual) ...[
              _dato(
                'Duración',
                _formatearDuracion(
                  data['horasSancion'],
                ),
              ),
              _dato(
                'Rol responsable',
                _texto(data['rolOperador']),
              ),
            ] else ...[
              _dato('Servicio', servicio),

              if (data['numeroViaje'] != null)
                _dato(
                  'Número de viaje',
                  _texto(data['numeroViaje']),
                ),

              _dato(
                'Puntos asignados',
                data['puntosAsignados'] is num
                    ? '+${data['puntosAsignados']}'
                    : 'No registrados',
              ),

              _dato(
                'Nivel resultante',
                _texto(data['nivelResultante']),
              ),

              if (data['sancionAplicada'] == true)
                _dato(
                  'Duración',
                  _formatearDuracion(
                    data['horasSancion'],
                  ),
                ),
            ],

            if (data['aplicadaAt'] is Timestamp)
              _dato(
                'Activada el',
                _formatearFecha(
                  data['aplicadaAt'],
                ),
              ),

            if (data['sancionAplicada'] == true &&
                data['sancionadoHasta'] is Timestamp)
              _dato(
                'Vencimiento registrado',
                _formatearFecha(
                  data['sancionadoHasta'],
                ),
              ),

            if (comentarios.isNotEmpty) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.grey.withOpacity(0.08),
                  borderRadius:
                  BorderRadius.circular(8),
                ),
                child: Column(
                  crossAxisAlignment:
                  CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Comentarios',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      comentarios,
                      style: const TextStyle(
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
            ],

            if (data['anulada'] == true) ...[
              const Divider(height: 24),
              _dato(
                'Fecha de anulación',
                _formatearFecha(data['anuladaAt']),
              ),
              _dato(
                'Motivo de anulación',
                _texto(data['motivoAnulacion']),
              ),
            ],

            const SizedBox(height: 8),

            ExpansionTile(
              onExpansionChanged: (expandido) {
                if (expandido && manual) {
                  final uid =
                      data['registradoPor']?.toString().trim() ?? '';

                  _cargarNombreOperador(uid);
                }
              },
              tilePadding: EdgeInsets.zero,
              childrenPadding:
              const EdgeInsets.only(bottom: 8),
              title: const Text(
                'Ver detalles',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              children: [
                if (!manual) ...[
                  _dato(
                    'Puntos anteriores',
                    _texto(data['puntosAnteriores']),
                  ),
                  _dato(
                    'Puntos resultantes',
                    _texto(data['puntosRestantes']),
                  ),
                  _dato(
                    'Nivel anterior',
                    _texto(data['nivelAnterior']),
                  ),
                  _dato(
                    'Fecha de aceptación',
                    _formatearFecha(data['acceptedAt']),
                  ),
                ],
                const SizedBox(height: 8),
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Registrado por',
                    style: TextStyle(fontSize: 12),
                  ),
                ),
                const SizedBox(height: 4),
                Align(
                  alignment: Alignment.centerLeft,
                  child: SelectableText(
                    manual
                        ? (_nombresOperadores[
                    data['registradoPor']?.toString().trim() ?? ''
                    ] ??
                        _texto(data['registradoPor']))
                        : 'Sistema automático Meta X',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
                if (data['anulada'] == true) ...[
                  const SizedBox(height: 8),
                  const Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Identificador de quien anuló',
                      style: TextStyle(fontSize: 12),
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: SelectableText(
                      _texto(data['anuladaPor']),
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _estadoVacio({
    required IconData icono,
    required String titulo,
    required String descripcion,
    required Color color,
  }) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icono, size: 48, color: color),
            const SizedBox(height: 16),
            Text(
              titulo,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              descripcion,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                color: Colors.grey.shade600,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _contenido() {
    if (_registros.isEmpty) {
      if (_cargando) {
        return const Center(
          child: CircularProgressIndicator(),
        );
      }

      if (_error != null) {
        return _estadoVacio(
          icono: Icons.cloud_off_rounded,
          titulo: 'Historial no disponible',
          descripcion:
          '$_error Verifica tu conexión y vuelve '
              'a abrir el historial.',
          color: Colors.orange.shade700,
        );
      }

      return _estadoVacio(
        icono: Icons.verified_user_outlined,
        titulo: 'Sin registros disciplinarios',
        descripcion:
        'No se encontraron infracciones ni '
            'sanciones registradas para este conductor.',
        color: Colors.green.shade700,
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(
        16,
        12,
        16,
        12,
      ),
      itemCount: _registros.length + 1,
      itemBuilder: (context, index) {
        if (index < _registros.length) {
          return _tarjetaRegistro(
            _registros[index],
          );
        }

        if (_cargando) {
          return const Padding(
            padding: EdgeInsets.all(16),
            child: Center(
              child: CircularProgressIndicator(),
            ),
          );
        }

        if (_error != null) {
          return Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              '$_error Los registros anteriores '
                  'continúan disponibles. Vuelve a abrir '
                  'el historial para actualizarlo.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.orange.shade800,
                fontSize: 13,
              ),
            ),
          );
        }

        if (_hayMas) {
          return Padding(
            padding: const EdgeInsets.symmetric(
              vertical: 8,
            ),
            child: OutlinedButton.icon(
              onPressed: _cargando
                  ? null
                  : _cargarRegistros,
              icon: const Icon(
                Icons.expand_more_rounded,
              ),
              label: const Text(
                'Cargar más registros',
              ),
            ),
          );
        }

        return Padding(
          padding: const EdgeInsets.all(12),
          child: Text(
            'No hay más registros',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12,
              color: Colors.grey.shade600,
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final pantalla = MediaQuery.of(context).size;

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(
        horizontal: 16,
        vertical: 24,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
      ),
      child: SizedBox(
        width: 620,
        height: pantalla.height * 0.82,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                16,
                16,
                8,
                16,
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.blue.withOpacity(0.10),
                      borderRadius:
                      BorderRadius.circular(12),
                    ),
                    child: Icon(
                      Icons.history_rounded,
                      color: Colors.blue.shade700,
                      size: 28,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment:
                      CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Historial disciplinario',
                          style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          widget.nombreConductor,
                          style: TextStyle(
                            fontSize: 13,
                            color: Colors.grey.shade600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Cerrar',
                    onPressed: () =>
                        Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),

            const Divider(height: 1),

            if (_registros.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  16,
                  12,
                  16,
                  0,
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.list_alt_rounded,
                      size: 17,
                      color: Colors.grey,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '${_registros.length} registros '
                            'cargados',
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.grey.shade600,
                        ),
                      ),
                    ),
                    const Text(
                      'Más recientes primero',
                      style: TextStyle(fontSize: 11),
                    ),
                  ],
                ),
              ),

            Expanded(child: _contenido()),

            const Divider(height: 1),

            Padding(
              padding: const EdgeInsets.all(12),
              child: SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: () =>
                      Navigator.of(context).pop(),
                  child: const Text('Cerrar'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
