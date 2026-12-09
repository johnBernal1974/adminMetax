import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:csv/csv.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../common/main_layout.dart';
import '../../models/conductor_model.dart';
import '../../models/operador_model.dart';
import '../../providers/driver_provider.dart';
import '../../providers/operador_provider.dart';
import '../../src/color.dart';
import '../DriverDetailPage/driver_detail_page.dart';
import 'package:intl/intl.dart';
import 'dart:html' as html;
import 'dart:convert';

import '../elites/elite_group_page.dart';

class ConductoresPage extends StatefulWidget {
  ConductoresPage({Key? key}) : super(key: key);

  @override
  _ConductoresPageState createState() => _ConductoresPageState();
}

class _ConductoresPageState extends State<ConductoresPage> {
  TextEditingController searchController = TextEditingController();
  String searchQuery = "";
  int totalDrivers = 0;
  Operador? operador;
  Driver? driver;
  Map<String, String> driversEstadoVehiculo = {};

  bool mostrarSoloActivosBloqueados = false;

  // Almacenamiento local aislado para Activos
  List<Driver> listaConductoresActivosLocal = [];
  bool cargandoActivosLocal = false;
  Timer? _debounce;
  int _initialTabIndex = 0; // Pestaña por defecto: Registrados (0)

  Map<String, String> placasPorConductor = {};

  List<Map<String, dynamic>> vehiculosPendientes = [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // 1. Carga los pendientes en el Provider de MetaX
      Provider.of<DriverProvider>(context, listen: false).fetchPendientesServidor();
      // 2. Ejecuta las consultas locales de soporte
      cargarErroresVehiculos();
      _cargarActivosDeFormaAislada();
    });
  }

  // 🔒 Validación de roles con permiso para ver módulos/columnas Élite
  bool _tienePermisoElite() {
    try {
      final operadorProvider = Provider.of<OperadorProvider>(context, listen: false);
      if (!operadorProvider.activoActual) return false;

      final String rol = (operadorProvider.rolActual ?? "").trim().toLowerCase();
      final rolesPermitidos = ["master", "operadorfull", "contador"];

      return rolesPermitidos.contains(rol);
    } catch (e) {
      print("Error verificando permisos de operador: $e");
      return false;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    final args = ModalRoute.of(context)?.settings.arguments as Map<String, dynamic>?;

    if (args != null && args['tab'] == 'elites' && _tienePermisoElite()) {
      setState(() {
        _initialTabIndex = 5; // Pestaña ⭐ Elites (índice 5 si tiene permiso)
      });
    }
  }

  // Consulta única al iniciar la página para evitar retrasos al cambiar de pestaña
  Future<void> _cargarActivosDeFormaAislada() async {
    if (!mounted) return;
    setState(() {
      cargandoActivosLocal = true;
    });

    try {
      final snapshotActivos = await FirebaseFirestore.instance
          .collection("Drivers")
          .where("Verificacion_Status", isEqualTo: "activado")
          .get();

      print("🟢 Conductores activados encontrados en Firestore: ${snapshotActivos.docs.length}");

      List<Driver> temporales = snapshotActivos.docs.map((doc) {
        final data = doc.data();
        data["id"] = doc.id;
        return Driver.fromJson(data);
      }).toList();

      if (mounted) {
        setState(() {
          listaConductoresActivosLocal = temporales;
          cargandoActivosLocal = false;
        });
      }
    } catch (e) {
      print("❌ Error obteniendo activos: $e");
      if (mounted) {
        setState(() {
          cargandoActivosLocal = false;
        });
      }
    }
  }

  int getPrioridad(Driver driver) {
    if (driver.the38EstaBloqueado == true) return 0;
    if (tieneCorregida(driver)) return 1;
    final estado = (driver.verificacionStatus ?? "").toLowerCase().trim();
    if (estado == "registrado") return 2;
    if (tieneRechazada(driver)) return 3;
    if (estado == "procesando") return 4;
    return 5;
  }

  bool tienePendiente(Driver driver) {
    return (driver.the29FotoPerfil ?? "") == "corregida" ||
        (driver.the29FotoPerfil ?? "") == "rechazada" ||
        (driver.the25CedulaDelanteraFoto ?? "") == "corregida" ||
        (driver.the25CedulaDelanteraFoto ?? "") == "rechazada" ||
        (driver.the26CedulaTraseraFoto ?? "") == "corregida" ||
        (driver.the26CedulaTraseraFoto ?? "") == "rechazada";
  }

  bool tieneCorregida(Driver driver) {
    return (driver.the29FotoPerfil ?? "") == "corregida" ||
        (driver.the25CedulaDelanteraFoto ?? "") == "corregida" ||
        (driver.the26CedulaTraseraFoto ?? "") == "corregida";
  }

  bool tieneRechazada(Driver driver) {
    return (driver.the29FotoPerfil ?? "") == "rechazada" ||
        (driver.the25CedulaDelanteraFoto ?? "") == "rechazada" ||
        (driver.the26CedulaTraseraFoto ?? "") == "rechazada";
  }



  Future<void> cargarErroresVehiculos() async {
    try {
      final snapshot = await FirebaseFirestore.instance
          .collectionGroup("vehiculos")
          .get();

      final Map<String, String> mapa = {};
      final Map<String, String> placas = {};
      final List<Map<String, dynamic>> pendientes = [];

      for (final doc in snapshot.docs) {
        final data = doc.data();
        final driverId = doc.reference.parent.parent?.id;

        if (driverId == null) continue;

        final placa = (data["18_Placa"] ?? doc.id)
            .toString()
            .trim()
            .toUpperCase();

        if (placa.isNotEmpty) {
          placas[driverId] = [
            if (placas[driverId] != null) placas[driverId]!,
            placa,
          ].join(" ");
        }

        final errores = data["errores"] is Map
            ? Map<String, dynamic>.from(data["errores"])
            : <String, dynamic>{};

        // Mantener detección actual de documentos corregidos.
        String estado = "";

        if (data["27_Tarjeta_Propiedad_Delantera_foto"] ==
            "corregida" ||
            data["28_Tarjeta_Propiedad_Trasera_foto"] ==
                "corregida") {
          estado = "corregida";
        } else if (data["27_Tarjeta_Propiedad_Delantera_foto"] ==
            "rechazada" ||
            data["28_Tarjeta_Propiedad_Trasera_foto"] ==
                "rechazada") {
          estado = "rechazada";
        }

        if (estado.isNotEmpty) {
          mapa[driverId] = estado;
        }

        // Detectar vehículos pendientes.
        final estadoDocumentos = (
            data["estado_documentos"] ??
                errores["estado_documentos"] ??
                ""
        ).toString().trim().toLowerCase();

        if (estadoDocumentos == "procesando") {
          final conductorDoc = await FirebaseFirestore.instance
              .collection("Drivers")
              .doc(driverId)
              .get();

          if (!conductorDoc.exists) continue;

          final conductorData = conductorDoc.data()!;

          final estadoConductor =
          (conductorData["Verificacion_Status"] ?? "")
              .toString()
              .trim()
              .toLowerCase();

          // Solo conductores que ya están activados.
          if (estadoConductor != "activado") continue;

          final fecha = data["fechaRegistro"] ??
              errores["fechaRegistro"];

          pendientes.add({
            "driverId": driverId,
            "placa": placa,
            "estado": estadoDocumentos,
            "fechaRegistro": fecha,
          });
        }
      }

      // Ordenar por fecha más reciente.
      DateTime obtenerFecha(dynamic valor) {
        if (valor is Timestamp) return valor.toDate();
        if (valor is DateTime) return valor;
        return DateTime.fromMillisecondsSinceEpoch(0);
      }

      pendientes.sort((a, b) {
        return obtenerFecha(b["fechaRegistro"])
            .compareTo(obtenerFecha(a["fechaRegistro"]));
      });

      if (!mounted) return;

      setState(() {
        driversEstadoVehiculo = mapa;
        placasPorConductor = placas;
        vehiculosPendientes = pendientes;
      });

      print(
        "🚕 Vehículos pendientes encontrados: "
            "${pendientes.length}",
      );
    } catch (e) {
      print("❌ Error cargando vehículos: $e");
    }
  }



  List ordenarConductores(List lista) {
    lista.sort((a, b) {
      final fechaA = a.the10FechaRegistroTimestamp;
      final fechaB = b.the10FechaRegistroTimestamp;

      if (fechaA == null && fechaB == null) return 0;
      if (fechaA == null) return 1;
      if (fechaB == null) return -1;

      return fechaB.compareTo(fechaA);
    });
    return lista;
  }

  Color getStatusColor(dynamic driver) {
    final estadoVehiculo = driversEstadoVehiculo[driver.id];

    if (driver.the38EstaBloqueado == true) return Colors.red;
    if (tieneCorregida(driver) || estadoVehiculo == "corregida") return Colors.purple;
    if (tieneRechazada(driver) || estadoVehiculo == "rechazada") return Colors.orange;

    switch (driver?.verificacionStatus) {
      case "registrado": return Colors.blueGrey;
      case "procesando": return Colors.blueAccent;
      case "activado": return Colors.green;
      case "bloqueado": return Colors.red.shade900;
      default: return Colors.grey;
    }
  }


  bool _coincideBusqueda(Driver d, String q) {
    if (q.isEmpty) return true;

    final texto = q.toLowerCase().trim();

    final nombres = (d.the01Nombres ?? "").toLowerCase();
    final apellidos = (d.the02Apellidos ?? "").toLowerCase();
    final documento = (d.the03NumeroDocumento ?? "").toLowerCase();
    final celular = (d.the07Celular ?? "").toLowerCase();

    // Placas recuperadas de la colección vehiculos
    final placas = (placasPorConductor[d.id] ?? "").toLowerCase();

    return nombres.contains(texto) ||
        apellidos.contains(texto) ||
        "$nombres $apellidos".contains(texto) ||
        documento.contains(texto) ||
        celular.contains(texto) ||
        placas.contains(texto);
  }



  @override
  Widget build(BuildContext context) {
    final driverProvider = Provider.of<DriverProvider>(context);
    final todosLosConductores = driverProvider.drivers;
    final bool puedeVerElite = _tienePermisoElite();

    // 1. LÓGICA DE BÚSQUEDA
    final q = searchQuery.toLowerCase();


    List filteredConductores = todosLosConductores
        .where((d) => _coincideBusqueda(d, q))
        .toList();


    // 2. CATEGORÍAS
    final registrados = ordenarConductores(
      filteredConductores.where((d) {
        final estado =
        (d.verificacionStatus ?? "").toLowerCase().trim();

        return estado == "registrado" &&
            !tieneCorregida(d) &&
            !tieneRechazada(d);
      }).toList(),
    );

    final corregidos = ordenarConductores(
      filteredConductores.where((d) {
        final estado =
        (d.verificacionStatus ?? "").toLowerCase().trim();
        final estadoVehiculo = driversEstadoVehiculo[d.id];

        if (estado == "bloqueado" ||
            d.the38EstaBloqueado == true) {
          return false;
        }

        return tieneCorregida(d) ||
            estadoVehiculo == "corregida";
      }).toList(),
    );

    final rechazados = ordenarConductores(
      filteredConductores.where((d) {
        final estado =
        (d.verificacionStatus ?? "").toLowerCase().trim();

        if (estado == "bloqueado" ||
            d.the38EstaBloqueado == true) {
          return false;
        }

        return tieneRechazada(d) && !tieneCorregida(d);
      }).toList(),
    );

    final procesando = ordenarConductores(
      filteredConductores.where((d) {
        final estado =
        (d.verificacionStatus ?? "").toLowerCase().trim();
        final estadoVehiculo = driversEstadoVehiculo[d.id];

        if (estado == "bloqueado" ||
            d.the38EstaBloqueado == true) {
          return false;
        }

        if (tieneCorregida(d) ||
            estadoVehiculo == "corregida") {
          return false;
        }

        return estado == "procesando" &&
            !tieneRechazada(d);
      }).toList(),
    );


    final activados = ordenarConductores(
      listaConductoresActivosLocal.where((d) {
        if (d.the38EstaBloqueado == true) return false;

        return _coincideBusqueda(d, q);
      }).toList(),
    );



    final elites = ordenarConductores(
      listaConductoresActivosLocal.where((d) {
        if (d.the38EstaBloqueado == true) return false;
        if (d.isElite != true) return false;

        return _coincideBusqueda(d, q);
      }).toList(),
    );



    final bloqueados = ordenarConductores([
      ...filteredConductores,
      ...listaConductoresActivosLocal.where(
            (d) => _coincideBusqueda(d, q),
      ),
    ].where((d) {

      final estado =
      (d.verificacionStatus ?? "").toLowerCase().trim();

      return estado == "bloqueado" ||
          d.the38EstaBloqueado == true;
    }).toList().toSet().toList());

    totalDrivers = filteredConductores.length + activados.length;

    // PESTAÑAS SEGÚN PERMISOS
    final int cantidadTabs = puedeVerElite ? 7 : 6;

    final int initialTabValida =
    _initialTabIndex < cantidadTabs ? _initialTabIndex : 0;

    return MainLayout(
      pageTitle: 'Conductores',
      content: DefaultTabController(
        length: cantidadTabs,
        initialIndex: initialTabValida,
        child: Column(
          children: [
            SizedBox(
              height: MediaQuery.of(context).padding.top,
            ),

            // BUSCADOR Y BOTONES RESPONSIVOS
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: 14.0,
                vertical: 10.0,
              ),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final bool esMovil = constraints.maxWidth < 700;

                  // MÓVIL: buscador arriba, botones debajo.
                  if (esMovil) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(
                          width: double.infinity,
                          child: _buildSearchField(),
                        ),

                        const SizedBox(height: 12),

                        Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          crossAxisAlignment:
                          WrapCrossAlignment.center,
                          children: [
                            _buildBotonSegmentado(
                              context: context,
                              titulo: 'Activos Vencidos',
                              conductores:
                              listaConductoresActivosLocal,
                              color: Colors.red,
                              icono: Icons.gpp_maybe_rounded,
                            ),

                            _buildBotonSegmentado(
                              context: context,
                              titulo: 'Pendientes Vencidos',
                              conductores: filteredConductores,
                              color: Colors.orange,
                              icono: Icons.folder_zip_outlined,
                            ),

                            _buildBotonVehiculosPendientes(),
                            _buildBotonControlVersiones(),

                            const SizedBox(width: 4),

                            IconButton(
                              icon: const Icon(
                                Icons.refresh,
                                size: 26,
                              ),
                              color: Theme.of(context).primaryColor,
                              onPressed: () async {
                                driverProvider.limpiarCache();
                                driverProvider
                                    .fetchPendientesServidor();

                                await _cargarActivosDeFormaAislada();
                                await cargarErroresVehiculos();
                              },
                            ),
                          ],
                        ),
                      ],
                    );
                  }

                  // COMPUTADOR: distribución horizontal.
                  return Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      _buildSearchField(),

                      _buildBotonSegmentado(
                        context: context,
                        titulo: 'Activos Vencidos',
                        conductores: listaConductoresActivosLocal,
                        color: Colors.red,
                        icono: Icons.gpp_maybe_rounded,
                      ),

                      _buildBotonSegmentado(
                        context: context,
                        titulo: 'Pendientes Vencidos',
                        conductores: filteredConductores,
                        color: Colors.orange,
                        icono: Icons.folder_zip_outlined,
                      ),
                      _buildBotonVehiculosPendientes(),
                      _buildBotonControlVersiones(),

                      const SizedBox(width: 4),

                      IconButton(
                        icon: const Icon(
                          Icons.refresh,
                          size: 26,
                        ),
                        color: Theme.of(context).primaryColor,
                        onPressed: () async {
                          driverProvider.limpiarCache();
                          driverProvider.fetchPendientesServidor();

                          await _cargarActivosDeFormaAislada();
                          await cargarErroresVehiculos();
                        },
                      ),
                    ],
                  );
                },
              ),
            ),

            // BARRA DE PESTAÑAS
            Container(
              color: Colors.white,
              width: double.infinity,
              child: TabBar(
                isScrollable: true,
                labelColor: Theme.of(context).primaryColor,
                unselectedLabelColor: Colors.grey,
                indicatorColor: Theme.of(context).primaryColor,
                tabs: [
                  Tab(
                    text: "🆕 Registrados (${registrados.length})",
                  ),
                  Tab(
                    text: "🛠️ Corregidos (${corregidos.length})",
                  ),
                  Tab(
                    text: "⏳ Procesando (${procesando.length})",
                  ),
                  Tab(
                    text: "🚫 Rechazados (${rechazados.length})",
                  ),
                  Tab(
                    text: "🟢 Activos (${activados.length})",
                  ),
                  if (puedeVerElite)
                    Tab(
                      text: "⭐ Elites (${elites.length}/60)",
                    ),
                  Tab(
                    text: "🔴 Bloqueados (${bloqueados.length})",
                  ),
                ],
              ),
            ),

            const SizedBox(height: 12),

            // CONTENIDO DE LAS PESTAÑAS
            Expanded(
              child: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(30),
                ),
                margin: const EdgeInsets.all(7),
                child: TabBarView(
                  children: [
                    _buildTabContent(
                      registrados,
                      false,
                      puedeVerElite,
                    ),

                    _buildTabContent(
                      corregidos,
                      false,
                      puedeVerElite,
                    ),

                    _buildTabContent(
                      procesando,
                      false,
                      puedeVerElite,
                    ),

                    _buildTabContent(
                      rechazados,
                      false,
                      puedeVerElite,
                    ),

                    _buildTabContent(
                      activados,
                      cargandoActivosLocal,
                      puedeVerElite,
                    ),

                    if (puedeVerElite)
                      EliteGroupTab(
                        conductoresElite: elites.cast<Driver>(),
                        onRefresh: () async {
                          await _cargarActivosDeFormaAislada();
                        },
                      ),

                    _buildTabContent(
                      bloqueados,
                      false,
                      puedeVerElite,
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


  Widget _buildBotonControlVersiones() {
    return ElevatedButton.icon(
      style: ElevatedButton.styleFrom(
        backgroundColor: Colors.green.shade50,
        elevation: 0,
        side: BorderSide(
          color: Colors.green.shade200,
          width: 1.5,
        ),
        padding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 12,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
      ),
      icon: Icon(
        Icons.system_update,
        color: Colors.green.shade700,
        size: 20,
      ),
      label: Text(
        'Control de versiones',
        style: TextStyle(
          color: Colors.green.shade700,
          fontWeight: FontWeight.w800,
          fontSize: 13,
        ),
      ),
      onPressed: cargandoActivosLocal
          ? null
          : _mostrarPanelControlVersiones,
    );
  }

  Future<void> _mostrarPanelControlVersiones() async {
    late final int _compilacionVigente;
    late final String _versionVigente;

    try {
      final documento = await FirebaseFirestore.instance
          .collection('Prices')
          .doc('version_conductor')
          .get(const GetOptions(source: Source.server))
          .timeout(const Duration(seconds: 8));

      final datos = documento.data();

      final compilacion = datos?['compilacion'];
      final version = datos?['version'];

      if (compilacion is! int ||
          compilacion <= 0 ||
          version is! String ||
          version.trim().isEmpty) {
        throw StateError(
          'Configuración de versión inválida',
        );
      }

      _compilacionVigente = compilacion;
      _versionVigente = version.trim();

    } catch (e) {
      debugPrint('Error consultando versión vigente: $e');

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'No fue posible consultar la versión vigente.',
          ),
        ),
      );

      return;
    }

    if (!mounted) return;
    final conductores = listaConductoresActivosLocal
        .where((d) => d.the38EstaBloqueado != true)
        .toList();

    final actualizados = conductores.where((d) {
      final build = d.appBuildNumber;
      return build != null &&
          build >= _compilacionVigente;
    }).toList();

    final desactualizados = conductores.where((d) {
      final build = d.appBuildNumber;
      return build != null &&
          build > 0 &&
          build < _compilacionVigente;
    }).toList();

    final sinRegistro = conductores.where((d) {
      final build = d.appBuildNumber;
      return build == null || build <= 0;
    }).toList();

    final total = conductores.length;

    final avance = total == 0
        ? 0.0
        : actualizados.length / total;

    String filtro = 'actualizados';

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        final ancho = MediaQuery.of(sheetContext).size.width;

        return StatefulBuilder(
          builder: (context, setPanelState) {
            final List<Driver> listado;

            switch (filtro) {
              case 'desactualizados':
                listado = desactualizados;
                break;
              case 'sinRegistro':
                listado = sinRegistro;
                break;
              default:
                listado = actualizados;
            }

            listado.sort((a, b) {
              final nombreA =
                  '${a.the01Nombres ?? ''} '
                  '${a.the02Apellidos ?? ''}';

              final nombreB =
                  '${b.the01Nombres ?? ''} '
                  '${b.the02Apellidos ?? ''}';

              return nombreA.toLowerCase()
                  .compareTo(nombreB.toLowerCase());
            });

            return Align(
              alignment: Alignment.centerRight,
              child: Container(
                width: ancho < 500 ? ancho : 500,
                height: double.infinity,
                padding: const EdgeInsets.all(20),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.only(
                    topLeft: Radius.circular(24),
                    bottomLeft: Radius.circular(24),
                  ),
                ),
                child: SafeArea(
                  child: Column(
                    crossAxisAlignment:
                    CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.system_update,
                            color: Colors.green.shade700,
                            size: 26,
                          ),
                          const SizedBox(width: 10),
                          const Expanded(
                            child: Text(
                              'Control de versiones',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.close),
                            onPressed: () {
                              Navigator.pop(sheetContext);
                            },
                          ),
                        ],
                      ),

                      const Divider(height: 25),

                      Text(
                        'Versión vigente: '
                            '$_versionVigente '
                            '($_compilacionVigente)',
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                        ),
                      ),

                      const SizedBox(height: 16),

                      Row(
                        children: [
                          _tarjetaResumenVersion(
                            'Activados',
                            total.toString(),
                            Colors.blue,
                          ),
                          const SizedBox(width: 10),
                          _tarjetaResumenVersion(
                            'Actualizados',
                            actualizados.length.toString(),
                            Colors.green,
                          ),
                        ],
                      ),

                      const SizedBox(height: 10),

                      Row(
                        children: [
                          _tarjetaResumenVersion(
                            'Desactualizados',
                            desactualizados.length.toString(),
                            Colors.red,
                          ),
                          const SizedBox(width: 10),
                          _tarjetaResumenVersion(
                            'Sin registro',
                            sinRegistro.length.toString(),
                            Colors.grey,
                          ),
                        ],
                      ),

                      const SizedBox(height: 20),

                      Text(
                        'Avance de actualización: '
                            '${(avance * 100).toStringAsFixed(2)}%',
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                        ),
                      ),

                      const SizedBox(height: 10),

                      LinearProgressIndicator(
                        value: avance,
                        minHeight: 10,
                        backgroundColor: Colors.grey.shade200,
                        valueColor:
                        const AlwaysStoppedAnimation<Color>(
                          Colors.green,
                        ),
                        borderRadius: BorderRadius.circular(10),
                      ),

                      const Divider(height: 30),

                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          ChoiceChip(
                            label: const Text('Actualizados'),
                            selected: filtro == 'actualizados',
                            onSelected: (_) {
                              setPanelState(() {
                                filtro = 'actualizados';
                              });
                            },
                          ),
                          ChoiceChip(
                            label: const Text('Desactualizados'),
                            selected: filtro == 'desactualizados',
                            onSelected: (_) {
                              setPanelState(() {
                                filtro = 'desactualizados';
                              });
                            },
                          ),
                          ChoiceChip(
                            label: const Text('Sin registro'),
                            selected: filtro == 'sinRegistro',
                            onSelected: (_) {
                              setPanelState(() {
                                filtro = 'sinRegistro';
                              });
                            },
                          ),
                        ],
                      ),

                      const SizedBox(height: 15),

                      Text(
                        'Conductores: ${listado.length}',
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                        ),
                      ),

                      const SizedBox(height: 10),

                      Expanded(
                        child: listado.isEmpty
                            ? const Center(
                          child: Text(
                            'No hay conductores '
                                'en esta categoría.',
                          ),
                        )
                            : ListView.builder(
                          itemCount: listado.length,
                          itemBuilder: (context, index) {
                            final conductor = listado[index];

                            final nombre =
                            '${conductor.the01Nombres ?? ''} '
                                '${conductor.the02Apellidos ?? ''}'
                                .trim();

                            final build =
                                conductor.appBuildNumber;

                            final version =
                                conductor.appVersion;

                            final Color color;
                            final IconData icono;

                            if (filtro == 'actualizados') {
                              color = Colors.green;
                              icono = Icons.check_circle;
                            } else if (
                            filtro == 'desactualizados') {
                              color = Colors.red;
                              icono = Icons.system_update;
                            } else {
                              color = Colors.grey;
                              icono = Icons.help_outline;
                            }

                            return Card(
                              elevation: 0,
                              color: Colors.grey.shade50,
                              margin: const EdgeInsets.only(
                                bottom: 8,
                              ),
                              child: ListTile(
                                leading: Icon(
                                  icono,
                                  color: color,
                                ),
                                title: Text(
                                  nombre.trim().isEmpty
                                      ? 'Sin nombre'
                                      : nombre.trim(),
                                  style: const TextStyle(
                                    fontWeight:
                                    FontWeight.w600,
                                  ),
                                ),
                                subtitle: Text(
                                  build == null || build <= 0
                                      ? 'Sin registro de versión'
                                      : 'Versión: '
                                      '${version ?? "Sin información"} '
                                      '($build)',
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _tarjetaResumenVersion(
      String titulo,
      String valor,
      Color color,
      ) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: color.withOpacity(0.07),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: color.withOpacity(0.20),
          ),
        ),
        child: Column(
          children: [
            Text(
              valor,
              style: TextStyle(
                fontSize: 26,
                fontWeight: FontWeight.bold,
                color: color,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              titulo,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }


  Widget _buildBotonVehiculosPendientes() {
    return ElevatedButton.icon(
      style: ElevatedButton.styleFrom(
        backgroundColor: Colors.blue.shade50,
        elevation: 0,
        side: BorderSide(
          color: Colors.blue.shade200,
          width: 1.5,
        ),
        padding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 12,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
      ),
      icon: const Icon(
        Icons.directions_car,
        color: Colors.blue,
        size: 20,
      ),
      label: Text(
        "Vehículos pendientes: ${vehiculosPendientes.length}",
        style: const TextStyle(
          color: Colors.blue,
          fontWeight: FontWeight.w800,
          fontSize: 13,
        ),
      ),
      onPressed: () {
        _mostrarPanelVehiculosPendientes();
      },
    );
  }


  void _mostrarPanelVehiculosPendientes() {
    final pendientes = List<Map<String, dynamic>>.from(
      vehiculosPendientes,
    );

    final conductores = <String, Driver>{};

    for (final driver in [
      ...Provider.of<DriverProvider>(
        context,
        listen: false,
      ).drivers,
      ...listaConductoresActivosLocal,
    ]) {
      conductores[driver.id] = driver;
    }

    String formatearFecha(dynamic fecha) {
      if (fecha is Timestamp) {
        return DateFormat('dd/MM/yyyy HH:mm')
            .format(fecha.toDate());
      }

      if (fecha is DateTime) {
        return DateFormat('dd/MM/yyyy HH:mm')
            .format(fecha);
      }

      return "No disponible";
    }

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        final ancho = MediaQuery.of(sheetContext).size.width;

        return Align(
          alignment: Alignment.centerRight,
          child: Container(
            width: ancho < 500 ? ancho : 500,
            height: double.infinity,
            padding: const EdgeInsets.all(20),
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.only(
                topLeft: Radius.circular(24),
                bottomLeft: Radius.circular(24),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.directions_car,
                      color: Colors.blue,
                      size: 26,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        "Vehículos pendientes (${pendientes.length})",
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () {
                        Navigator.pop(sheetContext);
                      },
                    ),
                  ],
                ),

                const Divider(height: 30),

                Expanded(
                  child: pendientes.isEmpty
                      ? const Center(
                    child: Text(
                      "No hay vehículos pendientes.",
                      style: TextStyle(
                        color: Colors.grey,
                      ),
                    ),
                  )
                      : ListView.builder(
                    itemCount: pendientes.length,
                    itemBuilder: (context, index) {
                      final vehiculo = pendientes[index];

                      final driverId =
                      vehiculo["driverId"] as String;

                      final driver = conductores[driverId];

                      final nombre = driver == null
                          ? "Conductor no disponible"
                          : "${driver.the01Nombres ?? ''} "
                          "${driver.the02Apellidos ?? ''}"
                          .trim();

                      return Card(
                        margin: const EdgeInsets.only(
                          bottom: 12,
                        ),
                        color: Colors.grey.shade50,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius:
                          BorderRadius.circular(14),
                          side: BorderSide(
                            color: Colors.grey.shade200,
                          ),
                        ),
                        child: ListTile(
                          contentPadding:
                          const EdgeInsets.all(14),
                          title: Text(
                            nombre,
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          subtitle: Padding(
                            padding: const EdgeInsets.only(
                              top: 8,
                            ),
                            child: Column(
                              crossAxisAlignment:
                              CrossAxisAlignment.start,
                              children: [
                                Text(
                                  "Placa: ${vehiculo["placa"]}",
                                  style: const TextStyle(
                                    fontWeight:
                                    FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                const Text(
                                  "Estado: Procesando",
                                  style: TextStyle(
                                    color: Colors.orange,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  "Registro: ${formatearFecha(vehiculo["fechaRegistro"])}",
                                ),
                              ],
                            ),
                          ),
                          trailing: const Icon(
                            Icons.arrow_forward_ios,
                            size: 16,
                          ),
                          onTap: driver == null
                              ? null
                              : () {
                            Navigator.pop(
                              sheetContext,
                            );
                            _irADetalleConductor(
                              driver,
                            );
                          },
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }




  Widget _buildBotonSegmentado({
    required BuildContext context,
    required String titulo,
    required List<dynamic> conductores,
    required Color color,
    required IconData icono,
  }) {
    final filtrados = conductores.where((driver) => _vigenciaGlobalDriver(driver) == _VigEstado.vencido).toList();
    if (filtrados.isEmpty) return const SizedBox.shrink();

    return ElevatedButton.icon(
      style: ElevatedButton.styleFrom(
        backgroundColor: color.withOpacity(0.06),
        elevation: 0,
        side: BorderSide(color: color.withOpacity(0.3), width: 1.5),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      icon: Icon(icono, color: color, size: 20),
      label: Text(
        '$titulo: ${filtrados.length}',
        style: TextStyle(color: color, fontWeight: FontWeight.w800, fontSize: 13),
      ),
      onPressed: () {
        Future.delayed(Duration.zero, () {
          if (context.mounted) {
            _mostrarPanelLateralVencidos(context, titulo, filtrados, color);
          }
        });
      },
    );
  }

  void _mostrarPanelLateralVencidos(BuildContext context, String titulo, List<dynamic> lista, Color color) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withOpacity(0.15),
      builder: (BuildContext context) {
        return Align(
          alignment: Alignment.centerRight,
          child: Container(
            width: 500,
            height: double.infinity,
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.only(topLeft: Radius.circular(24), bottomLeft: Radius.circular(24)),
              boxShadow: [BoxShadow(color: Colors.black12, blurRadius: 15, spreadRadius: 2)],
            ),
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(color: color.withOpacity(0.1), borderRadius: BorderRadius.circular(10)),
                      child: Icon(Icons.warning_amber_rounded, color: color, size: 24),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        titulo,
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 19, color: Colors.black87),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close, color: Colors.grey),
                      onPressed: () => Navigator.pop(context),
                    )
                  ],
                ),
                const Divider(height: 30),
                Expanded(
                  child: ListView.builder(
                    itemCount: lista.length,
                    itemBuilder: (context, index) {
                      final driver = lista[index];
                      return Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        decoration: BoxDecoration(
                          color: Colors.grey.shade50,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: Colors.grey.shade200),
                        ),
                        child: ListTile(
                          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                          title: Text(
                            '${driver.the01Nombres} ${driver.the02Apellidos}',
                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: Colors.black87),
                          ),
                          subtitle: Padding(
                            padding: const EdgeInsets.only(top: 5.0),
                            child: Row(
                              children: [
                                Icon(Icons.credit_card_outlined, size: 13, color: color.withOpacity(0.7)),
                                const SizedBox(width: 4),
                                Expanded(
                                  child: Text(
                                    documentosVencidosTexto(driver),
                                    style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w600),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 14, color: Colors.grey),
                          onTap: () {
                            Navigator.pop(context);
                            _irADetalleConductor(driver);
                          },
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildTabContent(List listaConductores, bool estaCargandoPestana, bool puedeVerElite) {
    if (estaCargandoPestana) {
      return const Center(
        child: CircularProgressIndicator(),
      );
    }

    if (listaConductores.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(20.0),
          child: Text(
            "No hay conductores disponibles en esta sección.",
            style: TextStyle(
              color: Colors.grey,
              fontSize: 15,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      );
    }

    return SingleChildScrollView(
      scrollDirection: Axis.vertical,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: _buildDriverTable(listaConductores, getStatusColor, puedeVerElite),
      ),
    );
  }

  Widget _buildSearchField() {
    return SizedBox(
      width: 350,
      child: TextField(
        controller: searchController,
        decoration: InputDecoration(
          labelText: 'Buscar por nombre, apellido, cédula o celular',
          prefixIcon: const Icon(Icons.search, color: Colors.grey),
          filled: true,
          fillColor: Colors.white,
          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: Colors.grey, width: 1),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: Theme.of(context).primaryColor, width: 2),
          ),
        ),
        onChanged: (value) {
          if (_debounce?.isActive ?? false) _debounce!.cancel();

          _debounce = Timer(const Duration(milliseconds: 300), () {
            if (mounted) {
              setState(() {
                searchQuery = value;
              });
            }
          });
        },
      ),
    );
  }

  Widget _buildDriverTable(List filteredConductores, Color Function(dynamic) getStatusColor, bool puedeVerElite) {
    return DataTable(
      columnSpacing: 15.0,
      headingRowHeight: 56.0,
      dataRowHeight: 70.0,
      columns: [
        const DataColumn(label: Text('Estado', style: TextStyle(fontWeight: FontWeight.bold))),
        const DataColumn(label: Text('Revisión', style: TextStyle(fontWeight: FontWeight.bold))),
        const DataColumn(label: Text('Nombre', style: TextStyle(fontWeight: FontWeight.bold))),
        const DataColumn(label: Text('Apellidos', style: TextStyle(fontWeight: FontWeight.bold))),
        const DataColumn(label: Text('Identificación', style: TextStyle(fontWeight: FontWeight.bold))),
        const DataColumn(label: Text('Celular', style: TextStyle(fontWeight: FontWeight.bold))),
        const DataColumn(
          label: Text(
            'Versión app',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
        ),
        const DataColumn(label: Text('Fecha registro', style: TextStyle(fontWeight: FontWeight.bold))),

        // 🔒 COLUMNAS CONDICIONALES SEGÚN ROL
        if (puedeVerElite) ...[
          const DataColumn(label: Text('Es Élite', style: TextStyle(fontWeight: FontWeight.bold))),
          const DataColumn(label: Text('Escuadrón', style: TextStyle(fontWeight: FontWeight.bold))),
        ],

        const DataColumn(label: Text('Acción', style: TextStyle(fontWeight: FontWeight.bold))),
      ],
      rows: filteredConductores.map((driver) {
        final esElite = driver.isElite == true;
        final escuadronNum = driver.escuadronId;
        final esCapitan = driver.esCapitan == true;

        return DataRow(
          onSelectChanged: (_) => _irADetalleConductor(driver),
          cells: [
            DataCell(
              Container(
                width: 20,
                height: 20,
                decoration: BoxDecoration(shape: BoxShape.circle, color: getStatusColor(driver)),
              ),
            ),
            DataCell(
              Builder(
                builder: (_) {
                  final revisado = driver.revisionEstado == "revisado";
                  final comentario = (driver.revisionComentario ?? "").isNotEmpty;
                  final activado = (driver.verificacionStatus ?? "").toLowerCase().trim() == "activado";

                  if (activado && driver.the38EstaBloqueado != true) {
                    return _buildBadge("Activado", Colors.green);
                  }
                  if (driver.the38EstaBloqueado == true || driver.verificacionStatus == "bloqueado") {
                    return _buildBadge("Bloqueado", Colors.red.shade900);
                  }
                  if (comentario) {
                    return Tooltip(
                      message: driver.revisionComentario ?? "",
                      preferBelow: false,
                      child: _buildBadge("Comentario", Colors.orange),
                    );
                  }
                  if (revisado) return _buildBadge("Revisado", Colors.black);
                  return _buildBadge("Pendiente", Colors.red);
                },
              ),
            ),
            DataCell(
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(driver.the01Nombres ?? "", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                  if (tieneCorregida(driver)) _buildMiniBadge("Corregido", Colors.purple),
                  if (!tieneCorregida(driver) && tieneRechazada(driver)) _buildMiniBadge("Rechazado", Colors.orange),
                ],
              ),
            ),
            DataCell(Text(driver.the02Apellidos ?? "Apellidos no disponibles", style: const TextStyle(color: Colors.black))),
            DataCell(Text(driver.the03NumeroDocumento ?? "Documento no disponible")),
            DataCell(Text(driver.the07Celular ?? "Celular no disponible")),
            DataCell(
              Text(
                driver.appVersion?.trim().isNotEmpty == true
                    ? driver.appVersion!
                    : 'Sin registro',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: driver.appVersion?.trim().isNotEmpty == true
                      ? Colors.black87
                      : Colors.grey,
                ),
              ),
            ),
            DataCell(
              Builder(
                builder: (_) {
                  if (driver.the10FechaRegistroTimestamp != null) {
                    return Text(DateFormat('dd/MM/yyyy HH:mm').format(driver.the10FechaRegistroTimestamp!.toDate()));
                  }
                  return const Text("no disponible");
                },
              ),
            ),

            // 🔒 CELDAS CONDICIONALES SEGÚN ROL
            if (puedeVerElite) ...[
              // 1. INTERRUPTOR INDEPENDIENTE: ACTIVAR/DESACTIVAR ÉLITE
              DataCell(
                IconButton(
                  icon: Icon(
                    esElite ? Icons.stars : Icons.stars_outlined,
                    color: esElite ? Colors.amber : Colors.grey,
                    size: 26,
                  ),
                  tooltip: esElite ? "Quitar de Élite" : "Hacer Conductor Élite",
                  onPressed: () async {
                    await _toggleStatusElite(driver.id, !esElite);
                  },
                ),
              ),

              // 2. SELECTOR INDEPENDIENTE: ASIGNAR ESCUADRÓN Y CAPITÁN
              DataCell(
                PopupMenuButton<int>(
                  enabled: esElite,
                  tooltip: esElite ? "Asignar Escuadrón" : "Primero hazlo Élite",
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: esElite ? (escuadronNum != null ? Colors.amber.shade50 : Colors.grey.shade100) : Colors.grey.shade100,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: esElite ? (escuadronNum != null ? Colors.amber.shade700 : Colors.grey.shade300) : Colors.grey.shade200,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          !esElite
                              ? "N/A"
                              : (escuadronNum == null ? "Sin Escuadrón" : "E-$escuadronNum ${esCapitan ? '👑' : ''}"),
                          style: TextStyle(
                            color: esElite ? (escuadronNum != null ? Colors.amber.shade900 : Colors.black87) : Colors.grey,
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                          ),
                        ),
                        if (esElite) const Icon(Icons.arrow_drop_down, size: 16, color: Colors.black54),
                      ],
                    ),
                  ),
                  onSelected: (int opcion) async {
                    if (opcion == 0) {
                      await _removerEscuadron(driver.id);
                    } else if (opcion == 99) {
                      await _toggleCapitan(driver.id, !esCapitan);
                    } else {
                      await _asignarAEscuadron(driver.id, opcion);
                    }
                  },
                  itemBuilder: (context) => [
                    for (int i = 1; i <= 6; i++)
                      PopupMenuItem(
                        value: i,
                        child: Row(
                          children: [
                            Icon(
                              escuadronNum == i ? Icons.check_circle : Icons.shield_outlined,
                              color: escuadronNum == i ? Colors.green : Colors.grey,
                              size: 18,
                            ),
                            const SizedBox(width: 8),
                            Text("Escuadrón $i"),
                          ],
                        ),
                      ),
                    const PopupMenuDivider(),
                    PopupMenuItem(
                      value: 99,
                      child: Row(
                        children: [
                          Icon(
                            esCapitan ? Icons.star_half : Icons.star,
                            color: Colors.amber.shade800,
                            size: 18,
                          ),
                          const SizedBox(width: 8),
                          Text(esCapitan ? "Quitar Capitán" : "Nombrar Capitán"),
                        ],
                      ),
                    ),
                    if (escuadronNum != null) ...[
                      const PopupMenuDivider(),
                      const PopupMenuItem(
                        value: 0,
                        child: Row(
                          children: [
                            Icon(Icons.remove_circle_outline, color: Colors.red, size: 18),
                            SizedBox(width: 8),
                            Text("Quitar de Escuadrón", style: TextStyle(color: Colors.red)),
                          ],
                        ),
                      ),
                    ]
                  ],
                ),
              ),
            ],

            DataCell(
              IconButton(
                icon: const Icon(Icons.double_arrow_outlined, color: Colors.black),
                onPressed: () => _irADetalleConductor(driver),
              ),
            ),
          ],
        );
      }).toList(),
    );
  }

  // ⚡ METODOS DE FIRESTORE INDEPENDIENTES ⚡

  Future<void> _toggleStatusElite(String driverId, bool nuevoEstado) async {
    Map<String, dynamic> updateData = {
      "is_elite": nuevoEstado,
    };

    if (!nuevoEstado) {
      updateData["escuadron_id"] = FieldValue.delete();
      updateData["es_capitan"] = FieldValue.delete();
    }

    await FirebaseFirestore.instance.collection("Drivers").doc(driverId).update(updateData);
    await _cargarActivosDeFormaAislada();
  }

  Future<void> _asignarAEscuadron(String driverId, int escuadron) async {
    await FirebaseFirestore.instance.collection("Drivers").doc(driverId).update({
      "escuadron_id": escuadron,
    });
    await _cargarActivosDeFormaAislada();
  }

  Future<void> _removerEscuadron(String driverId) async {
    await FirebaseFirestore.instance.collection("Drivers").doc(driverId).update({
      "escuadron_id": FieldValue.delete(),
      "es_capitan": FieldValue.delete(),
    });
    await _cargarActivosDeFormaAislada();
  }

  Future<void> _toggleCapitan(String driverId, bool esCapitan) async {
    await FirebaseFirestore.instance.collection("Drivers").doc(driverId).update({
      "es_capitan": esCapitan,
    });
    await _cargarActivosDeFormaAislada();
  }

  Widget _buildBadge(String texto, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(color: color.withOpacity(0.1), borderRadius: BorderRadius.circular(8)),
      child: Text(texto, style: TextStyle(color: color, fontWeight: FontWeight.bold, fontSize: 11)),
    );
  }

  Widget _buildMiniBadge(String texto, Color color) {
    return Container(
      margin: const EdgeInsets.only(top: 4),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(color: color.withOpacity(0.1), borderRadius: BorderRadius.circular(6)),
      child: Text(texto, style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.bold)),
    );
  }

  void _irADetalleConductor(dynamic driver) async {
    await FirebaseFirestore.instance.collection("Drivers").doc(driver.id).update({
      "revision_estado": "revisado",
      "revision_fecha": FieldValue.serverTimestamp(),
    });
    if (context.mounted) {
      Navigator.push(context, MaterialPageRoute(builder: (context) => DriverDetailPage(driver: driver)));
    }
  }
}

// --- Métodos Auxiliares y Parsing de Fechas ---

DateTime? _parseFechaCO(String? s) {
  if (s == null) return null;
  final t = s.trim();
  if (t.isEmpty) return null;
  try {
    return DateFormat('dd/MM/yyyy').parseStrict(t);
  } catch (_) {
    return null;
  }
}

DateTime? _venceDiaAntes(String? fechaBd) {
  final f = _parseFechaCO(fechaBd);
  if (f == null) return null;
  return DateTime(f.year, f.month, f.day).subtract(const Duration(days: 1));
}

enum _VigEstado { sinFecha, vencido, porVencer, vigente }

_VigEstado _estadoVig(DateTime? vence, {int diasAlerta = 30}) {
  if (vence == null) return _VigEstado.sinFecha;
  final now = DateTime.now();
  final hoy = DateTime(now.year, now.month, now.day);
  final diff = DateTime(vence.year, vence.month, vence.day).difference(hoy).inDays;
  if (diff < 0) return _VigEstado.vencido;
  return _VigEstado.vigente;
}

_VigEstado _peorEstado(List<_VigEstado> estados) {
  if (estados.contains(_VigEstado.vencido)) return _VigEstado.vencido;
  return _VigEstado.vigente;
}

_VigEstado _vigenciaGlobalDriver(dynamic driver) {
  final estados = <_VigEstado>[];

  final licenciaVence = _venceDiaAntes(driver.licenciaVigencia);
  estados.add(_estadoVig(licenciaVence));

  final soatVence = _venceDiaAntes(driver.soatVigencia);
  estados.add(_estadoVig(soatVence));

  final tecnoVence = _venceDiaAntes(driver.tecnoVigencia);
  estados.add(_estadoVig(tecnoVence));

  return _peorEstado(estados);
}

String documentosVencidosTexto(dynamic driver) {
  List<String> vencidos = [];
  if (_estadoVig(_venceDiaAntes(driver.licenciaVigencia)) == _VigEstado.vencido) vencidos.add('Licencia');
  if (_estadoVig(_venceDiaAntes(driver.soatVigencia)) == _VigEstado.vencido) vencidos.add('SOAT');
  if (_estadoVig(_venceDiaAntes(driver.tecnoVigencia)) == _VigEstado.vencido) vencidos.add('Tecnomecánica');
  return vencidos.join(' • ');
}