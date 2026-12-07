
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:intl/intl.dart';

import '../../common/main_layout.dart';
import '../../models/conductor_model.dart';

class EstadoSuscripcionesPage extends StatefulWidget {
  const EstadoSuscripcionesPage({super.key});

  @override
  State<EstadoSuscripcionesPage> createState() =>
      _EstadoSuscripcionesPageState();
}

class _EstadoSuscripcionesPageState
    extends State<EstadoSuscripcionesPage> {

  final FirebaseFirestore _firestore =
      FirebaseFirestore.instance;

  final TextEditingController _buscador =
  TextEditingController();

  List<Driver> _conductores = [];

  bool _cargando = true;
  String? _error;

  bool? _modeloHabilitado;
  bool? _transicionHabilitada;

  DateTime? _transicionDesde;
  DateTime? _transicionHasta;
  DateTime? _ultimaActualizacion;

  int _pestana = 0;

  String _busqueda = '';
  String _filtroActividad = 'todos';

  static const Color _verde = Color(0xFF15803D);
  static const Color _azul = Color(0xFF2563EB);
  static const Color _rojo = Color(0xFFDC2626);
  static const Color _naranja = Color(0xFFD97706);
  static const Color _gris = Color(0xFF64748B);

  @override
  void initState() {
    super.initState();
    _cargarConductores();
  }

  @override
  void dispose() {
    _buscador.dispose();
    super.dispose();
  }

  // =====================================================
  // CARGA DE INFORMACIÓN
  // =====================================================

  Future<void> _cargarConductores() async {
    if (!mounted) return;

    setState(() {
      _cargando = true;
      _error = null;
    });

    debugPrint(
      '[ESTADO_SUSCRIPCIONES] Iniciando consulta',
    );

    try {
      final snapshot = await _firestore
          .collection('Drivers')
          .where(
        'Verificacion_Status',
        isEqualTo: 'activado',
      )
          .get(const GetOptions(source: Source.server));

      final conductores = snapshot.docs.map((doc) {
        final data = doc.data();
        data['id'] = doc.id;

        return Driver.fromJson(data);
      }).toList();

      bool? modeloHabilitado;
      bool? transicionHabilitada;
      DateTime? transicionDesde;
      DateTime? transicionHasta;

      try {
        final config = await _firestore
            .collection('Prices')
            .doc('suscripciones')
            .get(const GetOptions(source: Source.server));

        final data = config.data();

        if (data != null) {
          modeloHabilitado = data['habilitado'] is bool
              ? data['habilitado'] as bool
              : null;

          final transicion = data['transicion'];

          if (transicion is Map) {
            transicionHabilitada =
            transicion['habilitada'] is bool
                ? transicion['habilitada'] as bool
                : null;

            transicionDesde =
                _convertirFecha(transicion['desde']);

            transicionHasta =
                _convertirFecha(transicion['vigente_hasta']);
          }
        }
      } catch (e) {
        debugPrint(
          '[ESTADO_SUSCRIPCIONES] '
              'Configuración no disponible: $e',
        );
      }

      if (!mounted) return;

      setState(() {
        _conductores = conductores;

        _modeloHabilitado = modeloHabilitado;
        _transicionHabilitada = transicionHabilitada;
        _transicionDesde = transicionDesde;
        _transicionHasta = transicionHasta;

        _ultimaActualizacion = DateTime.now();
        _cargando = false;
      });

      debugPrint(
        '[ESTADO_SUSCRIPCIONES] '
            'Conductores cargados: ${conductores.length}',
      );

    } catch (e) {
      debugPrint(
        '[ESTADO_SUSCRIPCIONES] Error de consulta: $e',
      );

      if (!mounted) return;

      setState(() {
        _cargando = false;
        _error = 'No fue posible actualizar los conductores.';
      });
    }
  }

  // =====================================================
  // FECHAS
  // =====================================================

  DateTime? _convertirFecha(dynamic valor) {
    return valor is Timestamp
        ? valor.toDate()
        : null;
  }

  String _formatearFecha(DateTime? fecha) {
    if (fecha == null) return 'Sin registro';

    final colombia = fecha
        .toUtc()
        .subtract(const Duration(hours: 5));

    return DateFormat('dd/MM/yyyy HH:mm').format(colombia);
  }

  String _formatearVencimiento(Driver driver) {
    final hasta = driver.suscripcionHasta?.toDate();

    if (hasta == null) return 'No asignado';

    final ultimoDia = hasta.toUtc().subtract(
      const Duration(hours: 5, days: 1),
    );

    return DateFormat('dd/MM/yyyy').format(ultimoDia);
  }

  String _haceCuanto(DateTime? fecha) {
    if (fecha == null) return 'Sin registro';

    final diferencia = DateTime.now().difference(fecha);

    if (diferencia.isNegative) {
      return 'Fecha por verificar';
    }

    if (diferencia.inMinutes < 1) {
      return 'Hace menos de 1 min';
    }

    if (diferencia.inHours < 1) {
      return 'Hace ${diferencia.inMinutes} min';
    }

    if (diferencia.inDays < 1) {
      return 'Hace ${diferencia.inHours} h';
    }

    if (diferencia.inDays == 1) {
      return 'Hace 1 día';
    }

    return 'Hace ${diferencia.inDays} días';
  }

  // =====================================================
  // SUSCRIPCIONES
  // =====================================================

  bool _suscripcionVigente(Driver driver) {
    final desde = driver.suscripcionDesde?.toDate();
    final hasta = driver.suscripcionHasta?.toDate();
    final ahora = DateTime.now();

    return desde != null &&
        hasta != null &&
        !ahora.isBefore(desde) &&
        ahora.isBefore(hasta);
  }

  bool _enPrueba(Driver driver) {
    return _suscripcionVigente(driver) &&
        driver.suscripcionTipo == 'prueba';
  }

  bool? get _transicionVigente {
    if (_modeloHabilitado == false ||
        _transicionHabilitada == false) {
      return false;
    }

    if (_modeloHabilitado == null ||
        _transicionHabilitada == null ||
        _transicionDesde == null ||
        _transicionHasta == null) {
      return null;
    }

    final ahora = DateTime.now();

    return !ahora.isBefore(_transicionDesde!) &&
        ahora.isBefore(_transicionHasta!);
  }

  int _clasificacion(Driver driver) {
    if (_enPrueba(driver)) return 1;

    if (_suscripcionVigente(driver)) return 0;

    return 2;
  }

  String _tipoSuscripcion(Driver driver) {
    switch (driver.suscripcionTipo) {
      case 'mensual':
        return 'Mensual';
      case 'promocion':
        return 'Promoción';
      case 'cortesia':
        return 'Cortesía';
      case 'prueba':
        return 'Periodo de prueba';
      default:
        return 'No asignada';
    }
  }

  String _estadoSuscripcion(Driver driver) {
    if (_enPrueba(driver)) {
      return 'En prueba';
    }

    if (_suscripcionVigente(driver)) {
      return 'Vigente';
    }

    final desde = driver.suscripcionDesde?.toDate();
    final hasta = driver.suscripcionHasta?.toDate();
    final ahora = DateTime.now();

    if (hasta == null) {
      return 'No adquirida';
    }

    if (!ahora.isBefore(hasta)) {
      return 'Vencida';
    }

    if (desde == null || !desde.isBefore(hasta)) {
      return 'Fechas por verificar';
    }

    if (ahora.isBefore(desde)) {
      return 'Pendiente de inicio';
    }

    return 'Sin vigencia';
  }

  int _diasRestantes(Driver driver) {
    if (!_suscripcionVigente(driver)) return 0;

    final hasta = driver.suscripcionHasta!.toDate();

    return (
        hasta.difference(DateTime.now()).inMilliseconds /
            86400000
    ).ceil();
  }

  Color _colorSuscripcion(Driver driver) {
    if (_enPrueba(driver)) return _azul;
    if (_suscripcionVigente(driver)) return _verde;

    if (_estadoSuscripcion(driver) == 'Vencida') {
      return _rojo;
    }

    if (_estadoSuscripcion(driver) ==
        'Pendiente de inicio') {
      return _naranja;
    }

    return _gris;
  }

  // =====================================================
  // ACTIVIDAD DEL CONDUCTOR
  // =====================================================

  DateTime? _ultimaActividadApp(Driver driver) {
    return driver.lastSeen?.toDate();
  }

  DateTime? _ultimaActividadLaboral(Driver driver) {
    final inicio = driver.conexionInicio?.toDate();
    final desconexion = driver.ultimaDesconexion?.toDate();

    if (inicio == null) return desconexion;
    if (desconexion == null) return inicio;

    return inicio.isAfter(desconexion)
        ? inicio
        : desconexion;
  }

  bool _actividadReciente(Driver driver, int dias) {
    final fecha = _ultimaActividadLaboral(driver);

    if (fecha == null) return false;

    final diferencia = DateTime.now().difference(fecha);

    return !diferencia.isNegative &&
        diferencia <= Duration(days: dias);
  }

  bool _cumpleFiltroActividad(Driver driver) {
    final fecha = _ultimaActividadLaboral(driver);

    switch (_filtroActividad) {
      case 'conectados':
        return driver.the39EstaConectado;

      case '24h':
        return _actividadReciente(driver, 1);

      case '7':
        return _actividadReciente(driver, 7);

      case '15':
        return _actividadReciente(driver, 15);

      case '30':
        return _actividadReciente(driver, 30);

      case 'mas30':
        return fecha != null &&
            DateTime.now().difference(fecha) >
                const Duration(days: 30);

      case 'mas90':
        return fecha != null &&
            DateTime.now().difference(fecha) >
                const Duration(days: 90);

      case 'sin':
        return fecha == null;

      default:
        return true;
    }
  }

  String _nombre(Driver driver) {
    return '${driver.the01Nombres ?? ''} '
        '${driver.the02Apellidos ?? ''}'.trim();
  }

  String _placa(Driver driver) {
    final placa = driver.vehiculoActivoId ?? '';

    return placa.trim().isEmpty
        ? 'Sin placa activa'
        : placa;
  }

  bool _cumpleBusqueda(Driver driver) {
    final q = _busqueda.trim().toLowerCase();

    if (q.isEmpty) return true;

    final texto = [
      _nombre(driver),
      driver.the07Celular ?? '',
      driver.the03NumeroDocumento ?? '',
      driver.vehiculoActivoId ?? '',
    ].join(' ').toLowerCase();

    return texto.contains(q);
  }

  List<Driver> get _conductoresFiltrados {
    final resultado = _conductores.where((driver) {
      return _clasificacion(driver) == _pestana &&
          _cumpleBusqueda(driver) &&
          _cumpleFiltroActividad(driver);
    }).toList();

    resultado.sort((a, b) {
      final fechaA = _ultimaActividadLaboral(a);
      final fechaB = _ultimaActividadLaboral(b);

      if (fechaA == null && fechaB == null) {
        return _nombre(a).compareTo(_nombre(b));
      }

      if (fechaA == null) return 1;
      if (fechaB == null) return -1;

      return fechaB.compareTo(fechaA);
    });

    return resultado;
  }

  // =====================================================
  // COMPONENTES VISUALES
  // =====================================================

  Widget _etiqueta(String texto, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 8,
        vertical: 4,
      ),
      decoration: BoxDecoration(
        color: color.withOpacity(0.08),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: color.withOpacity(0.20),
        ),
      ),
      child: Text(
        texto,
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget _indicador({
    required String titulo,
    required int cantidad,
    required IconData icono,
    required Color color,
  }) {
    return Container(
      width: double.infinity,
      constraints: const BoxConstraints(
        minHeight: 110,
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
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                icono,
                color: color,
                size: 22,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  titulo,
                  style: TextStyle(
                    color: color,
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 12),

          Text(
            '$cantidad',
            style: const TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      ),
    );
  }

  Widget _indicadores() {
    final conectados = _conductores
        .where((d) => d.the39EstaConectado)
        .length;

    final activos7 = _conductores
        .where((d) => _actividadReciente(d, 7))
        .length;

    final activos30 = _conductores
        .where((d) => _actividadReciente(d, 30))
        .length;

    final sinRegistro = _conductores
        .where((d) => _ultimaActividadLaboral(d) == null)
        .length;

    final tarjetas = [
      _indicador(
        titulo: 'Total activados',
        cantidad: _conductores.length,
        icono: Icons.groups_outlined,
        color: Colors.blue.shade800,
      ),
      _indicador(
        titulo: 'Conectados',
        cantidad: conectados,
        icono: Icons.wifi,
        color: Colors.green.shade800,
      ),
      _indicador(
        titulo: 'Actividad últimos 7 días',
        cantidad: activos7,
        icono: Icons.date_range_outlined,
        color: Colors.teal.shade800,
      ),
      _indicador(
        titulo: 'Actividad últimos 30 días',
        cantidad: activos30,
        icono: Icons.calendar_month_outlined,
        color: Colors.deepPurple,
      ),
      _indicador(
        titulo: 'Sin registro laboral',
        cantidad: sinRegistro,
        icono: Icons.history_toggle_off,
        color: Colors.orange.shade800,
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final columnas = constraints.maxWidth >= 1100
            ? 5
            : constraints.maxWidth >= 650
            ? 3
            : 2;

        const espacio = 10.0;

        final ancho = (
            constraints.maxWidth -
                espacio * (columnas - 1)
        ) / columnas;

        return Wrap(
          spacing: espacio,
          runSpacing: espacio,
          children: tarjetas.map((tarjeta) {
            return SizedBox(
              width: ancho,
              child: tarjeta,
            );
          }).toList(),
        );
      },
    );
  }

  Widget _informacionTransicion() {
    final vigente = _transicionVigente;

    String mensaje;
    Color color;

    if (vigente == null) {
      mensaje = 'No fue posible verificar la transición.';
      color = _naranja;
    } else if (_modeloHabilitado == false) {
      mensaje = 'El modelo de suscripciones está deshabilitado.';
      color = _gris;
    } else if (vigente) {
      mensaje = 'Periodo de transición vigente hasta '
          '${_formatearFecha(_transicionHasta)}.';
      color = _azul;
    } else {
      mensaje = 'Periodo de transición no vigente.';
      color = _gris;
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withOpacity(0.08),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Icon(Icons.info_outline, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              mensaje,
              style: TextStyle(color: color),
            ),
          ),
        ],
      ),
    );
  }

  Widget _botonPestana({
    required int indice,
    required String titulo,
    required int cantidad,
    required IconData icono,
    required Color color,
  }) {
    final seleccionado = _pestana == indice;

    return OutlinedButton(
      onPressed: () {
        setState(() {
          _pestana = indice;
        });
      },
      style: OutlinedButton.styleFrom(
        backgroundColor: seleccionado
            ? color
            : color.withOpacity(0.06),
        foregroundColor: seleccionado
            ? Colors.white
            : color,
        side: BorderSide(
          color: seleccionado
              ? color
              : color.withOpacity(0.35),
        ),
        padding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 12,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icono, size: 18),

          const SizedBox(width: 8),

          Text(
            titulo,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
            ),
          ),

          const SizedBox(width: 10),

          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: 8,
              vertical: 4,
            ),
            decoration: BoxDecoration(
              color: seleccionado
                  ? Colors.white.withOpacity(0.20)
                  : color.withOpacity(0.12),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              '$cantidad',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _pestanas() {
    final vigentes = _conductores
        .where((d) => _clasificacion(d) == 0)
        .length;

    final pruebas = _conductores
        .where((d) => _clasificacion(d) == 1)
        .length;

    final sinSuscripcion = _conductores
        .where((d) => _clasificacion(d) == 2)
        .length;

    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        _botonPestana(
          indice: 0,
          titulo: 'Suscripción vigente',
          cantidad: vigentes,
          icono: Icons.check_circle_outline,
          color: Colors.green.shade800,
        ),
        _botonPestana(
          indice: 1,
          titulo: 'Periodo de prueba',
          cantidad: pruebas,
          icono: Icons.schedule,
          color: Colors.blue.shade800,
        ),
        _botonPestana(
          indice: 2,
          titulo: 'Sin suscripción',
          cantidad: sinSuscripcion,
          icono: Icons.info_outline,
          color: Colors.orange.shade800,
        ),
      ],
    );
  }

  Widget _filtros() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final movil = constraints.maxWidth < 700;

        final buscador = TextField(
          controller: _buscador,
          decoration: InputDecoration(
            hintText: 'Nombre, celular, cédula o placa',
            prefixIcon: const Icon(Icons.search),
            suffixIcon: _busqueda.isEmpty
                ? null
                : IconButton(
              icon: const Icon(Icons.clear),
              onPressed: () {
                _buscador.clear();

                setState(() {
                  _busqueda = '';
                });
              },
            ),
            border: const OutlineInputBorder(),
          ),
          onChanged: (valor) {
            setState(() {
              _busqueda = valor;
            });
          },
        );

        final filtro = DropdownButtonFormField<String>(
          value: _filtroActividad,
          isExpanded: true,
          decoration: const InputDecoration(
            labelText: 'Actividad laboral registrada',
            border: OutlineInputBorder(),
          ),
          items: const [
            DropdownMenuItem(
              value: 'todos',
              child: Text('Todos'),
            ),
            DropdownMenuItem(
              value: 'conectados',
              child: Text('Marcados como conectados'),
            ),
            DropdownMenuItem(
              value: '24h',
              child: Text('Últimas 24 horas'),
            ),
            DropdownMenuItem(
              value: '7',
              child: Text('Últimos 7 días'),
            ),
            DropdownMenuItem(
              value: '15',
              child: Text('Últimos 15 días'),
            ),
            DropdownMenuItem(
              value: '30',
              child: Text('Últimos 30 días'),
            ),
            DropdownMenuItem(
              value: 'mas30',
              child: Text('Más de 30 días'),
            ),
            DropdownMenuItem(
              value: 'mas90',
              child: Text('Más de 90 días'),
            ),
            DropdownMenuItem(
              value: 'sin',
              child: Text('Sin registro laboral'),
            ),
          ],
          onChanged: (valor) {
            if (valor == null) return;

            setState(() {
              _filtroActividad = valor;
            });
          },
        );

        if (movil) {
          return Column(
            children: [
              buscador,
              const SizedBox(height: 12),
              filtro,
            ],
          );
        }

        return Row(
          children: [
            Expanded(child: buscador),
            const SizedBox(width: 15),
            SizedBox(width: 300, child: filtro),
          ],
        );
      },
    );
  }

  Widget _etiquetasSuscripcion(Driver driver) {
    return Wrap(
      spacing: 5,
      runSpacing: 5,
      children: [
        _etiqueta(
          _estadoSuscripcion(driver),
          _colorSuscripcion(driver),
        ),

        if (!_suscripcionVigente(driver) &&
            _transicionVigente == true)
          _etiqueta('En transición', _azul),
      ],
    );
  }

  Widget _estadoConexion(Driver driver) {
    return Wrap(
      spacing: 5,
      runSpacing: 5,
      children: [
        _etiqueta(
          driver.the39EstaConectado
              ? 'Conectado (registro)'
              : 'Desconectado',
          driver.the39EstaConectado ? _verde : _gris,
        ),

        if (driver.the38EstaBloqueado)
          _etiqueta('Bloqueado', _rojo),
      ],
    );
  }

  Widget _datoActividad(DateTime? fecha) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          _haceCuanto(fecha),
          style: const TextStyle(
            fontWeight: FontWeight.w600,
          ),
        ),
        if (fecha != null)
          Text(
            _formatearFecha(fecha),
            style: const TextStyle(fontSize: 11),
          ),
      ],
    );
  }

  // =====================================================
  // TABLA PARA COMPUTADORES
  // =====================================================

  Widget _tabla(List<Driver> conductores) {
    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: Colors.grey.shade300,
        ),
      ),
        child: LayoutBuilder(
            builder: (context, constraints) {
              return SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minWidth: constraints.maxWidth,
                  ),
                  child: DataTable(
          horizontalMargin: 16,
          columnSpacing: 18,
          headingRowHeight: 46,
          dataRowMinHeight: 48,
          dataRowMaxHeight: 60,
          dividerThickness: 0.6,
          headingRowColor: MaterialStateProperty.all(
            Colors.grey.shade200,
          ),
          headingTextStyle: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w800,
            color: Colors.blueGrey.shade800,
          ),
          dataTextStyle: TextStyle(
            fontSize: 12,
            color: Colors.grey.shade800,
          ),
          columns: const [
            DataColumn(label: Text('Conductor')),
            DataColumn(label: Text('Celular')),
            DataColumn(label: Text('Placa activa')),
            DataColumn(label: Text('Tipo')),
            DataColumn(label: Text('Estado suscripción')),
            DataColumn(label: Text('Vencimiento')),
            DataColumn(label: Text('Días restantes')),
            DataColumn(label: Text('Actividad app')),
            DataColumn(label: Text('Actividad laboral')),
            DataColumn(label: Text('Conexión')),
          ],
          rows: conductores.asMap().entries.map((entry) {
            final indice = entry.key;
            final driver = entry.value;

            return DataRow(
              color: MaterialStateProperty.resolveWith<Color?>(
                    (states) {
                  if (states.contains(MaterialState.hovered)) {
                    return Colors.blue.shade50;
                  }

                  return indice.isEven
                      ? Colors.white
                      : const Color(0xFFF8FAFC);
                },
              ),
              cells: [
                DataCell(
                  Text(
                    _nombre(driver),
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                DataCell(
                  Text(driver.the07Celular ?? ''),
                ),
                DataCell(Text(_placa(driver))),
                DataCell(Text(_tipoSuscripcion(driver))),
                DataCell(_etiquetasSuscripcion(driver)),
                DataCell(
                  Text(_formatearVencimiento(driver)),
                ),
                DataCell(
                  Text('${_diasRestantes(driver)}'),
                ),
                DataCell(
                  _datoActividad(
                    _ultimaActividadApp(driver),
                  ),
                ),
                DataCell(
                  _datoActividad(
                    _ultimaActividadLaboral(driver),
                  ),
                ),
                DataCell(_estadoConexion(driver)),
              ],
            );
          }).toList(),
                  ),
                ),
              );
            },
        ),
    );
  }

  // =====================================================
  // TARJETAS PARA CELULARES
  // =====================================================

  Widget _datoMovil(String titulo, String valor) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              titulo,
              style: const TextStyle(fontSize: 13),
            ),
          ),
          const SizedBox(width: 8),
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

  Widget _tarjeta(Driver driver) {
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ExpansionTile(
        title: Text(
          _nombre(driver),
          style: const TextStyle(
            fontWeight: FontWeight.bold,
          ),
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(_placa(driver)),
              const SizedBox(height: 7),
              _etiquetasSuscripcion(driver),
              const SizedBox(height: 5),
              _estadoConexion(driver),
            ],
          ),
        ),
        childrenPadding: const EdgeInsets.all(16),
        children: [
          _datoMovil(
            'Celular',
            driver.the07Celular ?? '',
          ),
          _datoMovil(
            'Tipo de suscripción',
            _tipoSuscripcion(driver),
          ),
          _datoMovil(
            'Vencimiento',
            _formatearVencimiento(driver),
          ),
          _datoMovil(
            'Días restantes',
            '${_diasRestantes(driver)}',
          ),

          const Divider(),

          _datoMovil(
            'Última actividad app',
            _haceCuanto(_ultimaActividadApp(driver)),
          ),
          _datoMovil(
            'Fecha actividad app',
            _formatearFecha(_ultimaActividadApp(driver)),
          ),
          _datoMovil(
            'Última actividad laboral',
            _haceCuanto(_ultimaActividadLaboral(driver)),
          ),
          _datoMovil(
            'Fecha actividad laboral',
            _formatearFecha(_ultimaActividadLaboral(driver)),
          ),
        ],
      ),
    );
  }

  // =====================================================
  // CONTENIDO PRINCIPAL
  // =====================================================

  Widget _contenido() {
    if (_cargando) {
      return const Center(
        child: CircularProgressIndicator(),
      );
    }

    if (_error != null && _ultimaActualizacion == null) {
      return Center(
        child: Text(_error!),
      );
    }

    final filtrados = _conductoresFiltrados;

    return LayoutBuilder(
      builder: (context, constraints) {
        final movil = constraints.maxWidth < 850;

        return SingleChildScrollView(
          padding: EdgeInsets.all(movil ? 12 : 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [

              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(
                    '$_error Se muestran los datos '
                        'de la última consulta exitosa.',
                    style: const TextStyle(color: _rojo),
                  ),
                ),

              _indicadores(),

              const SizedBox(height: 16),

              _informacionTransicion(),

              const SizedBox(height: 16),

              _pestanas(),

              const SizedBox(height: 18),

              _filtros(),

              const SizedBox(height: 14),

              Text(
                '${filtrados.length} conductores encontrados',
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 15,
                ),
              ),

              const SizedBox(height: 6),

              Text(
                'Última actualización: '
                    '${_formatearFecha(_ultimaActualizacion)}',
                style: const TextStyle(
                  fontSize: 12,
                  color: _gris,
                ),
              ),

              const SizedBox(height: 8),

              const Text(
                'La actividad app corresponde al último '
                    'registro de sesión disponible. '
                    'Sin registro no significa que el conductor '
                    'nunca haya utilizado la aplicación.',
                style: TextStyle(
                  fontSize: 12,
                  color: _gris,
                ),
              ),

              const SizedBox(height: 15),

              if (filtrados.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(30),
                  child: Center(
                    child: Text(
                      'No se encontraron conductores '
                          'con los filtros seleccionados.',
                    ),
                  ),
                )
              else if (movil)
                ...filtrados.map(_tarjeta)
              else
                _tabla(filtrados),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return MainLayout(
      pageTitle: 'Estado de suscripciones',
      content: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 8,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                IconButton(
                  tooltip: 'Actualizar información',
                  icon: const Icon(Icons.refresh),
                  onPressed:
                  _cargando ? null : _cargarConductores,
                ),
              ],
            ),
          ),
          Expanded(
            child: _contenido(),
          ),
        ],
      ),
    );
  }
}
