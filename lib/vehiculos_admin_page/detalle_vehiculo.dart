import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../common/main_layout.dart';
import '../Pages/DriverDetailPage/driver_detail_page.dart';
import '../models/conductor_model.dart';
import '../src/color.dart';

class VehiculoDetailAdminPage extends StatefulWidget {
  const VehiculoDetailAdminPage({super.key});

  @override
  State<VehiculoDetailAdminPage> createState() => _VehiculoDetailAdminPageState();
}

class _VehiculoDetailAdminPageState extends State<VehiculoDetailAdminPage> {

  Map<String, dynamic> data = {};
  final Map<String, dynamic> _camposEditados = {};
  Map<String, List<String>> errores = {};

  late String placaGlobal;
  late String driverIdGlobal;

  Map<String, List<String>> erroresFirestore = {};
  Map<String, List<String>> erroresSeleccionados = {};





  final Map<String, String> nombresCampos = {
    "foto_tarjeta_propiedad_delantera": "Tarjeta de propiedad (frontal)",
    "foto_tarjeta_propiedad_trasera": "Tarjeta de propiedad (trasera)",
  };


  final Map<String, List<String>> opcionesErrores = {
    "foto_tarjeta_propiedad_delantera": [
      "Foto borrosa",
      "Foto recortada",
      "No corresponde al vehículo",
    ],
    "foto_tarjeta_propiedad_trasera": [
      "Foto borrosa",
      "Foto recortada",
      "No corresponde al vehículo",
    ],
  };

  bool _hayErroresSeleccionados() {
    return errores.values.any((lista) {
      return lista.isNotEmpty;
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    final args = ModalRoute.of(context)!.settings.arguments as VehiculoDetailArgs;

    final vehiculo = args.vehiculo;
    final driverId = args.driverId;

    /// 🔥 SI QUIERES USARLO EN TODA LA CLASE
    data = vehiculo;

    /// 🔥 PROCESAR ERRORES CORRECTAMENTE
    final rawErrores = vehiculo["errores"];

    if (rawErrores != null && rawErrores is Map) {
      erroresFirestore = rawErrores.map<String, List<String>>((key, value) {
        return MapEntry(
          key.toString(),
          List<String>.from(value ?? []),
        );
      });
    } else {
      erroresFirestore = {};
    }
    /// 🔥 sincronizar selección con Firestore
    erroresSeleccionados = Map.from(erroresFirestore);
  }

  @override
  Widget build(BuildContext context) {
    String placa =
    (data["18_Placa"] ?? data["id"] ?? "").toString();

    String? driverId = data["driverId"];

    if (driverId == null || driverId.isEmpty) {
      return const Center(
        child: Text("driverId no disponible"),
      );
    }

    placaGlobal = placa;
    driverIdGlobal = driverId;

    return StreamBuilder<DocumentSnapshot>(
      stream: FirebaseFirestore.instance
          .collection("Drivers")
          .doc(driverId)
          .collection("vehiculos")
          .doc(placa)
          .snapshots(),
      builder: (context, snapshot) {
        if (!snapshot.hasData) {
          return const Center(
            child: CircularProgressIndicator(),
          );
        }

        final docData =
        snapshot.data!.data() as Map<String, dynamic>;

        // CONSERVAR LOS CAMBIOS LOCALES
        data = {
          ...docData,
          ..._camposEditados,
        };

        // CONSERVAR LOS ERRORES EXISTENTES
        final rawErrores = docData["errores"];

        if (errores.isEmpty) {
          if (rawErrores != null && rawErrores is Map) {
            errores = rawErrores.map<String, List<String>>(
                  (key, value) {
                return MapEntry(
                  key.toString(),
                  List<String>.from(value ?? []),
                );
              },
            );
          } else {
            errores = {};
          }
        }

        final fotosAprobadas =
            data["27_Tarjeta_Propiedad_Delantera_foto"] ==
                "aprobada" &&
                data["28_Tarjeta_Propiedad_Trasera_foto"] ==
                    "aprobada";

        return MainLayout(
          pageTitle: "Detalle vehículo",
          content: SingleChildScrollView(
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.all(15),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final esMobile = constraints.maxWidth < 700;
                final esEscritorio =
                    constraints.maxWidth >= 1000;

                // ==========================================
                // ESTILO GENERAL DE LAS TARJETAS
                // ==========================================

                Widget tarjeta({
                  required String titulo,
                  required IconData icono,
                  required Widget contenido,
                }) {
                  return Container(
                    width: double.infinity,
                    padding: EdgeInsets.all(
                      esMobile ? 14 : 20,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius:
                      BorderRadius.circular(14),
                      border: Border.all(
                        color: const Color(0xFFE5E7EB),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment:
                      CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              icono,
                              color:
                              const Color(0xFF64748B),
                              size: 22,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                titulo,
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight:
                                  FontWeight.w700,
                                  color:
                                  Color(0xFF1F2937),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        const Divider(
                          color: Color(0xFFE5E7EB),
                        ),
                        const SizedBox(height: 16),
                        contenido,
                      ],
                    ),
                  );
                }

                // ==========================================
                // DISTRIBUCIÓN RESPONSIVA
                // ==========================================

                Widget distribuir(
                    List<Widget> elementos, {
                      int columnas = 2,
                    }) {
                  return LayoutBuilder(
                    builder: (context, limites) {
                      final cantidad =
                      limites.maxWidth < 600
                          ? 1
                          : columnas;

                      const espacio = 16.0;

                      final ancho =
                      ((limites.maxWidth -
                          (cantidad - 1) *
                              espacio) /
                          cantidad)
                          .floorToDouble();

                      return Wrap(
                        spacing: espacio,
                        runSpacing: espacio,
                        children: elementos.map((elemento) {
                          return SizedBox(
                            width: ancho,
                            child: elemento,
                          );
                        }).toList(),
                      );
                    },
                  );
                }

                // ==========================================
                // CABECERA DEL VEHÍCULO
                // ==========================================

                final estadoVehiculo =
                _estadoWidget(data["estado_documentos"]);

                final cabecera = Container(
                  width: double.infinity,
                  padding: EdgeInsets.all(
                    esMobile ? 16 : 24,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8F9FB),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: const Color(0xFFE5E7EB),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment:
                    CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: esMobile ? 56 : 76,
                            height: esMobile ? 56 : 76,
                            decoration: BoxDecoration(
                              color: const Color(0xFFE9EDF2),
                              borderRadius:
                              BorderRadius.circular(14),
                            ),
                            child: Icon(
                              Icons.directions_car_outlined,
                              size: esMobile ? 30 : 40,
                              color:
                              const Color(0xFF475569),
                            ),
                          ),

                          const SizedBox(width: 16),

                          Expanded(
                            child: Column(
                              crossAxisAlignment:
                              CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        placa,
                                        style: TextStyle(
                                          fontSize:
                                          esMobile
                                              ? 23
                                              : 30,
                                          fontWeight:
                                          FontWeight.w800,
                                          letterSpacing: 1,
                                          color: const Color(
                                            0xFF1F2937,
                                          ),
                                        ),
                                      ),
                                    ),
                                    IconButton(
                                      tooltip: "Cambiar placa",
                                      icon: const Icon(
                                        Icons.edit_outlined,
                                        size: 20,
                                        color: Color(
                                          0xFF64748B,
                                        ),
                                      ),
                                      onPressed: () {
                                        mostrarDialogoCambiarPlaca(
                                          driverId,
                                          placa,
                                        );
                                      },
                                    ),
                                  ],
                                ),

                                Text(
                                  [
                                    data["15_Marca"],
                                    data["17_Modelo"],
                                    data["19_Tipo_Servicio"],
                                  ]
                                      .where(
                                        (e) =>
                                    e != null &&
                                        e.toString()
                                            .trim()
                                            .isNotEmpty,
                                  )
                                      .join(" · "),
                                  style: const TextStyle(
                                    fontSize: 13,
                                    color: Colors.black54,
                                  ),
                                ),
                              ],
                            ),
                          ),

                          if (!esMobile) estadoVehiculo,
                        ],
                      ),

                      if (esMobile) ...[
                        const SizedBox(height: 16),
                        estadoVehiculo,
                      ],
                    ],
                  ),
                );

                // ==========================================
                // INFORMACIÓN DEL VEHÍCULO
                // ==========================================

                final datosVehiculo = tarjeta(
                  titulo: "Información del vehículo",
                  icono: Icons.directions_car_outlined,
                  contenido: distribuir(
                    [
                      _dropdown(
                        "Marca",
                        "15_Marca",
                        [
                          "Hyundai Atos",
                          "Hyundai i10 GL",
                          "Hyundai Grand I10",
                          "Kia Picanto Ekotaxi",
                          "Kia Picanto Ekotaxi LX",
                          "Kia Morning",
                          "Kia Sephia",
                          "Kia Super VIP",
                          "Suzuki New Alto K10",
                          "FAW R7 SUV",
                          "FAW taxi V5",
                          "Hyundai Accent",
                          "Renault Logan",
                          "Renault Clio Express",
                          "Chevrolet Chevy Taxi",
                          "Chevrolet Spark LS",
                          "TAXI 7:24",
                          "Otro",
                        ],
                      ),

                      _input(
                        "Modelo",
                        "17_Modelo",
                      ),

                      _dropdown(
                        "Color",
                        "16_Color",
                        ["Amarillo", "Blanco"],
                      ),

                      _dropdown(
                        "Tipo vehículo",
                        "14_Tipo_Vehiculo",
                        [
                          "Tipo automovil",
                          "Tipo camioneta",
                        ],
                      ),

                      _dropdown(
                        "Tipo servicio",
                        "19_Tipo_Servicio",
                        [
                          "Público",
                          "Operación Nacional",
                        ],
                      ),

                      _input(
                        "Licencia de tránsito",
                        "24_Numero_Tarjeta_Propiedad",
                      ),
                    ],
                    columnas: esEscritorio ? 3 : 2,
                  ),
                );

                // ==========================================
                // TARJETA DE PROPIEDAD
                // ==========================================

                Widget tarjetaPropiedad({
                  required String titulo,
                  required String campoFoto,
                  required String campoEstado,
                }) {
                  return tarjeta(
                    titulo: titulo,
                    icono: Icons.credit_card_outlined,
                    contenido: Column(
                      crossAxisAlignment:
                      CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color:
                            const Color(0xFFF8F9FB),
                            borderRadius:
                            BorderRadius.circular(12),
                            border: Border.all(
                              color:
                              const Color(0xFFE5E7EB),
                            ),
                          ),
                          child: _foto(
                            "Fotografía",
                            data[campoFoto],
                            data[campoEstado],
                            campoFoto,
                          ),
                        ),

                        const SizedBox(height: 16),

                        const Row(
                          mainAxisAlignment:
                          MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.zoom_in,
                              size: 16,
                              color: Colors.black54,
                            ),
                            SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                "Pulsa la fotografía para ampliarla",
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Colors.black54,
                                ),
                              ),
                            ),
                          ],
                        ),

                        const SizedBox(height: 16),

                        const Divider(
                          color: Color(0xFFE5E7EB),
                        ),

                        const SizedBox(height: 10),

                        _inputError(campoFoto),

                        const SizedBox(height: 10),

                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: () {
                              rechazarDocumento(
                                driverId,
                                placa,
                                campoFoto,
                              );
                            },
                            icon: const Icon(
                              Icons.block,
                              size: 18,
                            ),
                            label: const Text(
                              "Rechazar fotografía",
                            ),
                            style: OutlinedButton.styleFrom(
                              foregroundColor:
                              const Color(0xFFDC2626),
                              side: const BorderSide(
                                color: Color(0xFFDC2626),
                              ),
                              padding:
                              const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 14,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius:
                                BorderRadius.circular(9),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                }

                final tarjetaDelantera = tarjetaPropiedad(
                  titulo: "Parte delantera",
                  campoFoto:
                  "foto_tarjeta_propiedad_delantera",
                  campoEstado:
                  "27_Tarjeta_Propiedad_Delantera_foto",
                );

                final tarjetaTrasera = tarjetaPropiedad(
                  titulo: "Parte trasera",
                  campoFoto:
                  "foto_tarjeta_propiedad_trasera",
                  campoEstado:
                  "28_Tarjeta_Propiedad_Trasera_foto",
                );

                // ==========================================
                // SOAT
                // ==========================================

                final tarjetaSoat = tarjeta(
                  titulo: "SOAT",
                  icono: Icons.verified_user_outlined,
                  contenido: Column(
                    crossAxisAlignment:
                    CrossAxisAlignment.start,
                    children: [
                      _input(
                        "Número SOAT",
                        "20_Numero_Soat",
                      ),

                      const SizedBox(height: 8),

                      _dateWithBadge(
                        label: "Vigencia SOAT",
                        key: "21_Vigencia_Soat",
                        value: data["21_Vigencia_Soat"],
                      ),
                    ],
                  ),
                );

                // ==========================================
                // TECNOMECÁNICA
                // ==========================================

                final tarjetaTecno = tarjeta(
                  titulo: "Tecnomecánica",
                  icono: Icons.build_outlined,
                  contenido: Column(
                    crossAxisAlignment:
                    CrossAxisAlignment.start,
                    children: [
                      _input(
                        "Número Tecnomecánica",
                        "22_Numero_Tecno",
                      ),

                      const SizedBox(height: 8),

                      _dateWithBadge(
                        label: "Vigencia Tecnomecánica",
                        key: "23_Vigencia_Tecno",
                        value: data["23_Vigencia_Tecno"],
                      ),
                    ],
                  ),
                );

                // ==========================================
                // GUARDAR CAMBIOS
                // ==========================================

                final botonGuardar = ElevatedButton.icon(
                  onPressed: () {
                    guardarCambios(driverId, placa);
                  },
                  icon: const Icon(
                    Icons.save_outlined,
                    size: 19,
                  ),
                  label: const Text("Guardar cambios"),
                  style: ElevatedButton.styleFrom(
                    elevation: 0,
                    backgroundColor: primary,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 16,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius:
                      BorderRadius.circular(9),
                    ),
                  ),
                );

                // ==========================================
                // APROBAR VEHÍCULO
                // ==========================================

                final botonAprobar = ElevatedButton.icon(
                  onPressed:
                  (_hayErroresSeleccionados() ||
                      !fotosAprobadas)
                      ? null
                      : () => aprobar(driverId, placa),
                  icon: const Icon(
                    Icons.check_circle_outline,
                    size: 19,
                  ),
                  label: const Text("Aprobar vehículo"),
                  style: ElevatedButton.styleFrom(
                    elevation: 0,
                    backgroundColor:
                    const Color(0xFF16A34A),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 16,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius:
                      BorderRadius.circular(9),
                    ),
                  ),
                );

                // ==========================================
                // DISTRIBUCIÓN FINAL DE LA PANTALLA
                // ==========================================

                return Column(
                  crossAxisAlignment:
                  CrossAxisAlignment.start,
                  children: [
                    cabecera,

                    const SizedBox(height: 20),

                    datosVehiculo,

                    const SizedBox(height: 24),

                    const Text(
                      "Tarjeta de propiedad",
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF1F2937),
                      ),
                    ),

                    const SizedBox(height: 16),

                    if (esMobile)
                      Column(
                        children: [
                          tarjetaDelantera,
                          const SizedBox(height: 16),
                          tarjetaTrasera,
                        ],
                      )
                    else
                      Row(
                        crossAxisAlignment:
                        CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: tarjetaDelantera,
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: tarjetaTrasera,
                          ),
                        ],
                      ),

                    // ERRORES EXISTENTES
                    if (_hayErroresSeleccionados()) ...[
                      const SizedBox(height: 16),

                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEF2F2),
                          borderRadius:
                          BorderRadius.circular(12),
                          border: Border.all(
                            color:
                            const Color(0xFFFECACA),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment:
                          CrossAxisAlignment.start,
                          children: [
                            const Text(
                              "Observaciones de los documentos",
                              style: TextStyle(
                                fontWeight:
                                FontWeight.w700,
                                color: Color(0xFFDC2626),
                              ),
                            ),

                            const SizedBox(height: 10),

                            ...errores.entries
                                .where(
                                  (e) => e.value.isNotEmpty,
                            )
                                .map(
                                  (e) => Padding(
                                padding:
                                const EdgeInsets.only(
                                  bottom: 8,
                                ),
                                child: Text(
                                  "${nombresCampos[e.key] ?? e.key}: "
                                      "${e.value.join(', ')}",
                                  style: const TextStyle(
                                    fontSize: 13,
                                    color:
                                    Color(0xFFDC2626),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],

                    const SizedBox(height: 24),

                    // ENCABEZADO DE DOCUMENTACIÓN
                    if (esMobile) ...[
                      const Text(
                        "Documentación y vigencias",
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF1F2937),
                        ),
                      ),

                      const SizedBox(height: 10),

                      SizedBox(
                        width: double.infinity,
                        child: _botonRunt(),
                      ),
                    ] else
                      Row(
                        children: [
                          const Expanded(
                            child: Text(
                              "Documentación y vigencias",
                              style: TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF1F2937),
                              ),
                            ),
                          ),
                          _botonRunt(),
                        ],
                      ),

                    const SizedBox(height: 16),

                    if (esEscritorio)
                      Row(
                        crossAxisAlignment:
                        CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: tarjetaSoat,
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: tarjetaTecno,
                          ),
                        ],
                      )
                    else
                      Column(
                        children: [
                          tarjetaSoat,
                          const SizedBox(height: 16),
                          tarjetaTecno,
                        ],
                      ),

                    const SizedBox(height: 24),

                    // ACCIONES ADMINISTRATIVAS
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius:
                        BorderRadius.circular(14),
                        border: Border.all(
                          color: const Color(0xFFE5E7EB),
                        ),
                      ),
                      child: esMobile
                          ? Column(
                        children: [
                          SizedBox(
                            width: double.infinity,
                            child: botonGuardar,
                          ),
                          const SizedBox(height: 12),
                          SizedBox(
                            width: double.infinity,
                            child: botonAprobar,
                          ),
                        ],
                      )
                          : Row(
                        mainAxisAlignment:
                        MainAxisAlignment.end,
                        children: [
                          botonGuardar,
                          const SizedBox(width: 12),
                          botonAprobar,
                        ],
                      ),
                    ),

                    const SizedBox(height: 40),
                  ],
                );
              },
            ),
          ),
        );
      },
    );
  }

  Future<void> mostrarDialogoCambiarPlaca(
      String driverId,
      String placaActual,
      ) async {

    final controller =
    TextEditingController(
      text: placaActual,
    );

    await showDialog(
      context: context,
      builder: (_) {

        return AlertDialog(
          title: const Text(
            "Cambiar placa",
          ),
          content: TextField(
            controller: controller,
            decoration:
            const InputDecoration(
              labelText: "Nueva placa",
            ),
          ),
          actions: [

            TextButton(
              onPressed: () {
                Navigator.pop(context);
              },
              child: const Text("Cancelar"),
            ),

            ElevatedButton(
              onPressed: () async {

                try {

                  Navigator.pop(context);

                  await cambiarPlacaVehiculo(
                    driverId: driverId,
                    placaAnterior: placaActual,
                    placaNueva: controller.text,
                  );

                  if (!mounted) return;

                  ScaffoldMessenger.of(context)
                      .showSnackBar(
                    const SnackBar(
                      content: Text(
                        "Placa actualizada correctamente",
                      ),
                    ),
                  );

                  Navigator.pop(context);

                } catch (e) {

                  ScaffoldMessenger.of(context)
                      .showSnackBar(
                    SnackBar(
                      content: Text(
                        e.toString(),
                      ),
                    ),
                  );
                }
              },
              child: const Text(
                "Guardar",
              ),
            ),
          ],
        );
      },
    );
  }

  List<String> validarCamposVehiculo() {
    List<String> faltantes = [];

    if ((data["15_Marca"] ?? "").toString().isEmpty) {
      faltantes.add("Marca");
    }

    if ((data["17_Modelo"] ?? "").toString().isEmpty) {
      faltantes.add("Modelo");
    }

    if ((data["16_Color"] ?? "").toString().isEmpty) {
      faltantes.add("Color");
    }

    if ((data["14_Tipo_Vehiculo"] ?? "").toString().isEmpty) {
      faltantes.add("Tipo vehículo");
    }

    if ((data["19_Tipo_Servicio"] ?? "").toString().isEmpty) {
      faltantes.add("Tipo servicio");
    }

    if ((data["24_Numero_Tarjeta_Propiedad"] ?? "").toString().isEmpty) {
      faltantes.add("Licencia de tránsito");
    }

    /// 🔥 NUEVO
    if ((data["20_Numero_Soat"] ?? "").toString().isEmpty) {
      faltantes.add("Número SOAT");
    }

    if ((data["21_Vigencia_Soat"] ?? "").toString().isEmpty) {
      faltantes.add("Vigencia SOAT");
    }

    if ((data["22_Numero_Tecno"] ?? "").toString().isEmpty) {
      faltantes.add("Número Tecnomecánica");
    }

    if ((data["23_Vigencia_Tecno"] ?? "").toString().isEmpty) {
      faltantes.add("Vigencia Tecnomecánica");
    }

    if ((data["foto_tarjeta_propiedad_delantera"] ?? "").toString().isEmpty) {
      faltantes.add("Foto tarjeta delantera");
    }

    if ((data["foto_tarjeta_propiedad_trasera"] ?? "").toString().isEmpty) {
      faltantes.add("Foto tarjeta trasera");
    }

    return faltantes;
  }

  bool campoVacio(String key) {
    return (data[key] ?? "").toString().trim().isEmpty;
  }

  Future<void> guardarCambios(String driverId, String placa) async {
    try {

      /// 🔥 1. LIMPIAR CAMPOS QUE NO VAN A FIRESTORE
      data.remove("id");
      data.remove("driverId");

      /// 🔥 2. ASEGURAR TIPO CORRECTO
      Map<String, dynamic> dataSeguro = Map<String, dynamic>.from(data);

      /// 🔥 3. GUARDAR
      await FirebaseFirestore.instance
          .collection("Drivers")
          .doc(driverId)
          .collection("vehiculos")
          .doc(placa)
          .update(dataSeguro);
      _camposEditados.clear();

      /// 🔥 4. FEEDBACK
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Cambios guardados correctamente")),
      );

    } catch (e) {
      print("Error guardando: $e");

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Error al guardar")),
      );
    }
  }

  Future<void> cambiarPlacaVehiculo({
    required String driverId,
    required String placaAnterior,
    required String placaNueva,
  }) async {

    placaNueva = placaNueva.trim().toUpperCase();

    if (placaNueva.isEmpty) {
      throw Exception("La placa no puede estar vacía");
    }

    final driverRef = FirebaseFirestore.instance
        .collection("Drivers")
        .doc(driverId);

    print("driverId**************: $driverId");
    print("placaAnterior*****************: $placaAnterior");
    print("placaNueva*****************: $placaNueva");

    final vehiculoAnteriorRef = driverRef
        .collection("vehiculos")
        .doc(placaAnterior);

    final vehiculoNuevoRef = driverRef
        .collection("vehiculos")
        .doc(placaNueva);

    final vehiculoAnteriorSnap =
    await vehiculoAnteriorRef.get();

    print("Existe anterior: ${vehiculoAnteriorSnap.exists}");
    print("Data anterior: ${vehiculoAnteriorSnap.data()}");

    if (!vehiculoAnteriorSnap.exists) {
      throw Exception("Vehículo no encontrado");
    }

    final nuevoExiste =
    await vehiculoNuevoRef.get();

    if (nuevoExiste.exists) {
      throw Exception(
        "Ya existe un vehículo con la placa $placaNueva",
      );
    }

    final vehiculoData =
    Map<String, dynamic>.from(
      vehiculoAnteriorSnap.data()!,
    );

    vehiculoData["18_Placa"] = placaNueva;

    await vehiculoNuevoRef.set(vehiculoData);

    //await vehiculoAnteriorRef.delete();

    print("Cambio realizado");
  }

  Widget _estadoWidget(String? estado) {
    String texto;
    IconData icono;
    Color color;

    switch (estado) {
      case "aprobado":
        texto = "Aprobado";
        icono = Icons.check_circle;
        color = Colors.green;
        break;

      case "rechazado":
        texto = "Rechazado";
        icono = Icons.cancel;
        color = Colors.red;
        break;

      default:
        texto = "procesando";
        icono = Icons.access_time;
        color = Colors.orange;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: color.withOpacity(0.1),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icono, color: color, size: 18),
          const SizedBox(width: 6),
          Text(
            texto,
            style: TextStyle(
              color: color,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }

  Widget _seccion(String titulo) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Text(
        titulo,
        style: const TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  Widget _input(String label, String key) {
    final isError = campoVacio(key);

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TextFormField(
        initialValue: (data[key] ?? "").toString(),
        decoration: InputDecoration(
          labelText: label,
          labelStyle: TextStyle(
            color: isError ? Colors.red : null,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(
              color: isError ? Colors.red : Colors.grey,
            ),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(
              color: isError ? Colors.red : primary,
              width: 2,
            ),
          ),
        ),
        onChanged: (v) {
          setState(() {
            data[key] = v;
            _camposEditados[key] = v;
          });
        },
      ),
    );
  }

  Widget _dropdown(String label, String key, List<String> items) {
    final rawValue = data[key];
    final isError = campoVacio(key);

    String? currentValue;

    if (rawValue is String && items.contains(rawValue)) {
      currentValue = rawValue;
    } else {
      currentValue = null;
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: DropdownButtonFormField<String>(
        value: currentValue,
        items: items.map((e) {
          return DropdownMenuItem(value: e, child: Text(e));
        }).toList(),
        decoration: InputDecoration(
          labelText: label,
          labelStyle: TextStyle(
            color: isError ? Colors.red : null,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(
              color: isError ? Colors.red : Colors.grey,
            ),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(
              color: isError ? Colors.red : primary,
              width: 2,
            ),
          ),
        ),
        onChanged: (v) {
          setState(() {
            data[key] = v;
            _camposEditados[key] = v;
          });
        },
      ),
    );
  }

  /// 📸 FOTO
  Widget _foto(
      String titulo,
      String? url,
      String? estado,
      String campoFoto,
      ) {
    final tieneImagen = url != null && url.trim().isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                titulo,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF475569),
                ),
              ),
            ),
            if (estado != null)
              _badgeEstadoFoto(estado),
          ],
        ),

        const SizedBox(height: 12),

        Center(
          child: tieneImagen
              ? GestureDetector(
            onTap: () => _verImagenGrande(url!),
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  height: 160,
                  width: 280,
                  child: Image.network(
                    url!,
                    fit: BoxFit.contain,
                    errorBuilder: (context, error, stackTrace) {
                      return const Center(
                        child: Icon(
                          Icons.broken_image_outlined,
                          size: 40,
                          color: Colors.grey,
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          )
              : const SizedBox(
            height: 160,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.image_not_supported_outlined,
                  size: 36,
                  color: Colors.grey,
                ),
                SizedBox(height: 8),
                Text(
                  "Sin imagen",
                  style: TextStyle(
                    color: Colors.grey,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
        ),

        if (estado != "aprobada") ...[
          const SizedBox(height: 14),

          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: () => aprobarFoto(
                driverIdGlobal,
                placaGlobal,
                campoFoto,
              ),
              icon: const Icon(
                Icons.check_circle_outline,
                size: 18,
              ),
              label: const Text("Aprobar fotografía"),
              style: ElevatedButton.styleFrom(
                elevation: 0,
                backgroundColor: const Color(0xFF16A34A),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(
                  vertical: 14,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(9),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  void _verImagenGrande(String url) {
    showDialog(
      context: context,
      barrierColor: Colors.black54,
      builder: (context) {
        return _FloatingImageViewer(imageUrl: url);
      },
    );
  }

  Widget _badgeEstadoFoto(String estado) {
    Color color;
    String texto;
    IconData icono;

    switch (estado) {
      case "corregida":
        color = Colors.purple;
        texto = "Corregida";
        icono = Icons.refresh;
        break;

      case "tomada":
        color = Colors.grey;
        texto = "Tomada";
        icono = Icons.image;
        break;

      case "rechazada":
        color = Colors.red;
        texto = "Rechazada";
        icono = Icons.image;
        break;

      case "aprobada":
        color = Colors.green;
        texto = "Aprobada";
        icono = Icons.image;
        break;  

      default:
        color = Colors.grey;
        texto = "Sin estado";
        icono = Icons.help;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withOpacity(0.1),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color),
      ),
      child: Row(
        children: [
          Icon(icono, size: 14, color: color),
          const SizedBox(width: 4),
          Text(
            texto,
            style: TextStyle(
              color: color,
              fontWeight: FontWeight.bold,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }



  Widget _seccionSOAT() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isMobile = constraints.maxWidth < 600;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [

            /// 🔹 TÍTULO
            _seccion("SOAT y Tecnomecánica"),

            const SizedBox(height: 10),

            isMobile
                ? Column(
              children: _contenidoSoatTecno(),
            )
                : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 2,
                  child: Column(
                    children: _contenidoSoatTecno(),
                  ),
                ),
                const SizedBox(width: 40),
                Expanded(
                  child: _botonRunt(),
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  List<Widget> _contenidoSoatTecno() {
    return [

      _input("Número SOAT", "20_Numero_Soat"),

      _dateWithBadge(
        label: "Vigencia SOAT",
        key: "21_Vigencia_Soat",
        value: data["21_Vigencia_Soat"],
      ),
      const SizedBox(height: 10),

      _input("Número Tecnomecánica", "22_Numero_Tecno"),

      _dateWithBadge(
        label: "Vigencia Tecnomecánica",
        key: "23_Vigencia_Tecno",
        value: data["23_Vigencia_Tecno"],
      ),

    ];
  }

  Widget _botonRunt() {
    return SizedBox(
      height: 50,
      child: Container(
        margin: const EdgeInsets.only(top: 10),
        height: 50,
        child: ElevatedButton.icon(
          onPressed: () async {
            const url = 'https://www.runt.com.co/consultaCiudadana/#/consultaVehiculo';
            if (await canLaunch(url)) {
              await launch(url);
            }
          },
          style: ElevatedButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            backgroundColor: primary,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
          icon: const Icon(Icons.add_chart_sharp, color: Colors.white),
          label: const Text('Abrir pagina RUNT', style: TextStyle(color: blanco)),
        ),
      ),
    );
  }

  Widget _dateWithBadge({
    required String label,
    required String key,
    required String? value,
  }) {
    final controller = TextEditingController(
      text: data[key] ?? "",
    );

    final isError = campoVacio(key);

    Future<void> pickDate() async {
      final picked = await showDatePicker(
        context: context,
        initialDate: DateTime.now(),
        firstDate: DateTime(2000),
        lastDate: DateTime(2100),
        locale: const Locale('es', 'CO'),
      );

      if (picked != null) {
        final formatted = DateFormat('dd/MM/yyyy').format(picked);

        setState(() {
          data[key] = formatted;
        });

        await FirebaseFirestore.instance
            .collection("Drivers")
            .doc(data["driverId"])
            .collection("vehiculos")
            .doc(data["id"])
            .update({key: formatted});
      }
    }

    return Row(
      children: [
        Expanded(
          child: TextField(
            controller: controller,
            readOnly: true,
            onTap: pickDate,
            decoration: InputDecoration(
              labelText: label,
              labelStyle: TextStyle(
                color: isError ? Colors.red : null,
              ),
              suffixIcon: const Icon(Icons.calendar_month),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              enabledBorder: OutlineInputBorder(
                borderSide: BorderSide(
                  color: isError ? Colors.red : Colors.grey,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        badgeVigencia(fechaBd: value),
      ],
    );
  }

  Future<void> _seleccionarFecha(String key) async {

    DateTime initialDate = DateTime.now();

    if (data[key] != null && data[key].toString().isNotEmpty) {
      try {
        initialDate = DateTime.parse(data[key]);
      } catch (_) {}
    }

    final picked = await showDatePicker(
      context: context,
      initialDate: initialDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );

    if (picked != null) {
      setState(() {
        data[key] = DateFormat('dd/MM/yyyy').format(picked);
      });
    }
  }

  /// ✏️ INPUT ERROR
  Widget _inputError(String campo) {
    final labelBonito = nombresCampos[campo] ?? campo;
    final opciones = opcionesErrores[campo] ?? [];

    /// 🔥 BLINDA EL MAP (evita null y tipos raros)
    if (errores[campo] == null || errores[campo] is! List<String>) {
      errores[campo] = [];
    }

    final lista = errores[campo]!;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      child: Card(
        surfaceTintColor: Colors.white,
        elevation: 2,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [

              /// 🔴 TÍTULO
              Row(
                children: [
                  const Icon(Icons.warning_amber_rounded, color: Colors.red),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      labelBonito,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 10),

              /// ✅ OPCIONES
              ...opciones.map((opcion) {
                final seleccionado = lista.contains(opcion);

                return CheckboxListTile(
                  value: seleccionado,
                  title: Text(opcion),
                  controlAffinity: ListTileControlAffinity.leading,
                  contentPadding: EdgeInsets.zero,
                  dense: true, // 🔥 más compacto
                  onChanged: (value) {
                    setState(() {
                      if (value == true) {
                        if (!lista.contains(opcion)) {
                          lista.add(opcion);
                        }
                      } else {
                        lista.remove(opcion);
                      }
                    });
                  },
                );
              }).toList(),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> rechazarDocumento(
      String driverId,
      String placa,
      String campoFoto,
      ) async {

    /// 🔥 MAPEO DE CAMPOS
    final campoEstado = campoFoto == "foto_tarjeta_propiedad_delantera"
        ? "27_Tarjeta_Propiedad_Delantera_foto"
        : "28_Tarjeta_Propiedad_Trasera_foto";

    /// 🔥 ERRORES SOLO DE ESTE CAMPO
    final erroresCampo = errores[campoFoto] ?? [];

    if (erroresCampo.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Debes seleccionar al menos un error")),
      );
      return;
    }

    /// 🔥 UPDATE LIMPIO
    await FirebaseFirestore.instance
        .collection("Drivers")
        .doc(driverId)
        .collection("vehiculos")
        .doc(placa)
        .update({

      /// 🔴 SOLO ESTE DOCUMENTO
      campoEstado: "rechazada",

      /// 🔴 SOLO ESTE ERROR
      "errores.$campoFoto": erroresCampo,

      /// 🔴 ESTADO GENERAL
      "estado_documentos": "rechazado",
    });

    Navigator.pop(context);
  }


  /// ✅ APROBAR
  Future<void> aprobar(String driverId, String placa) async {

    // 🔥 VALIDAR FOTOS APROBADAS
    final fotoDelantera = data["27_Tarjeta_Propiedad_Delantera_foto"];
    final fotoTrasera = data["28_Tarjeta_Propiedad_Trasera_foto"];

    if (fotoDelantera != "aprobada" || fotoTrasera != "aprobada") {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("Debes aprobar ambas fotos antes de aprobar el vehículo"),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    final faltantes = validarCamposVehiculo();

    if (faltantes.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text("Faltan campos: ${faltantes.join(", ")}"),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    if (_hayErroresSeleccionados()) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("Debes quitar los errores antes de aprobar"),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    /// ✅ APRUEBA SOLO SI TODO ESTÁ BIEN
    await FirebaseFirestore.instance
        .collection("Drivers")
        .doc(driverId)
        .collection("vehiculos")
        .doc(placa)
        .update({

      "estado_documentos": "aprobado",
      "errores": {},

      /// 🔥 NUEVO: APROBAR CADA FOTO
      "27_Tarjeta_Propiedad_Delantera_foto": "aprobada",
      "28_Tarjeta_Propiedad_Trasera_foto": "aprobada",
    });

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text("✅ Vehículo aprobado correctamente"),
        backgroundColor: Colors.green,
      ),
    );

    Navigator.pop(context);
  }

  Future<void> aprobarFoto(String driverId, String placa, String campoFoto) async {

    String campoEstado = "";

    if (campoFoto == "foto_tarjeta_propiedad_delantera") {
      campoEstado = "27_Tarjeta_Propiedad_Delantera_foto";
    } else if (campoFoto == "foto_tarjeta_propiedad_trasera") {
      campoEstado = "28_Tarjeta_Propiedad_Trasera_foto";
    }

    await FirebaseFirestore.instance
        .collection("Drivers")
        .doc(driverId)
        .collection("vehiculos")
        .doc(placa)
        .update({

      /// 🔥 aprobar SOLO esa foto
      campoEstado: "aprobada",

      /// 🔥 eliminar error solo de esa foto
      "errores.$campoFoto": FieldValue.delete(),

    });
    setState(() {
      errores.remove(campoFoto);
    });

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text("Foto aprobada correctamente"),
        backgroundColor: Colors.green,
      ),
    );
  }

  Future<bool> puedeActivarseConductor(Driver driver, List vehiculos) async {

    /// 🔥 1. validar datos personales
    bool datosOk =
        driver.the29FotoPerfil == "aceptada" &&
            driver.the25CedulaDelanteraFoto == "aceptada" &&
            driver.the26CedulaTraseraFoto == "aceptada" &&
            driver.the05FechaExpedicionDocumento.isNotEmpty &&
            driver.the08FechaNacimiento.isNotEmpty &&
            driver.the09Genero.isNotEmpty &&
            driver.licenciaCategoria.isNotEmpty &&
            driver.licenciaVigencia.isNotEmpty;

    /// 🔥 2. validar vehículos
    bool tieneVehiculoAprobado = vehiculos.any((v) {
      return v["estado_documentos"] == "aprobado";
    });

    return datosOk && tieneVehiculoAprobado;
  }

  DateTime? _parseFecha(String? s) {
    if (s == null || s.isEmpty) return null;

    try {
      return DateFormat('dd/MM/yyyy').parseStrict(s);
    } catch (_) {
      return null;
    }
  }



  Color _colorEstado(String estado) {
    switch (estado) {
      case "vencido":
        return Colors.red;
      case "porVencer":
        return Colors.orange;
      case "vigente":
        return Colors.green;
      default:
        return Colors.grey;
    }
  }

  Widget badgeVigencia({
    required String? fechaBd,
  }) {
    final fechaVence = vencimientoDiaAntesDesdeBD(fechaBd);
    final info = calcularEstadoVigencia(fechaVence);

    final color = _colorEstadoVigencia(info.estado);

    final fechaStr = fechaVence == null
        ? ""
        : DateFormat('dd/MM/yyyy').format(fechaVence);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withOpacity(0.1),
        border: Border.all(color: color, width: 1.5),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        fechaStr.isEmpty
            ? textoEstado(info)
            : "${textoEstado(info)} · $fechaStr",
        style: TextStyle(
          color: color,
          fontWeight: FontWeight.bold,
          fontSize: 12,
        ),
      ),
    );
  }



  Future<void> validarEstadoConductor(String driverId) async {
    final vehiculosSnapshot = await FirebaseFirestore.instance
        .collection('Drivers')
        .doc(driverId)
        .collection('vehiculos')
        .get();

    bool tieneAprobado = vehiculosSnapshot.docs.any((doc) {
      final data = doc.data();
      return data["estado_documentos"] == "aprobado";
    });

    await FirebaseFirestore.instance
        .collection('Drivers')
        .doc(driverId)
        .update({
      "the00_is_active": tieneAprobado,
    });

    print("🔄 Conductor actualizado: activo = $tieneAprobado");
  }


}

enum VigenciaEstado { sinFecha, vencido, porVencer, vigente }

class VigenciaInfo {
  final VigenciaEstado estado;
  final int? diasRestantes;
  final DateTime? fechaVence;

  VigenciaInfo(this.estado, this.diasRestantes, this.fechaVence);
}

DateTime? parseFechaCO(String? s) {
  if (s == null) return null;
  final t = s.trim();
  if (t.isEmpty) return null;
  try {
    return DateFormat('dd/MM/yyyy').parseStrict(t);
  } catch (_) {
    return null;
  }
}

DateTime? vencimientoDiaAntesDesdeBD(String? fechaBd) {
  final f = parseFechaCO(fechaBd);
  if (f == null) return null;
  return DateTime(f.year, f.month, f.day).subtract(const Duration(days: 1));
}

VigenciaInfo calcularEstadoVigencia(DateTime? fechaVence, {int diasAlerta = 30}) {
  if (fechaVence == null) return VigenciaInfo(VigenciaEstado.sinFecha, null, null);

  final now = DateTime.now();
  final hoy = DateTime(now.year, now.month, now.day);
  final vence = DateTime(fechaVence.year, fechaVence.month, fechaVence.day);

  final diff = vence.difference(hoy).inDays;

  if (diff < 0) return VigenciaInfo(VigenciaEstado.vencido, diff, fechaVence);
  if (diff <= diasAlerta) return VigenciaInfo(VigenciaEstado.porVencer, diff, fechaVence);
  return VigenciaInfo(VigenciaEstado.vigente, diff, fechaVence);
}

String textoEstado(VigenciaInfo info) {
  switch (info.estado) {
    case VigenciaEstado.sinFecha:
      return "Sin fecha";
    case VigenciaEstado.vencido:
      return "Vencido (${info.diasRestantes!.abs()} días)";
    case VigenciaEstado.porVencer:
      return "Por vencer (${info.diasRestantes} días)";
    case VigenciaEstado.vigente:
      return "Vigente";
  }
}

Color _colorEstadoVigencia(VigenciaEstado e) {
  switch (e) {
    case VigenciaEstado.vencido:
      return Colors.red;
    case VigenciaEstado.porVencer:
      return Colors.orange;
    case VigenciaEstado.vigente:
      return Colors.green;
    case VigenciaEstado.sinFecha:
      return Colors.grey;
  }
}
class _FloatingImageViewer extends StatefulWidget {
  final String imageUrl;

  const _FloatingImageViewer({required this.imageUrl});

  @override
  State<_FloatingImageViewer> createState() => _FloatingImageViewerState();
}

class _FloatingImageViewerState extends State<_FloatingImageViewer> {
  double top = 100;
  double left = 80;

  double width = 350;
  double height = 450;

  double rotation = 0;

  Offset lastPosition = Offset.zero;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [

        /// 🔲 Fondo
        GestureDetector(
          onTap: () => Navigator.pop(context),
          child: Container(color: Colors.transparent),
        ),

        /// 🪟 Ventana flotante
        Positioned(
          top: top,
          left: left,
          child: GestureDetector(
            onPanStart: (details) {
              lastPosition = details.globalPosition;
            },
            onPanUpdate: (details) {
              setState(() {
                left += details.globalPosition.dx - lastPosition.dx;
                top += details.globalPosition.dy - lastPosition.dy;
                lastPosition = details.globalPosition;
              });
            },
            child: Material(
              elevation: 12,
              borderRadius: BorderRadius.circular(12),
              child: Container(
                width: width,
                height: height,
                decoration: BoxDecoration(
                  color: Colors.black,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  children: [

                    /// 🔝 BARRA CONTROL
                    Container(
                      height: 40,
                      decoration: const BoxDecoration(
                        color: Colors.black87,
                        borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
                      ),
                      child: Row(
                        children: [

                          /// 🔄 ROTAR
                          IconButton(
                            icon: const Icon(Icons.rotate_right, color: Colors.white),
                            onPressed: () {
                              setState(() {
                                rotation += 0.25;
                              });
                            },
                          ),

                          /// ➕ AGRANDAR
                          IconButton(
                            icon: const Icon(Icons.open_in_full, color: Colors.white),
                            onPressed: () {
                              setState(() {
                                width += 50;
                                height += 50;
                              });
                            },
                          ),

                          /// ➖ REDUCIR
                          IconButton(
                            icon: const Icon(Icons.close_fullscreen, color: Colors.white),
                            onPressed: () {
                              setState(() {
                                width = (width - 50).clamp(250, 900);
                                height = (height - 50).clamp(250, 900);
                              });
                            },
                          ),

                          const Spacer(),

                          /// ❌ CERRAR
                          IconButton(
                            icon: const Icon(Icons.close, color: Colors.white),
                            onPressed: () => Navigator.pop(context),
                          ),
                        ],
                      ),
                    ),

                    /// 🖼️ IMAGEN
                    Expanded(
                      child: InteractiveViewer(
                        minScale: 0.5,
                        maxScale: 5,
                        child: Center(
                          child: Transform.rotate(
                            angle: rotation * 3.1416 * 2,
                            child: Image.network(widget.imageUrl),
                          ),
                        ),
                      ),
                    ),

                    /// 🔽 REDIMENSIONAR CON DRAG
                    GestureDetector(
                      onPanUpdate: (details) {
                        setState(() {
                          width += details.delta.dx;
                          height += details.delta.dy;

                          width = width.clamp(250, 900);
                          height = height.clamp(250, 900);
                        });
                      },
                      child: Container(
                        height: 25,
                        alignment: Alignment.bottomRight,
                        padding: const EdgeInsets.all(5),
                        child: const Icon(Icons.drag_handle, color: Colors.white54),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}