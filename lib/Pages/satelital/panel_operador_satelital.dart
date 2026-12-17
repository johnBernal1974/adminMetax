import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';

import '../../common/main_layout.dart';
import '../../models/conductor_model.dart';
import '../DriverDetailPage/driver_detail_page.dart';

import 'package:provider/provider.dart';
import '../../providers/operador_provider.dart';
import 'package:just_audio/just_audio.dart';
import '../../widget/formulario_sancion_manual.dart';

class PanelOperadoraPage extends StatefulWidget {
  const PanelOperadoraPage({super.key});

  @override
  State<PanelOperadoraPage> createState() => _PanelOperadoraPageState();
}

class _PanelOperadoraPageState extends State<PanelOperadoraPage> {
  final _formKey = GlobalKey<FormState>();

  bool _mostrarServiciosEnMovil = true;

  // 🔎 BUSCADOR DE CLIENTES FRECUENTES
  final TextEditingController _buscarClienteController =
      TextEditingController();
  final TextEditingController _clienteController = TextEditingController();
  final TextEditingController _barrioController = TextEditingController();
  final TextEditingController _direccionController = TextEditingController();
  final TextEditingController _celularController = TextEditingController();

// 💳 FORMA DE PAGO DEL SERVICIO DE RADIO
  String _metodoPagoSeleccionado = 'Efectivo';

// 🚕 REQUERIMIENTOS ESPECIALES DEL SERVICIO DE RADIO
  final Set<String> _requerimientosSeleccionados = {};

  // 🏢 INDICA SI EL CONDUCTOR DEBE DEJAR $1.000 EN PORTERÍA
  bool _dejarDineroPorteria = false;

  bool _isLoading = false;
  bool _isSaving = false;
  // 🧪 Pruebas de radio: desactivado por defecto
  bool _modoPruebaRadio = false;
  bool _soloVip = false;
  int _cantidadServicios = 1;

// ✏️ ID del cliente cuando estamos editándolo
  String? _editingClientId;

// 👤 Cliente frecuente seleccionado para solicitar un servicio
  String? _clienteFrecuenteSeleccionadoId;

// 🆕 Indica que estamos creando un cliente nuevo
  bool _creandoClienteNuevo = false;

  // 🧠 Lista en memoria para guardar los clientes frecuentes sin gastar lecturas
  List<Map<String, dynamic>> _listaClientesFrecuentes = [];
  bool _cargandoClientes = true;

  @override
  void initState() {
    super.initState();
    _cargarClientesFrecuentes(); // 📥 Cargamos de la BD una sola vez al abrir la página
  }

  // 📥 Función para leer los clientes frecuentes desde 'ManualClients'
  Future<void> _cargarClientesFrecuentes() async {
    try {
      final querySnapshot = await FirebaseFirestore.instance
          .collection('ManualClients')
          .orderBy('cliente', descending: false)
          .get();

      final List<Map<String, dynamic>> listaCargada = [];
      for (var doc in querySnapshot.docs) {
        final data = doc.data();
        listaCargada.add({
          'id': doc.id,
          'cliente': data['cliente'] ?? '',
          'barrio': data['barrio'] ?? '',
          'direccion': data['direccion'] ?? '',
          'celular': data['celular'] ?? '',
          'dejarDineroPorteria': data['dejarDineroPorteria'] ?? false,
        });
      }

      if (mounted) {
        setState(() {
          _listaClientesFrecuentes = listaCargada;
          _cargandoClientes = false;
        });
      }
    } catch (e) {
      if (kDebugMode) print('Error cargando clientes frecuentes: $e');
      if (mounted) setState(() => _cargandoClientes = false);
    }
  }

  @override
  void dispose() {
    _buscarClienteController.dispose();
    _clienteController.dispose();
    _barrioController.dispose();
    _direccionController.dispose();
    _celularController.dispose();
    super.dispose();
  }

  Future<List<String>> _generarNumerosViajesRadio(int cantidad) async {
    final db = FirebaseFirestore.instance;

    final ahoraColombia =
    DateTime.now().toUtc().subtract(const Duration(hours: 5));

    final anio = ahoraColombia.year;

    final contadorRef =
    db.collection('ContadoresViajesRadio').doc(anio.toString());

    return db.runTransaction<List<String>>((transaction) async {
      final snapshot = await transaction.get(contadorRef);

      final ultimoNumero = snapshot.exists
          ? ((snapshot.data()?['ultimoNumero'] as num?)?.toInt() ?? 0)
          : 0;

      transaction.set(contadorRef, {
        'ultimoNumero': ultimoNumero + cantidad,
        'anio': anio,
        'actualizadoAt': FieldValue.serverTimestamp(),
      });

      return List.generate(cantidad, (index) {
        final numero = ultimoNumero + index + 1;

        return 'RAD-$anio-${numero.toString().padLeft(6, '0')}';
      });
    });
  }

  Future<void> _enviarSolicitudRadio() async {
    if (_isLoading || _isSaving) return;
    if (!_formKey.currentState!.validate()) return;

    final cantidad = _cantidadServicios;
    if (cantidad < 1 || cantidad > 10) return;

    final db = FirebaseFirestore.instance;

    final soloVip = _soloVip;
    final modoPrueba = _modoPruebaRadio &&
        (context.read<OperadorProvider>().rolActual ?? '').trim() ==
            'Master';

    final cliente = _clienteController.text.trim();
    final barrio = _barrioController.text.trim();
    final direccion = _direccionController.text.trim();
    final celular = _celularController.text.trim();

    final metodoPago = _metodoPagoSeleccionado;
    final requerimientos = _requerimientosSeleccionados.toList();
    final dejarDineroPorteria = _dejarDineroPorteria;
    final creandoClienteNuevo = _creandoClienteNuevo;

    setState(() => _isLoading = true);

    bool servicioRegistrado = false;
    int enviosConfirmados = 0;

    final List<String> travelIds = [];

    try {
      final numerosViaje =
      await _generarNumerosViajesRadio(cantidad);

      final batch = db.batch();

      // Guardar el cliente nuevo una sola vez.
      if (creandoClienteNuevo) {
        final clienteRef = db.collection('ManualClients').doc();

        batch.set(clienteRef, {
          'cliente': cliente,
          'cliente_lower': cliente.toLowerCase(),
          'barrio': barrio,
          'direccion': direccion,
          'celular': celular,
          'dejarDineroPorteria': dejarDineroPorteria,
          'createdAt': FieldValue.serverTimestamp(),
        });
      }

      // Crear cada servicio de manera independiente.
      for (int i = 0; i < cantidad; i++) {
        final travelRef = db.collection('TravelInfo').doc();
        final manualRef = db.collection('ManualServices').doc();

        final travelId = travelRef.id;
        final numeroViajeRadio = numerosViaje[i];

        final clienteServicio = cantidad > 1
            ? '$cliente (${i + 1} de $cantidad)'
            : cliente;

        const ordinales = [
          'primer',
          'segundo',
          'tercer',
          'cuarto',
          'quinto',
          'sexto',
          'séptimo',
          'octavo',
          'noveno',
          'décimo',
        ];

        final barrioServicio = cantidad > 1
            ? '$barrio, ${ordinales[i]} servicio'
            : barrio;

        travelIds.add(travelId);

        // 1. Registrar en TravelInfo.
        batch.set(travelRef, {
          'id': travelId,
          'idClient': travelId,
          'numeroViaje': numeroViajeRadio,
          'cliente': clienteServicio,
          'barrio': barrioServicio,
          'direccion': direccion,
          'celular': celular,
          'origin': '$barrio, $direccion',
          'destination': 'Servicio por Radio Operador',
          'fromLat': 4.1420,
          'fromLng': -73.6266,
          'toLat': 4.1420,
          'toLng': -73.6266,
          'tarifa': 0.0,
          'tarifaInicial': 0.0,
          'tarifaDescuento': 0.0,
          'totalClientePaga': 0.0,
          'metodo_pago': metodoPago,
          'requerimientos': requerimientos,
          'soloVip': soloVip,
          'dejarDineroPorteria': dejarDineroPorteria,
          'apuntes': '',
          'tipo_servicio': 'radio',
          'status': 'created',
          'idDriver': '',
          'distancia': 0.0,
          'tiempoViaje': 0.0,
          'horaSolicitudViaje': FieldValue.serverTimestamp(),
          'createdAt': FieldValue.serverTimestamp(),
        });

        // 2. Registrar en ManualServices.
        batch.set(manualRef, {
          'travelId': travelId,
          'numeroViaje': numeroViajeRadio,
          'cliente': clienteServicio,
          'cliente_lower': cliente.toLowerCase(),
          'barrio': barrio,
          'direccion': direccion,
          'celular': celular,
          'metodo_pago': metodoPago,
          'requerimientos': requerimientos,
          'soloVip': soloVip,
          'dejarDineroPorteria': dejarDineroPorteria,
          'status': 'enviado',
          'createdAt': FieldValue.serverTimestamp(),
        });
      }

      // Guardar todos los documentos juntos.
      await batch.commit();

      servicioRegistrado = true;

      // Actualizar clientes únicamente si se creó uno nuevo.
      if (creandoClienteNuevo && mounted) {
        await _cargarClientesFrecuentes();
      }

      final url = Uri.parse(
        'https://us-central1-apptaxi-e641d.cloudfunctions.net/broadcastManualService',
      );

      // 3. Transmitir cada servicio independientemente.
      for (int i = 0; i < travelIds.length; i++) {
        final travelId = travelIds[i];

        final clienteServicio = cantidad > 1
            ? '$cliente (${i + 1} de $cantidad)'
            : cliente;
        try {
          final respuesta = await http.post(
            url,
            headers: {
              'Content-Type': 'application/json',
              'x-metax-secret': 'para_enviar_notificaciones_2026_metax_user',
            },
            body: jsonEncode({
              'serviceId': travelId,
              'cliente': clienteServicio,
              'barrio': barrio,
              'direccion': direccion,
              'celular': celular,
              'metodo_pago': metodoPago,
              'requerimientos': requerimientos,
              'soloVip': soloVip,
              'dejarDineroPorteria': dejarDineroPorteria,
              'tipo_servicio': 'radio',
              'modoPrueba': modoPrueba,
            }),
          ).timeout(const Duration(seconds: 60));

          final resultado = jsonDecode(respuesta.body);

          if (respuesta.statusCode == 200 &&
              resultado['ok'] == true) {
            enviosConfirmados++;
          }
        } catch (e) {
          if (kDebugMode) {
            print('Error transmitiendo servicio $travelId: $e');
          }
        }
      }

      if (!mounted) return;

      final todosEnviados = enviosConfirmados == cantidad;

      final String mensaje;

      if (todosEnviados) {
        mensaje = cantidad == 1
            ? '✅ ¡Servicio de radio emitido con éxito!'
            : '✅ ¡$cantidad servicios de radio emitidos con éxito!';
      } else if (cantidad == 1) {
        mensaje =
        'Servicio registrado, pero no se confirmó el envío. '
            'Puedes retransmitirlo desde su tarjeta.';
      } else {
        mensaje =
        '$cantidad servicios registrados. '
            '$enviosConfirmados transmisiones confirmadas. '
            '${cantidad - enviosConfirmados} sin confirmar. '
            'Puedes retransmitirlos desde sus tarjetas.';
      }

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(mensaje),
          backgroundColor:
          todosEnviados ? Colors.green : Colors.orange,
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              servicioRegistrado
                  ? 'Servicios registrados. Verifica sus tarjetas '
                  'antes de retransmitir.'
                  : 'No se confirmó el registro. Verifica el panel '
                  'antes de volver a lanzar. Error: $e',
            ),
            backgroundColor:
            servicioRegistrado ? Colors.orange : Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          if (servicioRegistrado) {
            _editingClientId = null;
            _clienteFrecuenteSeleccionadoId = null;
            _creandoClienteNuevo = false;

            _clienteController.clear();
            _barrioController.clear();
            _direccionController.clear();
            _celularController.clear();

            _metodoPagoSeleccionado = 'Efectivo';
            _requerimientosSeleccionados.clear();
            _dejarDineroPorteria = false;
            _soloVip = false;
            _cantidadServicios = 1;
          }

          _isLoading = false;
        });
      }
    }
  }

  // =====================================================
// 🔎 SELECCIONAR CLIENTE DESDE EL BUSCADOR RÁPIDO
// =====================================================
  void _seleccionarClienteDesdeBuscador(Map<String, dynamic> cliente) {
    setState(() {
      _clienteFrecuenteSeleccionadoId = cliente['id']?.toString();
      _creandoClienteNuevo = false;
      _editingClientId = null;

      _clienteController.text = (cliente['cliente'] ?? '').toString();

      _barrioController.text = (cliente['barrio'] ?? '').toString();

      _direccionController.text = (cliente['direccion'] ?? '').toString();

      _celularController.text = (cliente['celular'] ?? '').toString();

      _dejarDineroPorteria = cliente['dejarDineroPorteria'] == true;

      // Limpiamos la búsqueda después de seleccionar
      _buscarClienteController.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final rolActual =
        (context.watch<OperadorProvider>().rolActual ?? '').trim();

    final esMaster = rolActual == 'Master';

    final bool puedeSancionar = const {
      'master',
      'operadorfull',
      'operador1',
      'operador2',
    }.contains(rolActual.toLowerCase());

    final anchoPantalla = MediaQuery.sizeOf(context).width;
    final esMovil = anchoPantalla < 700;

    debugPrint(
      '📱 METAX PANEL: ancho=$anchoPantalla, esMovil=$esMovil',
    );

    final formulario = Container(
      padding: EdgeInsets.all(esMovil ? 12 : 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: Colors.grey.withOpacity(0.1),
            blurRadius: 10,
            spreadRadius: 2,
          ),
        ],
      ),
      child: Form(
        key: _formKey,
        child: Column(
          children: [
            Expanded(
              child: ListView(
                children: [
                  Divider(color: Colors.grey.shade200),
                  const SizedBox(height: 8),

                  // ACCIONES DEL CLIENTE
                  Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (!_creandoClienteNuevo && _editingClientId == null)
                        TextButton.icon(
                          onPressed: _limpiarFormularioEdicion,
                          icon: const Icon(
                            Icons.person_add_alt_1,
                            color: Colors.blueGrey,
                          ),
                          label: const Text(
                            'Nuevo cliente',
                            style: TextStyle(
                              color: Colors.blueGrey,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      if (_creandoClienteNuevo || _editingClientId != null) ...[
                        TextButton.icon(
                          onPressed: () {
                            setState(() {
                              _editingClientId = null;
                              _clienteFrecuenteSeleccionadoId = null;
                              _creandoClienteNuevo = false;
                              _clienteController.clear();
                              _barrioController.clear();
                              _direccionController.clear();
                              _celularController.clear();
                              _dejarDineroPorteria = false;
                            });
                          },
                          icon: const Icon(Icons.close, color: Colors.grey),
                          label: const Text(
                            'Cancelar',
                            style: TextStyle(color: Colors.grey),
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: (_isSaving ||
                                  _isLoading ||
                                  _clienteController.text.trim().isEmpty ||
                                  _barrioController.text.trim().isEmpty ||
                                  _direccionController.text.trim().isEmpty ||
                                  _celularController.text.trim().isEmpty)
                              ? null
                              : _guardarClienteFrecuente,
                          icon: _isSaving
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    color: Colors.green,
                                    strokeWidth: 2,
                                  ),
                                )
                              : Icon(
                                  _editingClientId != null
                                      ? Icons.save_as
                                      : Icons.person_add,
                                  size: 22,
                                ),
                          label: Text(
                            _isSaving
                                ? 'Guardando...'
                                : _editingClientId != null
                                    ? 'Actualizar Cliente'
                                    : 'Guardar Cliente',
                          ),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: _editingClientId != null
                                ? Colors.blue[800]
                                : Colors.green[800],
                            side: BorderSide(
                              color: _editingClientId != null
                                  ? Colors.blue.shade700
                                  : Colors.green.shade700,
                              width: 1.5,
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 16,
                            ),
                            textStyle: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),

                  const SizedBox(height: 12),

                  // BUSCADOR DE CLIENTES FRECUENTES
                  if (!_creandoClienteNuevo) ...[
                    TextField(
                      controller: _buscarClienteController,
                      decoration: InputDecoration(
                        labelText: 'Buscar cliente frecuente',
                        hintText: 'Buscar por nombre o celular',
                        border: const OutlineInputBorder(),
                        prefixIcon: const Icon(
                          Icons.search,
                          color: Colors.blueGrey,
                        ),
                        suffixIcon: _buscarClienteController.text.isNotEmpty
                            ? IconButton(
                                tooltip: 'Limpiar búsqueda',
                                icon: const Icon(Icons.close),
                                onPressed: () {
                                  setState(() {
                                    _buscarClienteController.clear();
                                  });
                                },
                              )
                            : null,
                      ),
                      onChanged: (valor) => setState(() {}),
                    ),
                    if (_buscarClienteController.text.trim().isNotEmpty) ...[
                      Builder(
                        builder: (context) {
                          final busqueda = _buscarClienteController.text
                              .trim()
                              .toLowerCase();

                          final resultados =
                              _listaClientesFrecuentes.where((cliente) {
                            final nombre = (cliente['cliente'] ?? '')
                                .toString()
                                .toLowerCase();

                            final celular =
                                (cliente['celular'] ?? '').toString();

                            return nombre.contains(busqueda) ||
                                celular.contains(busqueda);
                          }).toList();

                          if (resultados.isEmpty) {
                            return Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: Colors.grey.shade50,
                                border: Border.all(color: Colors.grey.shade300),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: const Text(
                                'No se encontraron clientes',
                                style: TextStyle(
                                  color: Colors.grey,
                                  fontSize: 13,
                                ),
                              ),
                            );
                          }

                          return Container(
                            constraints: const BoxConstraints(maxHeight: 220),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              border: Border.all(color: Colors.grey.shade300),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: ListView.separated(
                              shrinkWrap: true,
                              padding: EdgeInsets.zero,
                              itemCount: resultados.length,
                              separatorBuilder: (_, __) => Divider(
                                  height: 1, color: Colors.grey.shade200),
                              itemBuilder: (context, index) {
                                final cliente = resultados[index];
                                final nombre =
                                    (cliente['cliente'] ?? '').toString();
                                final direccion =
                                    (cliente['direccion'] ?? '').toString();

                                return ListTile(
                                  dense: true,
                                  leading: const Icon(
                                    Icons.person_outline,
                                    color: Colors.blueGrey,
                                  ),
                                  title: Text(
                                    nombre,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  subtitle: direccion.isNotEmpty
                                      ? Text(direccion)
                                      : null,
                                  onTap: () {
                                    _seleccionarClienteDesdeBuscador(cliente);
                                  },
                                );
                              },
                            ),
                          );
                        },
                      ),
                      const SizedBox(height: 12),
                    ],
                    const SizedBox(height: 16),
                    Builder(
                      builder: (context) {
                        final textoBusqueda =
                            _buscarClienteController.text.trim().toLowerCase();

                        final clientesFiltrados = textoBusqueda.isEmpty
                            ? _listaClientesFrecuentes
                            : _listaClientesFrecuentes.where((cliente) {
                                final nombre = (cliente['cliente'] ?? '')
                                    .toString()
                                    .toLowerCase();

                                final celular =
                                    (cliente['celular'] ?? '').toString();

                                return nombre.contains(textoBusqueda) ||
                                    celular.contains(textoBusqueda);
                              }).toList();

                        return _cargandoClientes
                            ? const LinearProgressIndicator()
                            : DropdownButtonFormField<String>(
                                value: clientesFiltrados.any(
                                  (element) =>
                                      element['cliente'] ==
                                      _clienteController.text,
                                )
                                    ? clientesFiltrados.firstWhere(
                                        (element) =>
                                            element['cliente'] ==
                                            _clienteController.text,
                                      )['id']
                                    : null,
                                decoration: const InputDecoration(
                                  labelText: 'Seleccionar Cliente Frecuente',
                                  border: OutlineInputBorder(),
                                  prefixIcon: Icon(
                                    Icons.person_search,
                                    color: Colors.amber,
                                  ),
                                ),
                                hint: const Text('-- Seleccione un cliente --'),
                                isExpanded: true,
                                selectedItemBuilder: (BuildContext context) {
                                  return clientesFiltrados.map<Widget>((item) {
                                    final nombreCliente =
                                        (item['cliente'] ?? '').toString();
                                    final direccion =
                                        (item['direccion'] ?? '').toString();

                                    return Align(
                                      alignment: Alignment.centerLeft,
                                      child: Text(
                                        '$nombreCliente ($direccion)',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                        ),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    );
                                  }).toList();
                                },
                                items: clientesFiltrados.map((item) {
                                  final idDoc = item['id'] as String;
                                  final nombreCliente =
                                      (item['cliente'] ?? '').toString();
                                  final direccion =
                                      (item['direccion'] ?? '').toString();

                                  return DropdownMenuItem<String>(
                                    value: idDoc,
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            '$nombreCliente ($direccion)',
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                        IconButton(
                                          icon: const Icon(
                                            Icons.edit_outlined,
                                            color: Colors.black54,
                                            size: 20,
                                          ),
                                          tooltip: 'Editar cliente',
                                          onPressed: () {
                                            Navigator.of(context).pop();
                                            setState(() {
                                              _editingClientId = idDoc;
                                              _clienteFrecuenteSeleccionadoId =
                                                  idDoc;
                                              _creandoClienteNuevo = false;
                                              _clienteController.text =
                                                  nombreCliente;
                                              _barrioController.text =
                                                  item['barrio'] ?? '';
                                              _direccionController.text =
                                                  direccion;
                                              _celularController.text =
                                                  item['celular'] ?? '';
                                              _dejarDineroPorteria =
                                                  item['dejarDineroPorteria'] ==
                                                      true;
                                            });
                                          },
                                        ),
                                        IconButton(
                                          icon: const Icon(
                                            Icons.delete_outline,
                                            color: Colors.black54,
                                            size: 20,
                                          ),
                                          tooltip: 'Eliminar cliente',
                                          onPressed: () {
                                            Navigator.of(context).pop();
                                            _confirmarYEliminarCliente(
                                              idDoc,
                                              nombreCliente,
                                            );
                                          },
                                        ),
                                      ],
                                    ),
                                  );
                                }).toList(),
                                onChanged: (String? nuevoId) {
                                  if (nuevoId == null) return;

                                  final clienteEncontrado =
                                      _listaClientesFrecuentes.firstWhere(
                                    (element) => element['id'] == nuevoId,
                                    orElse: () => {},
                                  );

                                  if (clienteEncontrado.isNotEmpty) {
                                    setState(() {
                                      _clienteFrecuenteSeleccionadoId = nuevoId;
                                      _creandoClienteNuevo = false;
                                      _editingClientId = null;

                                      _clienteController.text =
                                          clienteEncontrado['cliente'] ?? '';
                                      _barrioController.text =
                                          clienteEncontrado['barrio'] ?? '';
                                      _direccionController.text =
                                          clienteEncontrado['direccion'] ?? '';
                                      _celularController.text =
                                          clienteEncontrado['celular'] ?? '';
                                      _dejarDineroPorteria = clienteEncontrado[
                                              'dejarDineroPorteria'] ==
                                          true;
                                    });
                                  }
                                },
                              );
                      },
                    ),
                  ],

                  const SizedBox(height: 16),

                  // CAMPOS DE NUEVO CLIENTE O EDICIÓN
                  if (_creandoClienteNuevo || _editingClientId != null) ...[
                    TextFormField(
                      controller: _clienteController,
                      onChanged: (value) => setState(() {}),
                      decoration: const InputDecoration(
                        labelText: 'Nombre del Cliente',
                        border: OutlineInputBorder(),
                        prefixIcon: Icon(Icons.person),
                      ),
                      validator: (value) => value == null || value.isEmpty
                          ? 'Campo obligatorio'
                          : null,
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _barrioController,
                      onChanged: (value) => setState(() {}),
                      decoration: const InputDecoration(
                        labelText: 'Barrio / Sector',
                        border: OutlineInputBorder(),
                        prefixIcon: Icon(Icons.location_city),
                      ),
                      validator: (value) => value == null || value.isEmpty
                          ? 'Campo obligatorio'
                          : null,
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _direccionController,
                      onChanged: (value) => setState(() {}),
                      decoration: const InputDecoration(
                        labelText: 'Dirección Exacta o Referencia',
                        border: OutlineInputBorder(),
                        prefixIcon: Icon(Icons.home),
                      ),
                      validator: (value) => value == null || value.isEmpty
                          ? 'Campo obligatorio'
                          : null,
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _celularController,
                      onChanged: (value) => setState(() {}),
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(
                        labelText: 'Número de Celular',
                        border: OutlineInputBorder(),
                        prefixIcon: Icon(Icons.phone),
                      ),
                      validator: (value) => value == null || value.isEmpty
                          ? 'Campo obligatorio'
                          : null,
                    ),
                    const SizedBox(height: 24),
                  ],

                  // DATOS DEL CLIENTE SELECCIONADO
                  if (!_creandoClienteNuevo &&
                      _editingClientId == null &&
                      _clienteFrecuenteSeleccionadoId != null) ...[
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: Colors.grey.shade300,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(13),
                                decoration: BoxDecoration(
                                  color: Colors.blueGrey.shade50,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Icon(
                                  Icons.person_outline_rounded,
                                  color: Colors.blueGrey.shade700,
                                  size: 30,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Cliente seleccionado',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: Colors.grey.shade600,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      _clienteController.text,
                                      style: const TextStyle(
                                        fontSize: 18,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    const SizedBox(height: 5),
                                    Row(
                                      children: [
                                        Icon(
                                          Icons.check_circle_outline,
                                          color: Colors.green.shade700,
                                          size: 14,
                                        ),
                                        const SizedBox(width: 5),
                                        Expanded(
                                          child: Text(
                                            'Cliente frecuente',
                                            style: TextStyle(
                                              fontSize: 11,
                                              color: Colors.green.shade700,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),

                          const SizedBox(height: 12),

                          Divider(color: Colors.grey.shade200),

                          const SizedBox(height: 8),

                          _datoClienteRadio(
                            icono: Icons.location_city_outlined,
                            titulo: 'Barrio / Sector',
                            valor: _barrioController.text,
                          ),

                          const SizedBox(height: 10),

                          _datoClienteRadio(
                            icono: Icons.home_outlined,
                            titulo: 'Dirección',
                            valor: _direccionController.text,
                          ),

                          const SizedBox(height: 10),

                          _datoClienteRadio(
                            icono: Icons.phone_outlined,
                            titulo: 'Celular',
                            valor: _celularController.text,
                          ),

                          const SizedBox(height: 16),

                          // INFORMACIÓN DE PORTERÍA
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: _dejarDineroPorteria
                                  ? Colors.orange.shade50
                                  : Colors.green.shade50,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: _dejarDineroPorteria
                                    ? Colors.orange.shade200
                                    : Colors.green.shade200,
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  _dejarDineroPorteria
                                      ? Icons.account_balance_wallet_outlined
                                      : Icons.check_circle_outline,
                                  color: _dejarDineroPorteria
                                      ? Colors.orange.shade800
                                      : Colors.green.shade700,
                                  size: 25,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        _dejarDineroPorteria
                                            ? 'Pago en portería'
                                            : 'Sin pago en portería',
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.bold,
                                          color: _dejarDineroPorteria
                                              ? Colors.orange.shade800
                                              : Colors.green.shade700,
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        _dejarDineroPorteria
                                            ? 'El conductor debe dejar \$1.000.'
                                            : 'No se requiere dejar dinero.',
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: _dejarDineroPorteria
                                              ? Colors.orange.shade800
                                              : Colors.green.shade700,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                  if (_creandoClienteNuevo || _editingClientId != null)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      title: const Text(
                        'El conductor debe dejar \$1.000 en portería',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: const Text(
                        'Marque esta opción únicamente cuando aplique.',
                        style: TextStyle(fontSize: 12),
                      ),
                      value: _dejarDineroPorteria,
                      onChanged: (valor) {
                        setState(() {
                          _dejarDineroPorteria = valor ?? false;
                        });
                      },
                    ),

                  const SizedBox(height: 24),

                  // SOLICITAR SERVICIO
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: Colors.grey.shade300,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Selecciona las condiciones del servicio.',
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.grey.shade600,
                          ),
                        ),

                        const SizedBox(height: 16),

                        // FORMA DE PAGO
                        const Text(
                          'Forma de pago',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                          ),
                        ),

                        const SizedBox(height: 10),

                        LayoutBuilder(
                          builder: (context, constraints) {
                            final opciones = <String, IconData>{
                              'Efectivo': Icons.payments_outlined,
                              'Nequi': Icons.phone_android_rounded,
                              'Daviplata':
                                  Icons.account_balance_wallet_outlined,
                              'Llave': Icons.key_rounded,
                            };

                            final columnas =
                                constraints.maxWidth >= 320 ? 4 : 2;

                            final ancho =
                                (constraints.maxWidth - ((columnas - 1) * 8)) /
                                    columnas;

                            return Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: opciones.entries.map((opcion) {
                                final seleccionado =
                                    _metodoPagoSeleccionado == opcion.key;

                                final color = seleccionado
                                    ? Colors.green.shade700
                                    : Colors.blueGrey.shade600;

                                return SizedBox(
                                  width: ancho,
                                  child: Material(
                                    color: seleccionado
                                        ? Colors.green.shade50
                                        : Colors.white,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(10),
                                      side: BorderSide(
                                        color: seleccionado
                                            ? Colors.green.shade600
                                            : Colors.grey.shade300,
                                      ),
                                    ),
                                    child: InkWell(
                                      borderRadius: BorderRadius.circular(10),
                                      onTap: () {
                                        setState(() {
                                          _metodoPagoSeleccionado = opcion.key;
                                        });
                                      },
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 12,
                                          horizontal: 3,
                                        ),
                                        child: Column(
                                          children: [
                                            Icon(
                                              opcion.value,
                                              color: color,
                                              size: 23,
                                            ),
                                            const SizedBox(height: 6),
                                            Text(
                                              opcion.key,
                                              textAlign: TextAlign.center,
                                              style: TextStyle(
                                                fontSize: 12,
                                                color: color,
                                                fontWeight: seleccionado
                                                    ? FontWeight.bold
                                                    : FontWeight.w500,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              }).toList(),
                            );
                          },
                        ),

                        const SizedBox(height: 18),

                        Divider(color: Colors.grey.shade200),

                        const SizedBox(height: 10),

                        // REQUERIMIENTOS ESPECIALES
                        Row(
                          children: [
                            const Expanded(
                              child: Text(
                                'Requerimientos especiales',
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            if (_requerimientosSeleccionados.isNotEmpty)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.green.shade50,
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: Text(
                                  '${_requerimientosSeleccionados.length}',
                                  style: TextStyle(
                                    color: Colors.green.shade700,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                          ],
                        ),

                        const SizedBox(height: 4),

                        Text(
                          'Selecciona únicamente los que apliquen.',
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.grey.shade600,
                          ),
                        ),

                        const SizedBox(height: 12),

                        LayoutBuilder(
                          builder: (context, constraints) {
                            final requerimientos =
                                <String, Map<String, dynamic>>{
                              'Con Baúl': {
                                'titulo': 'Baúl',
                                'icono': Icons.luggage_outlined,
                                'color': Colors.blue.shade700,
                              },
                              'Con Portabicicletas': {
                                'titulo': 'Bicicletas',
                                'icono': Icons.pedal_bike_rounded,
                                'color': Colors.teal.shade700,
                              },
                              'Pasajero con Silla de ruedas': {
                                'titulo': 'Silla de ruedas',
                                'icono': Icons.accessible_rounded,
                                'color': Colors.purple.shade700,
                              },
                              'Transportan Mascotas': {
                                'titulo': 'Mascotas',
                                'icono': Icons.pets_rounded,
                                'color': Colors.orange.shade800,
                              },
                              'Con Aire acondicionado': {
                                'titulo': 'Aire acond.',
                                'icono': Icons.ac_unit_rounded,
                                'color': Colors.lightBlue.shade700,
                              },
                              'Con Cables de inicio': {
                                'titulo': 'Cables de inicio',
                                'icono': Icons.electrical_services,
                                'color': Colors.red.shade700,
                              },
                              'Con Compresor': {
                                'titulo': 'Compresor',
                                'icono': Icons.speed_rounded,
                                'color': Colors.deepOrange.shade700,
                              },
                              'Con vidrios polarizados': {
                                'titulo': 'Polarizados',
                                'icono': Icons.directions_car_outlined,
                                'color': Colors.blueGrey.shade800,
                              },
                              'LLevar sencíllo': {
                                'titulo': 'Sencillo',
                                'icono': Icons.monetization_on_outlined,
                                'color': Colors.green.shade700,
                              },
                              'Servicio Administrativo. Sin recargos': {
                                'titulo': 'Servicio administrativo',
                                'icono': Icons.admin_panel_settings_outlined,
                                'color': Colors.green.shade700,
                              },
                            };

                            final int columnas = constraints.maxWidth >= 390
                                ? 5
                                : constraints.maxWidth >= 300
                                    ? 4
                                    : constraints.maxWidth >= 225
                                        ? 3
                                        : 2;

                            const double espacio = 5;

                            final double ancho = (constraints.maxWidth -
                                    ((columnas - 1) * espacio)) /
                                columnas;

                            return Wrap(
                              spacing: espacio,
                              runSpacing: espacio,
                              children: requerimientos.entries.map((opcion) {
                                final seleccionado =
                                    _requerimientosSeleccionados
                                        .contains(opcion.key);

                                final colorIcono =
                                    opcion.value['color'] as Color;

                                return SizedBox(
                                  width: ancho,
                                  child: Material(
                                    color: seleccionado
                                        ? Colors.green.shade50
                                        : Colors.white,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(8),
                                      side: BorderSide(
                                        color: seleccionado
                                            ? Colors.green.shade600
                                            : Colors.grey.shade300,
                                        width: seleccionado ? 1.5 : 1,
                                      ),
                                    ),
                                    clipBehavior: Clip.antiAlias,
                                    child: InkWell(
                                      onTap: () {
                                        setState(() {
                                          if (seleccionado) {
                                            _requerimientosSeleccionados
                                                .remove(opcion.key);
                                          } else {
                                            _requerimientosSeleccionados
                                                .add(opcion.key);
                                          }
                                        });
                                      },
                                      child: Stack(
                                        children: [
                                          Container(
                                            width: double.infinity,
                                            constraints: const BoxConstraints(
                                              minHeight: 64,
                                            ),
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 3,
                                              vertical: 7,
                                            ),
                                            child: Column(
                                              mainAxisAlignment:
                                                  MainAxisAlignment.center,
                                              children: [
                                                Icon(
                                                  opcion.value['icono']
                                                      as IconData,
                                                  color: colorIcono,
                                                  size: 22,
                                                ),
                                                const SizedBox(height: 4),
                                                Text(
                                                  opcion.value['titulo']
                                                      as String,
                                                  textAlign: TextAlign.center,
                                                  style: TextStyle(
                                                    fontSize: 10,
                                                    height: 1.1,
                                                    color: seleccionado
                                                        ? Colors.green.shade800
                                                        : Colors.grey.shade800,
                                                    fontWeight: seleccionado
                                                        ? FontWeight.bold
                                                        : FontWeight.w500,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          if (seleccionado)
                                            Positioned(
                                              top: 3,
                                              right: 3,
                                              child: Icon(
                                                Icons.check_circle,
                                                color: Colors.green.shade700,
                                                size: 13,
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ),
                                );
                              }).toList(),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
              ),
            ),

            Divider(color: Colors.grey.shade200),
            const SizedBox(height: 8),

            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              dense: false,
              activeColor: Colors.amber.shade800,
              secondary: Image.asset(
                'assets/insignia_vip.png',
                width: 60,
                height: 50,
                fit: BoxFit.contain,
              ),
              title: const Text(
                'Solo Meta X VIP',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                ),
              ),
              value: _soloVip,
              onChanged: _isLoading
                  ? null
                  : (valor) {
                      setState(() {
                        _soloVip = valor ?? false;
                      });
                    },
            ),

            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Cantidad de servicios',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      onPressed: _isLoading || _cantidadServicios <= 1
                          ? null
                          : () {
                        setState(() => _cantidadServicios--);
                      },
                      icon: const Icon(Icons.remove_circle_outline),
                    ),
                    Text(
                      '$_cantidadServicios',
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    IconButton(
                      onPressed: _isLoading || _cantidadServicios >= 10
                          ? null
                          : () {
                        setState(() => _cantidadServicios++);
                      },
                      icon: const Icon(Icons.add_circle_outline),
                    ),
                  ],
                ),
              ],
            ),

            const SizedBox(height: 8),

            // LANZAR SERVICIO
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: (_isLoading ||
                        _isSaving ||
                        _clienteController.text.trim().isEmpty ||
                        _barrioController.text.trim().isEmpty ||
                        _direccionController.text.trim().isEmpty ||
                        _celularController.text.trim().isEmpty)
                    ? null
                    : _enviarSolicitudRadio,
                icon: _isLoading
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          color: Colors.white,
                          strokeWidth: 2,
                        ),
                      )
                    : const Icon(
                        Icons.podcasts_rounded,
                        size: 24,
                      ),
                label: Text(
                  _isLoading
                      ? 'Transmitiendo...'
                      : _cantidadServicios == 1
                      ? 'Lanzar servicio'
                      : 'Lanzar $_cantidadServicios servicios',
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.green.shade700,
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: Colors.grey.shade200,
                  disabledForegroundColor: Colors.grey.shade500,
                  elevation: 0,
                  minimumSize: const Size(
                    double.infinity,
                    52,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                  textStyle: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),

            const SizedBox(height: 10),

            Center(
              child: Text(
                'El servicio se transmitirá a los conductores.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 11,
                  color: Colors.grey.shade600,
                ),
              ),
            ),
            const SizedBox(height: 4),
          ],
        ),
      ),
    );

    final servicios = _ServiciosEnVivoPanel(
      puedeSancionar: puedeSancionar,
      onRelanzarServicio: _relanzarServicioExistente,
      onCancelarServicio: _cancelarServicioManual,
      onFinalizarServicio: _finalizarServicioRadio,
      onOcultarServicio: _ocultarServicioManual,
    );

    return MainLayout(
      pageTitle: 'Central de Radio',
      menuHamburguesa: true,
      content: LayoutBuilder(
        builder: (context, constraints) {
          final bool pantallaCompacta = constraints.maxWidth < 850;

          final colorPrincipal = Theme.of(context).primaryColor;

          return Container(
            color: const Color(0xFFF5F6F8),
            padding: EdgeInsets.all(
              pantallaCompacta ? 12 : 24,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // ENCABEZADO PRINCIPAL
                Container(
                  width: double.infinity,
                  padding: EdgeInsets.all(
                    pantallaCompacta ? 14 : 20,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: Colors.grey.shade300,
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: colorPrincipal.withOpacity(0.12),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          Icons.podcasts_rounded,
                          color: colorPrincipal,
                          size: pantallaCompacta ? 26 : 34,
                        ),
                      ),

                      const SizedBox(width: 16),

                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Central de Radio',
                              style: TextStyle(
                                fontSize: pantallaCompacta ? 21 : 26,
                                fontWeight: FontWeight.bold,
                                color: Colors.grey.shade900,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Despacho y seguimiento de servicios',
                              style: TextStyle(
                                fontSize: pantallaCompacta ? 12 : 14,
                                color: Colors.grey.shade600,
                              ),
                            ),
                          ],
                        ),
                      ),

                      // MODO PRUEBA - EXCLUSIVO MASTER
                      if (esMaster) ...[
                        const SizedBox(width: 8),
                        Tooltip(
                          message: _modoPruebaRadio
                              ? 'Envío exclusivo al conductor de prueba.'
                              : 'Despacho normal a conductores disponibles.',
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: _modoPruebaRadio
                                  ? Colors.orange.shade50
                                  : Colors.grey.shade50,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: _modoPruebaRadio
                                    ? Colors.orange.shade400
                                    : Colors.grey.shade300,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.science_outlined,
                                  size: 22,
                                  color: _modoPruebaRadio
                                      ? Colors.orange.shade800
                                      : Colors.blueGrey.shade600,
                                ),
                                if (!pantallaCompacta) ...[
                                  const SizedBox(width: 8),
                                  Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        _modoPruebaRadio
                                            ? 'Modo prueba activo'
                                            : 'Modo prueba',
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.bold,
                                          color: _modoPruebaRadio
                                              ? Colors.orange.shade900
                                              : Colors.grey.shade900,
                                        ),
                                      ),
                                      Text(
                                        _modoPruebaRadio
                                            ? 'Solo conductor de prueba'
                                            : 'Despacho normal',
                                        style: TextStyle(
                                          fontSize: 10,
                                          color: _modoPruebaRadio
                                              ? Colors.orange.shade800
                                              : Colors.grey.shade600,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(width: 8),
                                ],
                                Switch(
                                  value: _modoPruebaRadio,
                                  activeColor: Colors.orange.shade700,
                                  onChanged: (valor) {
                                    setState(() {
                                      _modoPruebaRadio = valor;
                                    });
                                  },
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),

                const SizedBox(height: 16),

                // NAVEGACIÓN PARA PANTALLAS COMPACTAS
                if (pantallaCompacta) ...[
                  Container(
                    padding: const EdgeInsets.all(5),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: Colors.grey.shade300,
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: _pestanaRadio(
                            titulo: 'Servicios en vivo',
                            icono: Icons.list_alt_rounded,
                            seleccionada: _mostrarServiciosEnMovil,
                            onTap: () {
                              setState(() {
                                _mostrarServiciosEnMovil = true;
                              });
                            },
                          ),
                        ),
                        const SizedBox(width: 5),
                        Expanded(
                          child: _pestanaRadio(
                            titulo: 'Despachar',
                            icono: Icons.add_circle_outline,
                            seleccionada: !_mostrarServiciosEnMovil,
                            onTap: () {
                              setState(() {
                                _mostrarServiciosEnMovil = false;
                              });
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                ],

                // ÁREA PRINCIPAL DE TRABAJO
                Expanded(
                  child: pantallaCompacta
                      ? IndexedStack(
                          index: _mostrarServiciosEnMovil ? 0 : 1,
                          children: [
                            servicios,
                            formulario,
                          ],
                        )
                      : Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              flex: 2,
                              child: formulario,
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              flex: 3,
                              child: servicios,
                            ),
                          ],
                        ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _datoClienteRadio({
    required IconData icono,
    required String titulo,
    required String valor,
  }) {
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(9),
          decoration: BoxDecoration(
            color: Colors.blueGrey.shade50,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(
            icono,
            size: 19,
            color: Colors.blueGrey.shade600,
          ),
        ),
        const SizedBox(width: 11),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                titulo,
                style: TextStyle(
                  fontSize: 11,
                  color: Colors.grey.shade600,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                valor.isEmpty ? 'No registrado' : valor,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: Colors.grey.shade900,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _pestanaRadio({
    required String titulo,
    required IconData icono,
    required bool seleccionada,
    required VoidCallback onTap,
  }) {
    final colorPrincipal = Theme.of(context).primaryColor;

    return Material(
      color: seleccionada ? colorPrincipal : Colors.transparent,
      borderRadius: BorderRadius.circular(9),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(9),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: 8,
            vertical: 14,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icono,
                size: 19,
                color: seleccionada ? Colors.white : Colors.grey.shade700,
              ),
              const SizedBox(width: 7),
              Flexible(
                child: Text(
                  titulo,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: seleccionada ? Colors.white : Colors.grey.shade700,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _datoCliente(IconData icono, String valor) {
    return Row(
      children: [
        Icon(icono, size: 20),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            valor,
            style: const TextStyle(fontSize: 14),
          ),
        ),
      ],
    );
  }

  // 🗑️ Función para eliminar un cliente frecuente de 'ManualClients'
  Future<void> _eliminarClienteFrecuente(
      String idDoc, String nombreCliente) async {
    try {
      await FirebaseFirestore.instance
          .collection('ManualClients')
          .doc(idDoc)
          .delete();

      // Recargamos la lista para que desaparezca del menú
      await _cargarClientesFrecuentes();

      // Si el formulario tenía los datos de este cliente, lo limpiamos opcionalmente
      if (_clienteController.text == nombreCliente) {
        _clienteController.clear();
        _barrioController.clear();
        _direccionController.clear();
        _celularController.clear();
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('🗑️ Cliente "$nombreCliente" eliminado'),
              backgroundColor: Colors.redAccent),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('❌ Error al eliminar: $e'),
              backgroundColor: Colors.red),
        );
      }
    }
  }

  // 🗑️ Función para confirmar y eliminar un cliente frecuente de 'ManualClients'
  Future<void> _confirmarYEliminarCliente(
      String idDoc, String nombreCliente) async {
    // Mostramos primero el diálogo de confirmación
    final bool? confirmar = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: const Text('Eliminar Cliente Frecuente'),
          content:
              Text('¿Estás seguro de que deseas eliminar a "$nombreCliente"?'),
          actions: [
            TextButton(
              onPressed: () =>
                  Navigator.of(dialogContext).pop(false), // Retorna falso
              child: const Text('Cancelar'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
              onPressed: () =>
                  Navigator.of(dialogContext).pop(true), // Retorna verdadero
              child: const Text('Sí, eliminar',
                  style: TextStyle(color: Colors.white)),
            ),
          ],
        );
      },
    );

    // Si el usuario confirma (presiona "Sí, eliminar"), procedemos con el borrado
    if (confirmar == true) {
      try {
        await FirebaseFirestore.instance
            .collection('ManualClients')
            .doc(idDoc)
            .delete();

        // Recargamos la lista para que desaparezca del menú
        await _cargarClientesFrecuentes();

        // Si el formulario tenía los datos de este cliente, lo limpiamos
        if (_clienteController.text == nombreCliente) {
          _clienteController.clear();
          _barrioController.clear();
          _direccionController.clear();
          _celularController.clear();
        }

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
                content: Text('🗑️ Cliente "$nombreCliente" eliminado'),
                backgroundColor: Colors.redAccent),
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
                content: Text('❌ Error al eliminar: $e'),
                backgroundColor: Colors.red),
          );
        }
      }
    }
  }

  Future<void> _relanzarServicioExistente(
    String travelId,
    String cliente,
    String barrio,
    String direccion,
    String celular,
  ) async {
    try {
      // 🔄 Recuperar las condiciones originales del servicio
      final travelDoc = await FirebaseFirestore.instance
          .collection('TravelInfo')
          .doc(travelId)
          .get();

      final travelData = travelDoc.data() ?? {};
      final clienteServicio =
      (travelData['cliente'] ?? cliente).toString();

      final metodoPago = (travelData['metodo_pago'] ?? 'Efectivo').toString();

      final requerimientos =
          List<String>.from(travelData['requerimientos'] ?? []);

      final dejarDineroPorteria = travelData['dejarDineroPorteria'] == true;
      final soloVip = travelData['soloVip'] == true;

      // 🔄 Reactivar el viaje para que pueda ser aceptado nuevamente
      await FirebaseFirestore.instance
          .collection('TravelInfo')
          .doc(travelId)
          .update({
        'status': 'created',
        'idDriver': '',
        'placa': FieldValue.delete(),
        'acceptedAt': FieldValue.delete(),
        'driverWaitingAt': FieldValue.delete(),
        'minutosAlOrigen': FieldValue.delete(),
        'horaInicioViaje': FieldValue.delete(),
        'cancelledAt': FieldValue.delete(),
        'cancelledBy': FieldValue.delete(),
        'cancelReason': FieldValue.delete(),
        'retrasoReportado': FieldValue.delete(),
        'motivoRetraso': FieldValue.delete(),
        'retrasoReportadoAt': FieldValue.delete(),
      });

      // 📡 Relanzar el mismo servicio
      final url = Uri.parse(
        'https://us-central1-apptaxi-e641d.cloudfunctions.net/broadcastManualService',
      );

      final respuesta = await http.post(
        url,
        headers: {
          'Content-Type': 'application/json',
          'x-metax-secret': 'para_enviar_notificaciones_2026_metax_user',
        },
        body: jsonEncode({
          'serviceId': travelId,
          'cliente': clienteServicio,
          'barrio': barrio,
          'direccion': direccion,
          'celular': celular,

          // 💳🚕 Conservamos las condiciones originales
          'metodo_pago': metodoPago,
          'requerimientos': requerimientos,
          'soloVip': soloVip,
          'dejarDineroPorteria': dejarDineroPorteria,
          'tipo_servicio': 'radio',
          'modoPrueba': _modoPruebaRadio &&
              (context.read<OperadorProvider>().rolActual ?? '').trim() ==
                  'Master',
        }),
      );

      final resultado = jsonDecode(respuesta.body);

      if (respuesta.statusCode != 200 || resultado['ok'] != true) {
        throw Exception(
          soloVip
              ? 'No se confirmó el envío a conductores Meta X VIP.'
              : 'No se confirmó el envío del servicio.',
        );
      }

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('🔄 ¡Servicio retransmitido con éxito!'),
          backgroundColor: Colors.blue,
        ),
      );
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('❌ Error al relanzar: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  // 👁️ OCULTAR TARJETA DE UN SERVICIO CANCELADO POR EL CONDUCTOR
  Future<void> _ocultarServicioManual(String manualDocId) async {
    try {
      if (manualDocId.isEmpty) return;

      await FirebaseFirestore.instance
          .collection('ManualServices')
          .doc(manualDocId)
          .delete();

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Servicio ocultado de la lista'),
          backgroundColor: Colors.blueGrey,
        ),
      );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('❌ Error al ocultar el servicio: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Future<void> _finalizarServicioRadio(
    String travelId,
  ) async {
    try {
      final resultado = await FirebaseFunctions.instanceFor(
        region: 'us-central1',
      ).httpsCallable('finalizarServicioRadioAdmin').call({
        'travelId': travelId,
      });

      final data = resultado.data;

      if (data is! Map || data['finalizado'] != true) {
        throw Exception('No se confirmó la finalización.');
      }

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Servicio finalizado correctamente'),
          backgroundColor: Colors.green,
        ),
      );
    } on FirebaseFunctionsException catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            e.message ?? 'No fue posible finalizar el servicio.',
          ),
          backgroundColor: Colors.red,
        ),
      );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'No se pudo confirmar la finalización del servicio.',
          ),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Future<void> _cancelarServicioManual(
      String travelId, String manualDocId) async {
    try {
      if (travelId.isNotEmpty) {
        final travelRef =
            FirebaseFirestore.instance.collection('TravelInfo').doc(travelId);
        final docSnapshot = await travelRef.get();

        if (docSnapshot.exists) {
          await travelRef.update({
            'status': 'cancelled',
            'cancelledAt': FieldValue.serverTimestamp(),
          });
        }
      }

      if (manualDocId.isNotEmpty) {
        await FirebaseFirestore.instance
            .collection('ManualServices')
            .doc(manualDocId)
            .delete();
      }

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('🗑️ Solicitud cancelada y removida'),
            backgroundColor: Colors.redAccent),
      );
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text('❌ Error al cancelar: $e'),
            backgroundColor: Colors.red),
      );
    }
  }

  Future<void> _guardarClienteFrecuente() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isSaving = true);

    try {
      if (kDebugMode) {
        print('✏️ ID CLIENTE EN EDICIÓN: $_editingClientId');
      }

      final cliente = _clienteController.text.trim();
      final barrio = _barrioController.text.trim();
      final direccion = _direccionController.text.trim();
      final celular = _celularController.text.trim();

      if (_editingClientId != null) {
        // ✏️ Si estamos editando, actualizamos el documento existente
        await FirebaseFirestore.instance
            .collection('ManualClients')
            .doc(_editingClientId)
            .update({
          'cliente': cliente,
          'cliente_lower': cliente.toLowerCase(),
          'barrio': barrio,
          'direccion': direccion,
          'celular': celular,
          'dejarDineroPorteria': _dejarDineroPorteria,
        });

        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text('✅ ¡Cliente frecuente actualizado con éxito!'),
              backgroundColor: Colors.blue),
        );
      } else {
        // ➕ Si no hay ID en edición, creamos uno nuevo
        await FirebaseFirestore.instance.collection('ManualClients').add({
          'cliente': cliente,
          'cliente_lower': cliente.toLowerCase(),
          'barrio': barrio,
          'direccion': direccion,
          'celular': celular,
          'dejarDineroPorteria': _dejarDineroPorteria,
          'createdAt': FieldValue.serverTimestamp(),
        });

        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text('✅ ¡Cliente frecuente guardado con éxito!'),
              backgroundColor: Colors.green),
        );
      }

      // ✅ Después de guardar/actualizar volvemos al estado inicial
      setState(() {
        _editingClientId = null;
        _clienteFrecuenteSeleccionadoId = null;
        _creandoClienteNuevo = false;

        _clienteController.clear();
        _barrioController.clear();
        _direccionController.clear();
        _celularController.clear();

        _dejarDineroPorteria = false;
      });

      await _cargarClientesFrecuentes();
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('❌ Error: $e'), backgroundColor: Colors.red),
      );
    } finally {
      setState(() => _isSaving = false);
    }
  }

// Función auxiliar para limpiar y salir del modo edición
  void _limpiarFormularioEdicion() {
    setState(() {
      // Ya no estamos editando ningún cliente
      _editingClientId = null;

      // Ya no hay un cliente frecuente seleccionado
      _clienteFrecuenteSeleccionadoId = null;

      // Entramos al modo NUEVO CLIENTE
      _creandoClienteNuevo = true;

      // Limpiamos los datos
      _clienteController.clear();
      _barrioController.clear();
      _direccionController.clear();
      _celularController.clear();

      // Valor inicial para un cliente nuevo
      _dejarDineroPorteria = false;
    });
  }
}

class _ServiciosEnVivoPanel extends StatefulWidget {
  final Future<void> Function(
    String travelId,
    String cliente,
    String barrio,
    String direccion,
    String celular,
  ) onRelanzarServicio;

  final Future<void> Function(
    String travelId,
    String manualDocId,
  ) onCancelarServicio;
  final Future<void> Function(
    String travelId,
  ) onFinalizarServicio;

  final Future<void> Function(
    String manualDocId,
  ) onOcultarServicio;

  final bool puedeSancionar;

  const _ServiciosEnVivoPanel({
    required this.puedeSancionar,
    required this.onRelanzarServicio,
    required this.onCancelarServicio,
    required this.onFinalizarServicio,
    required this.onOcultarServicio,
  });

  @override
  State<_ServiciosEnVivoPanel> createState() => _ServiciosEnVivoPanelState();
}

class _ServiciosEnVivoPanelState extends State<_ServiciosEnVivoPanel> {
  late final Stream<QuerySnapshot> _manualServicesStream;

  final AudioPlayer _radioAudioPlayer = AudioPlayer();

  Future<void> _colaAudioRadio = Future<void>.value();

  void _reproducirAlertaRadio(String estado) {
    String archivo;

    switch (estado) {
      case 'accepted':
        archivo = 'assets/audio/radio_aceptado.mp3';
        break;

      case 'driver_is_waiting':
        archivo = 'assets/audio/radio_puerta.mp3';
        break;

      case 'cancelByDriverAfterAccepted':
      case 'cancelTimeIsOver':
        archivo = 'assets/audio/radio_cancelado.mp3';
        break;

      default:
        return;
    }

    _colaAudioRadio = _colaAudioRadio.then((_) async {
      if (!mounted) return;

      try {
        await _radioAudioPlayer.setAsset(archivo);

        if (!mounted) return;

        await _radioAudioPlayer.play();

        debugPrint('[RADIO AUDIO] Reproducido: $estado');
      } catch (e) {
        debugPrint('[RADIO AUDIO] Error: $e');
      }
    });
  }

  @override
  void dispose() {
    _radioAudioPlayer.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();

    // Este stream se crea UNA SOLA VEZ.
    // Los setState de la columna izquierda ya no lo reinician.
    _manualServicesStream = FirebaseFirestore.instance
        .collection('ManualServices')
        .orderBy('createdAt', descending: true)
        .limit(20)
        .snapshots();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: Colors.grey.withOpacity(0.1),
            blurRadius: 10,
            spreadRadius: 2,
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                  color: Colors.blueGrey.shade50,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  Icons.monitor_heart_outlined,
                  color: Colors.blueGrey.shade700,
                  size: 26,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Servicios en vivo',
                      style: TextStyle(
                        fontSize: 21,
                        fontWeight: FontWeight.bold,
                        color: Colors.grey.shade900,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'Seguimiento de solicitudes de Radio',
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
          const SizedBox(height: 12),
          Divider(color: Colors.grey.shade200),
          const SizedBox(height: 8),
          Expanded(
            child: StreamBuilder<QuerySnapshot>(
              stream: _manualServicesStream,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(
                    child: CircularProgressIndicator(),
                  );
                }

                if (snapshot.hasError) {
                  return Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.cloud_off_outlined,
                          size: 42,
                          color: Colors.orange.shade700,
                        ),
                        const SizedBox(height: 12),
                        const Text(
                          'Información no disponible',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'No fue posible consultar los servicios.',
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  );
                }

                if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            padding: const EdgeInsets.all(24),
                            decoration: BoxDecoration(
                              color: Colors.blueGrey.shade50,
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              Icons.podcasts_rounded,
                              size: 46,
                              color: Colors.blueGrey.shade400,
                            ),
                          ),
                          const SizedBox(height: 18),
                          Text(
                            'No hay solicitudes registradas',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.bold,
                              color: Colors.grey.shade800,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Los servicios solicitados aparecerán aquí.',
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

                final docs = snapshot.data!.docs;

                return ListView.builder(
                  itemCount: docs.length,
                  itemBuilder: (context, index) {
                    final data = docs[index].data() as Map<String, dynamic>;

                    final travelId = (data['travelId'] ?? '').toString();

                    final cliente =
                        (data['cliente'] ?? 'Sin nombre').toString();

                    final barrio = (data['barrio'] ?? '').toString();

                    final direccion = (data['direccion'] ?? '').toString();

                    final requerimientos = (data['requerimientos'] is List)
                        ? List<String>.from(data['requerimientos'])
                        : <String>[];

                    return _ServicioEnVivoCard(
                      key: ValueKey(docs[index].id),
                      puedeSancionar: widget.puedeSancionar,
                      manualDocId: docs[index].id,
                      travelId: travelId,
                      cliente: cliente,
                      barrio: barrio,
                      direccion: direccion,
                      celular: (data['celular'] ?? '').toString(),
                      requerimientos: requerimientos,
                      metodoPago: (data['metodo_pago'] ?? '').toString().trim(),
                      createdAt: data['createdAt'],
                      statusManual: (data['status'] ?? 'pendiente').toString(),
                      onCambioEstado: _reproducirAlertaRadio,
                      onRelanzarServicio: widget.onRelanzarServicio,
                      onCancelarServicio: widget.onCancelarServicio,
                      onFinalizarServicio: widget.onFinalizarServicio,
                      onOcultarServicio: widget.onOcultarServicio,
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

// =====================================================
// 🚕 TARJETA INDIVIDUAL DEL SERVICIO EN VIVO
// =====================================================

class _ServicioEnVivoCard extends StatefulWidget {
  final String manualDocId;
  final String travelId;
  final String cliente;
  final String barrio;
  final String direccion;
  final String celular;
  final List<String> requerimientos;
  final String metodoPago;
  final dynamic createdAt;
  final String statusManual;
  final void Function(String estado) onCambioEstado;

  final Future<void> Function(
    String travelId,
    String cliente,
    String barrio,
    String direccion,
    String celular,
  ) onRelanzarServicio;

  final Future<void> Function(
    String travelId,
    String manualDocId,
  ) onCancelarServicio;
  final Future<void> Function(
    String travelId,
  ) onFinalizarServicio;

// 👁️ OCULTAR SERVICIO
  final Future<void> Function(
    String manualDocId,
  ) onOcultarServicio;

  final bool puedeSancionar;

  const _ServicioEnVivoCard({
    super.key,
    required this.puedeSancionar,
    required this.manualDocId,
    required this.travelId,
    required this.cliente,
    required this.barrio,
    required this.direccion,
    required this.celular,
    required this.requerimientos,
    required this.metodoPago,
    required this.createdAt,
    required this.statusManual,
    required this.onCambioEstado,
    required this.onRelanzarServicio,
    required this.onCancelarServicio,
    required this.onFinalizarServicio,
    required this.onOcultarServicio,
  });

  @override
  State<_ServicioEnVivoCard> createState() => _ServicioEnVivoCardState();
}

class _ServicioEnVivoCardState extends State<_ServicioEnVivoCard> {
  Stream<DocumentSnapshot>? _travelStream;

  String _idDriverNumeroViajes = '';
  Future<int?>? _numeroViajesFuture;

  String _vehiculoVipConsultado = '';
  Future<bool>? _vehiculoVipFuture;

  Future<bool> _consultarVehiculoVip(
      String idDriver,
      String placaVehiculo,
      ) async {
    try {
      final doc = await FirebaseFirestore.instance
          .collection('Drivers')
          .doc(idDriver)
          .collection('vehiculos')
          .doc(placaVehiculo)
          .get();

      return doc.data()?['vip'] == true;
    } catch (e) {
      debugPrint('[RADIO] Error consultando VIP: $e');
      return false;
    }
  }

  void _prepararVehiculoVip(
      String idDriver,
      String placaVehiculo,
      ) {
    final id = idDriver.trim();
    final placa = placaVehiculo
        .replaceAll('-', '')
        .trim()
        .toUpperCase();

    final clave = '$id/$placa';

    if (_vehiculoVipConsultado == clave) return;

    _vehiculoVipConsultado = clave;

    _vehiculoVipFuture = id.isEmpty || placa.isEmpty
        ? null
        : _consultarVehiculoVip(id, placa);
  }

  Future<int?> _consultarNumeroViajes(String idDriver) async {
    try {
      final doc = await FirebaseFirestore.instance
          .collection('Drivers')
          .doc(idDriver)
          .get();

      final numero = doc.data()?['30_Numero_viajes'];

      return numero is int ? numero : null;
    } catch (e) {
      debugPrint('[RADIO] Error consultando número de viajes: $e');
      return null;
    }
  }

  void _prepararNumeroViajes(String idDriver) {
    final id = idDriver.trim();

    if (_idDriverNumeroViajes == id) return;

    _idDriverNumeroViajes = id;

    _numeroViajesFuture = id.isEmpty ? null : _consultarNumeroViajes(id);
  }

  @override
  void initState() {
    super.initState();
    _crearTravelStream();
  }

  void _crearTravelStream() {
    if (widget.travelId.isEmpty) {
      _travelStream = null;
      return;
    }

    String? estadoAnterior;

    _travelStream = FirebaseFirestore.instance
        .collection('TravelInfo')
        .doc(widget.travelId)
        .snapshots()
        .map((snapshot) {
      if (!snapshot.exists || snapshot.metadata.isFromCache) {
        return snapshot;
      }

      final data = snapshot.data();
      final estadoActual = (data?['status'] ?? '').toString();

      if (estadoActual.isEmpty) {
        return snapshot;
      }

      final estadoPrevio = estadoAnterior;
      estadoAnterior = estadoActual;

      if (mounted && estadoPrevio != null && estadoPrevio != estadoActual) {
        debugPrint(
          '[RADIO AUDIO] Cambio: $estadoPrevio -> $estadoActual',
        );

        widget.onCambioEstado(estadoActual);
      }

      return snapshot;
    });
  }

  @override
  void didUpdateWidget(covariant _ServicioEnVivoCard oldWidget) {
    super.didUpdateWidget(oldWidget);

    // Solo cambiamos la suscripción si realmente cambió el viaje.
    if (oldWidget.travelId != widget.travelId) {
      _crearTravelStream();
    }
  }

  String _formatearTimestamp(dynamic timestamp) {
    if (timestamp != null && timestamp is Timestamp) {
      final dateTime = timestamp.toDate();

      final dia = dateTime.day.toString().padLeft(2, '0');

      final mes = dateTime.month.toString().padLeft(2, '0');

      final anio = dateTime.year;

      final hora = dateTime.hour.toString().padLeft(2, '0');

      final minuto = dateTime.minute.toString().padLeft(2, '0');

      return '$dia/$mes/$anio - $hora:$minuto';
    }

    return 'N/A';
  }

  Future<void> _mostrarDatosConductor({
    required String idDriver,
    required String placaVehiculo,
  }) async {
    if (idDriver.trim().isEmpty) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No se encontró el conductor asignado.'),
        ),
      );
      return;
    }

    try {
      final driverDoc = await FirebaseFirestore.instance
          .collection('Drivers')
          .doc(idDriver)
          .get();

      if (!mounted) return;

      if (!driverDoc.exists) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('No se encontraron los datos del conductor.'),
          ),
        );
        return;
      }

      final data = driverDoc.data() ?? {};

      data['id'] = driverDoc.id;
      final driver = Driver.fromJson(data);

      final nombres = (data['01_Nombres'] ?? '').toString().trim();

      final apellidos = (data['02_Apellidos'] ?? '').toString().trim();

      final celular = (data['07_Celular'] ?? '').toString().trim();
      final numeroViajes =
          (data['30_Numero_viajes'] ?? 'No registrado').toString();

      final imageUrl = (data['image'] ?? '').toString().trim();

      final nombreCompleto = '$nombres $apellidos'.trim();

      final nombreVisible =
          nombreCompleto.isEmpty ? 'Nombre no registrado' : nombreCompleto;

      final placaLimpia =
          placaVehiculo.replaceAll('-', '').trim().toUpperCase();

      final placaFormateada = placaLimpia.length == 6
          ? '${placaLimpia.substring(0, 3)}-${placaLimpia.substring(3)}'
          : placaLimpia;

      if (!mounted) return;

      await showDialog<void>(
        context: context,
        builder: (dialogContext) {
          final colores = Theme.of(dialogContext).colorScheme;

          void abrirPerfil() {
            if (!mounted) return;

            Navigator.of(dialogContext).pop();

            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => DriverDetailPage(
                  driver: driver,
                ),
              ),
            );
          }

          return AlertDialog(
            insetPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 24,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
            ),
            titlePadding: const EdgeInsets.fromLTRB(
              22,
              18,
              12,
              0,
            ),
            contentPadding: const EdgeInsets.fromLTRB(
              22,
              16,
              22,
              20,
            ),

            // ENCABEZADO
            title: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Datos del conductor',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Información del servicio de Radio',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.normal,
                          color: colores.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Cerrar',
                  onPressed: () {
                    Navigator.of(dialogContext).pop();
                  },
                  icon: const Icon(Icons.close),
                ),
              ],
            ),

            content: SizedBox(
              width: 390,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Divider(),

                    const SizedBox(height: 16),

                    // IDENTIFICACIÓN DEL CONDUCTOR
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Tooltip(
                          message: 'Ver perfil completo',
                          child: InkWell(
                            onTap: abrirPerfil,
                            borderRadius: BorderRadius.circular(42),
                            child: CircleAvatar(
                              radius: 40,
                              backgroundColor: Colors.grey.shade200,
                              child: imageUrl.isEmpty
                                  ? const Icon(
                                      Icons.person,
                                      size: 44,
                                      color: Colors.grey,
                                    )
                                  : ClipOval(
                                      child: Image.network(
                                        imageUrl,
                                        width: 80,
                                        height: 80,
                                        fit: BoxFit.cover,
                                        errorBuilder: (_, __, ___) {
                                          return const Icon(
                                            Icons.person,
                                            size: 44,
                                            color: Colors.grey,
                                          );
                                        },
                                      ),
                                    ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                nombreVisible,
                                style: const TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),

                              const SizedBox(height: 8),

                              // PLACA DEL VEHÍCULO
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFFDF64),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: const Color(0xFFB59B35),
                                  ),
                                ),
                                child: Text(
                                  placaFormateada.isEmpty
                                      ? 'Sin placa'
                                      : placaFormateada,
                                  style: const TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: 1,
                                    color: Colors.black,
                                  ),
                                ),
                              ),

                              const SizedBox(height: 6),

                              Text(
                                'Conductor del servicio',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: colores.onSurfaceVariant,
                                ),
                              ),

                              const SizedBox(height: 8),

                              Row(
                                children: [
                                  Icon(
                                    Icons.local_taxi_outlined,
                                    size: 17,
                                    color: Colors.green.shade600,
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      'Viajes realizados: $numeroViajes',
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        color: Colors.green.shade600,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 24),

                    // INFORMACIÓN DE CONTACTO
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: colores.outlineVariant,
                        ),
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Colors.green.shade50,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(
                              Icons.phone_outlined,
                              color: Colors.green.shade700,
                              size: 24,
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Celular / WhatsApp',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: colores.onSurfaceVariant,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                SelectableText(
                                  celular.isEmpty ? 'No registrado' : celular,
                                  style: const TextStyle(
                                    fontSize: 19,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 12),

                    // ACCESO AL PERFIL COMPLETO
                    Material(
                      color: colores.surface,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(
                          color: colores.outlineVariant,
                        ),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 6,
                        ),
                        leading: Icon(
                          Icons.badge_outlined,
                          color: colores.primary,
                          size: 28,
                        ),
                        title: const Text(
                          'Ver perfil completo',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        subtitle: const Text(
                          'Documentos, vehículos y disciplina',
                          style: TextStyle(fontSize: 12),
                        ),
                        trailing: const Icon(
                          Icons.chevron_right,
                        ),
                        onTap: abrirPerfil,
                      ),
                    ),

                    // GESTIÓN DISCIPLINARIA
                    if (widget.puedeSancionar) ...[
                      const SizedBox(height: 20),
                      const Divider(),
                      const SizedBox(height: 12),
                      Text(
                        'GESTIÓN DISCIPLINARIA',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.8,
                          color: colores.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Material(
                        color: Colors.red.shade50,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                          side: BorderSide(
                            color: Colors.red.shade200,
                          ),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: ListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          leading: Icon(
                            Icons.gavel,
                            color: Colors.red.shade700,
                            size: 28,
                          ),
                          title: Text(
                            'Aplicar sanción manual',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                              color: Colors.red.shade800,
                            ),
                          ),
                          subtitle: Text(
                            'Registrar una infracción del conductor',
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.red.shade700,
                            ),
                          ),
                          trailing: Icon(
                            Icons.chevron_right,
                            color: Colors.red.shade700,
                          ),
                          onTap: () async {
                            if (!mounted || !widget.puedeSancionar) {
                              return;
                            }

                            await FormularioSancionManual.mostrar(
                              dialogContext,
                              conductorId: driverDoc.id,
                              nombreConductor: nombreVisible,
                            );
                          },
                        ),
                      ),
                    ],

                    const SizedBox(height: 22),

                    // CERRAR VENTANA
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            vertical: 15,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        onPressed: () {
                          Navigator.of(dialogContext).pop();
                        },
                        child: const Text(
                          'Cerrar',
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Error cargando los datos del conductor: $e',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    // Si por alguna razón no existe travelId,
    // usamos solamente los datos de ManualServices.
    if (_travelStream == null) {
      return _construirTarjeta(
        statusReal: widget.statusManual,
        placaVehiculo: '',
        idDriver: '',
        minutosAlOrigen: null,
        acceptedAtTimestamp: null,
        driverWaitingAtTimestamp: null,
        horaInicioViajeTimestamp: null,
        finishedAtTimestamp: null,
        retrasoReportado: false,
        motivoRetraso: '',
        retrasoReportadoAtTimestamp: null,
      );
    }

    return StreamBuilder<DocumentSnapshot>(
      stream: _travelStream,
      builder: (context, travelSnapshot) {
        if (!travelSnapshot.hasData || !travelSnapshot.data!.exists) {
          return const SizedBox.shrink();
        }

        String statusReal = widget.statusManual;
        String placaVehiculo = '';
        String idDriver = '';
        bool soloVip = false;
        int? minutosAlOrigen;

// 🚨 Reporte de retraso del conductor
        bool retrasoReportado = false;
        String motivoRetraso = '';
        Timestamp? retrasoReportadoAtTimestamp;

        Timestamp? acceptedAtTimestamp;
        Timestamp? driverWaitingAtTimestamp;
        Timestamp? horaInicioViajeTimestamp;
        Timestamp? finishedAtTimestamp;

        if (travelSnapshot.data!.exists) {
          final travelData =
              travelSnapshot.data!.data() as Map<String, dynamic>?;

          if (travelData != null) {
            statusReal = (travelData['status'] ?? statusReal).toString();

            placaVehiculo = (travelData['placa'] ?? '').toString();

            // 👤 ID DEL CONDUCTOR QUE ACEPTÓ EL SERVICIO
            idDriver = (travelData['idDriver'] ?? '').toString();

            soloVip = travelData['soloVip'] == true;

            final minutosRaw = travelData['minutosAlOrigen'];

            if (minutosRaw is num) {
              minutosAlOrigen = minutosRaw.toInt();
            }

            acceptedAtTimestamp = travelData['acceptedAt'] as Timestamp?;

            // 🚪 FECHA Y HORA EN QUE EL CONDUCTOR REPORTÓ PUERTA
            driverWaitingAtTimestamp =
                travelData['driverWaitingAt'] as Timestamp?;

            horaInicioViajeTimestamp =
                travelData['horaInicioViaje'] as Timestamp?;

            finishedAtTimestamp = travelData['finishedAt'] as Timestamp?;

            // 🚨 Leer reporte de retraso desde TravelInfo
            retrasoReportado = travelData['retrasoReportado'] == true;
            motivoRetraso = (travelData['motivoRetraso'] ?? '').toString();

            retrasoReportadoAtTimestamp =
                travelData['retrasoReportadoAt'] is Timestamp
                    ? travelData['retrasoReportadoAt'] as Timestamp
                    : null;
          }
        }
        _prepararNumeroViajes(idDriver);

        _prepararVehiculoVip(idDriver, placaVehiculo);

        return _construirTarjeta(
          statusReal: statusReal,
          soloVip: soloVip,
          placaVehiculo: placaVehiculo,
          idDriver: idDriver,
          minutosAlOrigen: minutosAlOrigen,
          acceptedAtTimestamp: acceptedAtTimestamp,
          driverWaitingAtTimestamp: driverWaitingAtTimestamp,
          horaInicioViajeTimestamp: horaInicioViajeTimestamp,
          finishedAtTimestamp: finishedAtTimestamp,
          retrasoReportado: retrasoReportado,
          motivoRetraso: motivoRetraso,
          retrasoReportadoAtTimestamp: retrasoReportadoAtTimestamp,
        );
      },
    );
  }

  Widget _construirTarjeta({
    required String statusReal,
    bool soloVip = false,
    required String placaVehiculo,
    required String idDriver,
    required int? minutosAlOrigen,
    required Timestamp? acceptedAtTimestamp,
    required Timestamp? driverWaitingAtTimestamp,
    required Timestamp? horaInicioViajeTimestamp,
    required Timestamp? finishedAtTimestamp,
    required bool retrasoReportado,
    required String motivoRetraso,
    required Timestamp? retrasoReportadoAtTimestamp,
  }) {
    // SERVICIOS QUE NO DEBEN MOSTRARSE
    if (statusReal == 'finished' || statusReal == 'cancelled') {
      return const SizedBox.shrink();
    }

    String textoEstado = 'Pendiente';
    Color statusColor = Colors.orange.shade800;
    IconData iconoEstado = Icons.pending_outlined;

    switch (statusReal) {
      case 'created':
      case 'enviado':
        textoEstado = 'Sin asignar';
        statusColor = Colors.orange.shade800;
        iconoEstado = Icons.podcasts_rounded;
        break;

      case 'accepted':
        textoEstado = 'Aceptado';
        statusColor = Colors.blue.shade700;
        iconoEstado = Icons.directions_car_outlined;
        break;

      case 'driver_is_waiting':
        textoEstado = 'En la puerta';
        statusColor = Colors.purple.shade700;
        iconoEstado = Icons.location_on_outlined;
        break;

      case 'started':
        textoEstado = 'En viaje';
        statusColor = Colors.green.shade700;
        iconoEstado = Icons.navigation_outlined;
        break;

      case 'cancelByDriverAfterAccepted':
        textoEstado = 'Cancelado por conductor';
        statusColor = Colors.red.shade700;
        iconoEstado = Icons.cancel_outlined;
        break;

      case 'cancelTimeIsOver':
        textoEstado = 'Cancelado por tiempo de espera';
        statusColor = Colors.red.shade700;
        iconoEstado = Icons.timer_off_outlined;
        break;

      default:
        textoEstado = statusReal.toUpperCase();
        statusColor = Colors.blueGrey;
    }

    final bool cancelado = statusReal == 'cancelByDriverAfterAccepted' ||
        statusReal == 'cancelTimeIsOver';

    final bool mostrarTiempo = minutosAlOrigen != null &&
        !cancelado &&
        statusReal != 'created' &&
        statusReal != 'enviado' &&
        statusReal != 'started';

    final bool puedeRelanzar =
        (statusReal == 'created' || cancelado) && widget.travelId.isNotEmpty;

    final bool puedeOcultar = cancelado && widget.manualDocId.isNotEmpty;

    final bool puedeCancelar = statusReal != 'started' && !cancelado;

    final bool puedeFinalizar =
        statusReal == 'started' && widget.travelId.isNotEmpty;

    final String placaFormateada = placaVehiculo.length >= 6
        ? '${placaVehiculo.substring(0, 3)}-${placaVehiculo.substring(3)}'
        : placaVehiculo;

    // COMPONENTE LOCAL: INFORMACIÓN DE SEGUIMIENTO
    Widget datoTiempo(
      String titulo,
      dynamic timestamp,
      IconData icono,
    ) {
      return Row(
        children: [
          Icon(
            icono,
            size: 15,
            color: Colors.blueGrey.shade500,
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              titulo,
              style: TextStyle(
                fontSize: 12,
                color: Colors.grey.shade700,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              _formatearTimestamp(timestamp),
              textAlign: TextAlign.end,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      );
    }

    // COMPONENTE LOCAL: BOTONES DE ACCIÓN
    Widget botonAccion({
      required String titulo,
      required IconData icono,
      required Color color,
      required VoidCallback onPressed,
    }) {
      return OutlinedButton.icon(
        onPressed: onPressed,
        icon: Icon(icono, size: 17),
        label: Text(titulo),
        style: OutlinedButton.styleFrom(
          foregroundColor: color,
          backgroundColor: color.withOpacity(0.05),
          side: BorderSide(
            color: color.withOpacity(0.30),
          ),
          minimumSize: const Size(0, 40),
          padding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 10,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
          ),
          textStyle: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      );
    }

    // CONFIRMACIONES EXISTENTES
    Future<void> confirmarAccion({
      required String titulo,
      required String mensaje,
      required String textoConfirmacion,
      required Color color,
      required VoidCallback accion,
    }) async {
      final confirmado = await showDialog<bool>(
        context: context,
        builder: (dialogCtx) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: Text(titulo),
          content: Text(mensaje),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogCtx, false),
              child: const Text('No'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: color,
                foregroundColor: Colors.white,
              ),
              onPressed: () => Navigator.pop(dialogCtx, true),
              child: Text(textoConfirmacion),
            ),
          ],
        ),
      );

      if (!mounted) return;

      if (confirmado == true) {
        accion();
      }
    }

    return Card(
      color: Colors.white,
      surfaceTintColor: Colors.white,
      elevation: 0,
      clipBehavior: Clip.antiAlias,
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(
          color: soloVip
              ? const Color(0xFFD4AF37)
              : statusColor.withOpacity(0.35),
          width: soloVip ? 2.0 : 1.0,
        ),
      ),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // INDICADOR LATERAL DE ESTADO
            Container(
              width: 4,
              color: statusColor,
            ),

            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  12,
                  0,
                  12,
                  9,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // CLIENTE Y ESTADO
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 9),
                          child: Icon(
                            iconoEstado,
                            color: statusColor,
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.only(top: 9),
                            child: Text(
                              widget.cliente,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Align(
                            alignment: Alignment.topRight,
                            child: Transform.translate(
                              offset: const Offset(12, 0),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: statusColor.withOpacity(0.12),
                                  borderRadius: const BorderRadius.only(
                                    topRight: Radius.circular(10),
                                    bottomLeft: Radius.circular(10),
                                  ),
                                ),
                                child: Text(
                                  textoEstado,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: statusColor,
                                    fontSize: 20,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 4),

                    // BARRIO Y DIRECCIÓN
                    Text(
                      widget.barrio.trim().toLowerCase() ==
                              widget.direccion.trim().toLowerCase()
                          ? widget.barrio
                          : '${widget.barrio} · ${widget.direccion}',
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.grey.shade700,
                      ),
                    ),

                    // REQUERIMIENTOS
                    if (widget.requerimientos.isNotEmpty) ...[
                      const SizedBox(height: 5),
                      Wrap(
                        spacing: 5,
                        runSpacing: 4,
                        children: widget.requerimientos.map((r) {
                          return Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.orange.shade50,
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: Text(
                              r,
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                                color: Colors.orange.shade900,
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ],

                    const SizedBox(height: 6),

                    // PLACA, TIEMPO Y ACCIONES
                    Wrap(
                      spacing: 8,
                      runSpacing: 5,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        // PLACA
                        if (placaVehiculo.isNotEmpty)
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (idDriver.trim().isNotEmpty)
                                FutureBuilder<bool>(
                                  key: ValueKey(_vehiculoVipConsultado),
                                  future: _vehiculoVipFuture,
                                  builder: (context, snapshot) {
                                    if (snapshot.connectionState != ConnectionState.done ||
                                        snapshot.data != true) {
                                      return const SizedBox.shrink();
                                    }

                                    return Padding(
                                      padding: const EdgeInsets.only(right: 5),
                                      child: Image.asset(
                                        'assets/insignia_vip.png',
                                        width: 45,
                                        height: 38,
                                        fit: BoxFit.contain,
                                      ),
                                    );
                                  },
                                ),
                              // NÚMERO DE VIAJES
                              if (idDriver.trim().isNotEmpty)
                                FutureBuilder<int?>(
                                  key: ValueKey(idDriver),
                                  future: _numeroViajesFuture,
                                  builder: (context, snapshot) {
                                    if (snapshot.connectionState !=
                                            ConnectionState.done ||
                                        !snapshot.hasData) {
                                      return const SizedBox.shrink();
                                    }

                                    return Container(
                                      margin: const EdgeInsets.only(right: 5),
                                      constraints: const BoxConstraints(
                                        minWidth: 26,
                                        minHeight: 26,
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 4,
                                      ),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF333333),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      alignment: Alignment.center,
                                      child: Text(
                                        '${snapshot.data}',
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 12,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    );
                                  },
                                ),

                              // PLACA DEL VEHÍCULO
                              Tooltip(
                                message: 'Ver datos del conductor',
                                child: Material(
                                  color: const Color(0xFFFFDF64),
                                  borderRadius: BorderRadius.circular(5),
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(5),
                                    onTap: () {
                                      _mostrarDatosConductor(
                                        idDriver: idDriver,
                                        placaVehiculo: placaVehiculo,
                                      );
                                    },
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 5,
                                      ),
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(5),
                                        border: Border.all(
                                          color: const Color(0xFFB59B35),
                                        ),
                                      ),
                                      child: Text(
                                        placaFormateada,
                                        style: const TextStyle(
                                          fontSize: 17,
                                          fontWeight: FontWeight.w900,
                                          letterSpacing: 1,
                                          color: Colors.black,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        // TIEMPO REPORTADO
                        if (mostrarTiempo)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.blue.shade50,
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: Colors.blue.shade300,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.schedule,
                                  size: 23,
                                  color: Colors.blue.shade800,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  '$minutosAlOrigen min',
                                  style: TextStyle(
                                    fontSize: 23,
                                    fontWeight: FontWeight.w900,
                                    color: Colors.blue.shade900,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        // FORMA DE PAGO
                        _metodoPagoRadio(),
                        // RELANZAR
                        if (puedeRelanzar)
                          Tooltip(
                            message: 'Relanzar servicio',
                            child: IconButton(
                              visualDensity: VisualDensity.compact,
                              iconSize: 21,
                              color: Colors.orange.shade800,
                              icon: const Icon(
                                Icons.refresh_rounded,
                              ),
                              onPressed: () {
                                widget.onRelanzarServicio(
                                  widget.travelId,
                                  widget.cliente,
                                  widget.barrio,
                                  widget.direccion,
                                  widget.celular,
                                );
                              },
                            ),
                          ),

                        // OCULTAR
                        if (puedeOcultar)
                          Tooltip(
                            message: 'Ocultar servicio',
                            child: IconButton(
                              visualDensity: VisualDensity.compact,
                              iconSize: 20,
                              color: Colors.blueGrey.shade700,
                              icon: const Icon(
                                Icons.visibility_off_outlined,
                              ),
                              onPressed: () {
                                confirmarAccion(
                                  titulo: 'Ocultar servicio',
                                  mensaje:
                                      '¿Desea ocultar de la lista el servicio de "${widget.cliente}"?',
                                  textoConfirmacion: 'Sí, ocultar',
                                  color: Colors.blueGrey,
                                  accion: () {
                                    widget.onOcultarServicio(
                                      widget.manualDocId,
                                    );
                                  },
                                );
                              },
                            ),
                          ),
                        // FINALIZAR SERVICIO
                        if (puedeFinalizar)
                          Tooltip(
                            message: 'Finalizar servicio',
                            child: FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: Colors.green.shade700,
                                foregroundColor: Colors.white,
                                minimumSize: const Size(0, 32),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                ),
                                visualDensity: VisualDensity.compact,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(6),
                                ),
                              ),
                              icon: const Icon(
                                Icons.check_circle_outline,
                                size: 16,
                              ),
                              label: const Text(
                                'Finalizar',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              onPressed: () {
                                confirmarAccion(
                                  titulo: 'Finalizar servicio',
                                  mensaje:
                                      '¿Confirma que el servicio de "${widget.cliente}" '
                                      'ha terminado?\n\n'
                                      'Se registrará el historial del viaje.',
                                  textoConfirmacion: 'Sí, finalizar',
                                  color: Colors.green.shade700,
                                  accion: () {
                                    widget.onFinalizarServicio(
                                      widget.travelId,
                                    );
                                  },
                                );
                              },
                            ),
                          ),

                        // CANCELAR
                        if (puedeCancelar)
                          Tooltip(
                            message: 'Cancelar servicio',
                            child: IconButton(
                              visualDensity: VisualDensity.compact,
                              iconSize: 21,
                              color: Colors.red.shade700,
                              icon: const Icon(
                                Icons.cancel_outlined,
                              ),
                              onPressed: () {
                                confirmarAccion(
                                  titulo: 'Cancelar solicitud',
                                  mensaje:
                                      '¿Desea cancelar y remover la tarjeta de "${widget.cliente}"?',
                                  textoConfirmacion: 'Sí, cancelar',
                                  color: Colors.red.shade700,
                                  accion: () {
                                    widget.onCancelarServicio(
                                      widget.travelId,
                                      widget.manualDocId,
                                    );
                                  },
                                );
                              },
                            ),
                          ),
                      ],
                    ),

                    // ALERTA COMPACTA DE RETRASO
                    if (retrasoReportado) ...[
                      const SizedBox(height: 5),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(7),
                        decoration: BoxDecoration(
                          color: Colors.orange.shade50,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: Colors.orange.shade300,
                          ),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              Icons.warning_amber_rounded,
                              color: Colors.orange.shade900,
                              size: 18,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                'Retraso: '
                                '${motivoRetraso.isNotEmpty ? motivoRetraso : "Motivo no especificado"}'
                                '${retrasoReportadoAtTimestamp != null ? " · ${_formatearTimestamp(retrasoReportadoAtTimestamp)}" : ""}',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.orange.shade900,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],

                    const SizedBox(height: 5),

                    // SEGUIMIENTO EN UNA SOLA FRANJA
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF5F6F8),
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: Wrap(
                        spacing: 14,
                        runSpacing: 5,
                        children: [
                          _horaCompactaRadio(
                            'Solicitud',
                            widget.createdAt,
                          ),
                          if (acceptedAtTimestamp != null)
                            _horaCompactaRadio(
                              'Aceptó',
                              acceptedAtTimestamp,
                            ),
                          if (driverWaitingAtTimestamp != null)
                            _horaCompactaRadio(
                              'Puerta',
                              driverWaitingAtTimestamp,
                            ),
                          if (horaInicioViajeTimestamp != null)
                            _horaCompactaRadio(
                              'Inicio',
                              horaInicioViajeTimestamp,
                            ),
                          if (finishedAtTimestamp != null)
                            _horaCompactaRadio(
                              'Finalizó',
                              finishedAtTimestamp,
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _metodoPagoRadio() {
    final String metodo = widget.metodoPago.trim();

    Color color = Colors.blueGrey.shade700;
    IconData icono = Icons.payments_outlined;

    switch (metodo.toLowerCase()) {
      case 'efectivo':
        color = Colors.green.shade700;
        icono = Icons.payments_outlined;
        break;

      case 'nequi':
        color = Colors.purple.shade700;
        icono = Icons.phone_android_rounded;
        break;

      case 'daviplata':
        color = Colors.red.shade700;
        icono = Icons.account_balance_wallet_outlined;
        break;

      case 'llave':
        color = Colors.blue.shade700;
        icono = Icons.key_rounded;
        break;
    }

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 9,
        vertical: 6,
      ),
      decoration: BoxDecoration(
        color: color.withOpacity(0.08),
        borderRadius: BorderRadius.circular(5),
        border: Border.all(
          color: color.withOpacity(0.20),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icono,
            size: 16,
            color: color,
          ),
          const SizedBox(width: 5),
          Text(
            metodo.isEmpty ? 'No registrado' : metodo,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Widget _horaCompactaRadio(
    String titulo,
    dynamic timestamp,
  ) {
    final fechaCompleta = _formatearTimestamp(timestamp);

    final coincidencia = RegExp(
      r'\b\d{1,2}:\d{2}\b',
    ).firstMatch(fechaCompleta);

    final hora = coincidencia?.group(0) ?? fechaCompleta;

    return Tooltip(
      message: '$titulo: $fechaCompleta',
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: '$titulo ',
              style: TextStyle(
                fontSize: 11,
                color: Colors.grey.shade600,
              ),
            ),
            TextSpan(
              text: hora,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color: Colors.blueGrey.shade800,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
