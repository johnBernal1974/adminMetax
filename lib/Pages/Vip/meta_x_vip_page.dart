import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../common/main_layout.dart';
import '../../providers/operador_provider.dart';
import 'detalle_postulacion_vip_page.dart';

class MetaXVipPage extends StatefulWidget {
  const MetaXVipPage({super.key});

  @override
  State<MetaXVipPage> createState() => _MetaXVipPageState();
}

class _MetaXVipPageState extends State<MetaXVipPage> {
  final _functions = FirebaseFunctions.instanceFor(
    region: 'us-central1',
  );

  List<Map<String, dynamic>> _postulaciones = [];

  String _estado = 'pendiente';
  String _busqueda = '';
  String? _error;

  bool _cargando = true;

  static const _estados = {
    'pendiente': 'Pendientes',
    'aprobada': 'Aprobadas',
    'rechazada': 'Rechazadas',
  };

  bool get _tienePermiso {
    final rol = (context.read<OperadorProvider>().rolActual ?? '').trim();

    return rol == 'Master' || rol == 'operadorFull';
  }

  @override
  void initState() {
    super.initState();
    _cargarPostulaciones();
  }

  String _texto(dynamic valor) {
    return (valor ?? '').toString().trim();
  }

  String _fecha(dynamic valor) {
    if (valor is! num) return 'Sin fecha';

    final fecha = DateTime.fromMillisecondsSinceEpoch(
      valor.toInt(),
      isUtc: true,
    ).subtract(const Duration(hours: 5));

    final dia = fecha.day.toString().padLeft(2, '0');
    final mes = fecha.month.toString().padLeft(2, '0');
    final hora = fecha.hour.toString().padLeft(2, '0');
    final minuto = fecha.minute.toString().padLeft(2, '0');

    return '$dia/$mes/${fecha.year} - $hora:$minuto';
  }

  // ======================================================
  // CONSULTAR POSTULACIONES
  // ======================================================

  Future<void> _cargarPostulaciones() async {
    if (!mounted || !_tienePermiso) return;

    final estadoConsultado = _estado;

    setState(() {
      _cargando = true;
      _error = null;
      _postulaciones = [];
    });

    try {
      final respuesta = await _functions
          .httpsCallable(
        'listarPostulacionesVip',
        options: HttpsCallableOptions(
          timeout: const Duration(seconds: 30),
        ),
      )
          .call({
        'estado': estadoConsultado,
      });

      final datos = Map<String, dynamic>.from(
        respuesta.data as Map,
      );

      final postulaciones = (datos['postulaciones'] as List)
          .map((item) => Map<String, dynamic>.from(item as Map))
          .toList();

      if (!mounted || !_tienePermiso || estadoConsultado != _estado) {
        return;
      }

      setState(() {
        _postulaciones = postulaciones;
        _cargando = false;
      });
    } on FirebaseFunctionsException catch (error) {
      if (!mounted || !_tienePermiso || estadoConsultado != _estado) {
        return;
      }

      setState(() {
        _error = error.message ?? 'No fue posible consultar las postulaciones.';
        _cargando = false;
      });
    } catch (_) {
      if (!mounted || !_tienePermiso || estadoConsultado != _estado) {
        return;
      }

      setState(() {
        _error = 'No fue posible consultar las postulaciones.';
        _cargando = false;
      });
    }
  }

  // ======================================================
  // BÚSQUEDA LOCAL
  // ======================================================

  List<Map<String, dynamic>> get _postulacionesFiltradas {
    final consulta = _busqueda.trim().toLowerCase();

    if (consulta.isEmpty) return _postulaciones;

    return _postulaciones.where((item) {
      final campos = [
        _texto(item['nombre']),
        _texto(item['celular']),
        _texto(item['placa']),
        _texto(item['marca']),
        _texto(item['modelo']),
      ];

      return campos.any(
        (campo) => campo.toLowerCase().contains(consulta),
      );
    }).toList();
  }

  Future<void> _cambiarEstado(String estado) async {
    if (_cargando || _estado == estado) return;

    setState(() {
      _estado = estado;
    });

    await _cargarPostulaciones();
  }

  // ======================================================
  // ABRIR DETALLE
  // ======================================================

  Future<void> _abrirDetalle(
    Map<String, dynamic> postulacion,
  ) async {
    if (!_tienePermiso || _cargando) return;

    final actualizado = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => DetallePostulacionVipPage(
          postulacion: postulacion,
        ),
      ),
    );

    if (!mounted || !_tienePermiso) return;

    if (actualizado == true) {
      await _cargarPostulaciones();
    }
  }

  // ======================================================
  // ESTADOS
  // ======================================================

  Color _colorEstado(String estado) {
    switch (estado) {
      case 'aprobada':
        return Colors.green;
      case 'rechazada':
        return Colors.red;
      default:
        return Colors.orange;
    }
  }

  String _nombreEstado(String estado) {
    switch (estado) {
      case 'aprobada':
        return 'Aprobada';
      case 'rechazada':
        return 'Rechazada';
      default:
        return 'Pendiente';
    }
  }

  Widget _indicadorEstado(String estado) {
    final color = _colorEstado(estado);

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 10,
        vertical: 6,
      ),
      decoration: BoxDecoration(
        color: color.withAlpha(25),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        _nombreEstado(estado),
        style: TextStyle(
          color: color,
          fontWeight: FontWeight.w600,
          fontSize: 12,
        ),
      ),
    );
  }

  // ======================================================
  // TARJETA DE POSTULACIÓN
  // ======================================================

  Widget _tarjetaPostulacion(
    Map<String, dynamic> postulacion,
  ) {
    final tema = Theme.of(context);

    final nombre = _texto(postulacion['nombre']);
    final imagen = _texto(postulacion['image']);
    final placa = _texto(postulacion['placa']);
    final marca = _texto(postulacion['marca']);
    final modelo = _texto(postulacion['modelo']);
    final celular = _texto(postulacion['celular']);
    final color = _texto(postulacion['color']);
    final estado = _texto(postulacion['estado']);

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _abrirDetalle(postulacion),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CircleAvatar(
                    radius: 28,
                    backgroundColor: Colors.amber.withAlpha(35),
                    foregroundImage:
                        imagen.isNotEmpty ? NetworkImage(imagen) : null,
                    child: Icon(
                      Icons.person,
                      color: Colors.amber.shade800,
                      size: 28,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          nombre.isEmpty ? 'Conductor sin nombre' : nombre,
                          style: tema.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          celular.isEmpty ? 'Sin celular registrado' : celular,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  _indicadorEstado(estado),
                ],
              ),
              const Divider(height: 24),
              Wrap(
                spacing: 16,
                runSpacing: 10,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.amber,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      placa.isEmpty ? 'Sin placa' : placa,
                      style: const TextStyle(
                        color: Colors.black,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1,
                      ),
                    ),
                  ),
                  Text('Marca: $marca'),
                  Text('Modelo: $modelo'),
                  Text('Color: $color'),
                ],
              ),
              if (postulacion['vehiculo_activo'] != true) ...[
                const SizedBox(height: 12),
                const Text(
                  'Este vehículo ya no es el vehículo activo.',
                  style: TextStyle(
                    color: Colors.orange,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Wrap(
                spacing: 16,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'Postulación: '
                    '${_fecha(postulacion['creado_en'])}',
                    style: tema.textTheme.bodySmall,
                  ),
                  TextButton.icon(
                    onPressed: () => _abrirDetalle(postulacion),
                    icon: const Icon(Icons.visibility_outlined),
                    label: const Text('Ver postulación'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ======================================================
  // CONTENIDO DEL LISTADO
  // ======================================================

  Widget _construirListado() {
    if (_cargando) {
      return const Padding(
        padding: EdgeInsets.all(40),
        child: Center(
          child: CircularProgressIndicator(),
        ),
      );
    }

    if (_error != null) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Center(
          child: Text(
            _error!,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.red),
          ),
        ),
      );
    }

    final filtradas = _postulacionesFiltradas;

    if (filtradas.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(40),
        child: Column(
          children: [
            const Icon(
              Icons.assignment_outlined,
              size: 48,
              color: Colors.grey,
            ),
            const SizedBox(height: 12),
            Text(
              _busqueda.trim().isEmpty
                  ? 'No hay postulaciones ${_estados[_estado]!.toLowerCase()}.'
                  : 'No se encontraron coincidencias.',
              textAlign: TextAlign.center,
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '${filtradas.length} postulaciones',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 12),
        ...filtradas.map(_tarjetaPostulacion),
      ],
    );
  }

  // ======================================================
  // PANTALLA PRINCIPAL
  // ======================================================

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);

    final rol = (context.watch<OperadorProvider>().rolActual ?? '').trim();

    final autorizado = rol == 'Master' || rol == 'operadorFull';

    return MainLayout(
      pageTitle: 'Meta X VIP',
      content: !autorizado
          ? const Center(
              child: Text(
                'No tienes permiso para acceder a este módulo.',
              ),
            )
          : LayoutBuilder(
              builder: (context, constraints) {
                final compacto = constraints.maxWidth < 600;

                return SizedBox(
                  height: constraints.maxHeight,
                  child: SingleChildScrollView(
                    padding: EdgeInsets.all(compacto ? 12 : 22),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 12,
                          runSpacing: 12,
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Meta X VIP',
                                  style: tema.textTheme.headlineSmall?.copyWith(
                                    fontWeight: FontWeight.w800,
                                    fontSize: compacto ? 22 : 28,
                                  ),
                                ),
                                const SizedBox(height: 5),
                                const Text(
                                  'Gestiona las postulaciones VIP.',
                                ),
                              ],
                            ),
                            OutlinedButton.icon(
                              onPressed:
                                  _cargando ? null : _cargarPostulaciones,
                              icon: const Icon(Icons.refresh),
                              label: const Text('Actualizar'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 22),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: _estados.entries.map((item) {
                            return ChoiceChip(
                              label: Text(item.value),
                              selected: _estado == item.key,
                              selectedColor: Colors.amber.withAlpha(65),
                              onSelected: _cargando
                                  ? null
                                  : (seleccionado) {
                                      if (seleccionado) {
                                        _cambiarEstado(item.key);
                                      }
                                    },
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: 16),
                        TextField(
                          decoration: InputDecoration(
                            labelText: 'Buscar postulación',
                            hintText: 'Nombre, placa o celular',
                            prefixIcon: const Icon(Icons.search),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          onChanged: (valor) {
                            setState(() {
                              _busqueda = valor;
                            });
                          },
                        ),
                        const SizedBox(height: 18),
                        _construirListado(),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }
}
