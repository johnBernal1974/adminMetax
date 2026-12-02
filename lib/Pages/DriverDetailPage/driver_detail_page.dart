import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../common/main_layout.dart';
import '../../models/conductor_model.dart';
import '../../models/operador_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/driver_provider.dart';
import '../../providers/operador_provider.dart';
import '../../src/color.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:intl/intl.dart';
import 'package:cloud_functions/cloud_functions.dart';


class DriverDetailPage extends StatefulWidget {
  Driver driver;
  DriverDetailPage({Key? key, required this.driver}) : super(key: key);


  @override
  State<DriverDetailPage> createState() => _DriverDetailPageState();
}


class _DriverDetailPageState extends State<DriverDetailPage> {
  final DriverProvider _driverProvider = DriverProvider();
  bool isDocumentodeidentidadVisible = false;
  bool isDocumentosVehiculoVisible = false;
  bool isSoatTecnoVisible = false;
  bool isComunicacionNotificacionesVisible = false;
  bool isRecargaVisible = false;
  bool isLicenciaisible = false;
  String? selectedTipoDocumento;
  String? selectedGenero;
  String? selectedMarca;
  String? selectedModelo;
  String? selectedColor;
  String? selectedTipoServicio;
  String? selectedTipoVehiculo;
  String? selectedcategoriaLicencia;
  int nuevaRecarga = 0;
  String? rol;
  String? nameOperador;
  String? apellidosOperador;
  String? phoneNumber;
  double _progress = 0;
  late InAppWebViewController inAppWebViewController;
  bool isRecargasvisible = false;
  double averageRating = 0.0;
  final Map<String, TextEditingController> _controllers = {};
  final Map<String, FocusNode> _focusNodes = {};

  List<Map<String, dynamic>> vehiculos = [];

  final FirebaseFunctions _functions = FirebaseFunctions.instanceFor(region: 'us-central1');



  Operador? operador;
  final OperadorProvider _operadorProvider = OperadorProvider();
  final MyAuthProvider _authProvider = MyAuthProvider();

  @override
  void initState() {
    super.initState();

    selectedTipoDocumento = widget.driver.the04TipoDocumento;
    selectedGenero = widget.driver.the09Genero;
    selectedcategoriaLicencia = widget.driver.licenciaCategoria;
    _initAllControllers();

    getClientRatings();
    getOperadorInfo();

    getVehiculos();
  }

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    for (final f in _focusNodes.values) {
      f.dispose();
    }
    super.dispose();
  }

  List<String> faltantesVehiculo(Map vehiculo) {
    List<String> faltantes = [];

    if ((vehiculo["20_Numero_Soat"] ?? "").toString().isEmpty) {
      faltantes.add("SOAT");
    }

    if ((vehiculo["21_Vigencia_Soat"] ?? "").toString().isEmpty) {
      faltantes.add("Vigencia SOAT");
    }

    if ((vehiculo["22_Numero_Tecno"] ?? "").toString().isEmpty) {
      faltantes.add("Tecnomecánica");
    }

    if ((vehiculo["23_Vigencia_Tecno"] ?? "").toString().isEmpty) {
      faltantes.add("Vigencia Tecno");
    }

    if ((vehiculo["foto_tarjeta_propiedad_delantera"] ?? "").toString().isEmpty) {
      faltantes.add("Foto delantera");
    }

    if ((vehiculo["foto_tarjeta_propiedad_trasera"] ?? "").toString().isEmpty) {
      faltantes.add("Foto trasera");
    }

    return faltantes;
  }

  //selector de fecha reutilizable

  Widget _buildDateField({
    required String label,
    required String key,
    required String initialValue,
  }) {
    final controller = _controllers[key] ??= TextEditingController(text: initialValue);
    final focusNode = _focusNodes[key] ??= FocusNode();

    // Parser para tu formato dd/MM/yyyy
    DateTime? _parse(String s) {
      final t = s.trim();
      if (t.isEmpty) return null;
      try {
        return DateFormat('dd/MM/yyyy').parseStrict(t);
      } catch (_) {
        return null;
      }
    }

    Future<void> _pickDate() async {
      // Cierra teclado si lo hubiera
      FocusScope.of(context).unfocus();

      final now = DateTime.now();
      final current = _parse(controller.text);

      final picked = await showDatePicker(
        context: context,
        initialDate: current ?? now,
        firstDate: DateTime(1900),
        lastDate: DateTime(now.year + 30),
        helpText: label,
        locale: const Locale('es', 'CO'),
      );

      if (picked == null) return;

      final formatted = DateFormat('dd/MM/yyyy').format(picked);

      // ✅ 1) actualiza el texto (para que no se borre)
      controller.text = formatted;

      // ✅ 2) guarda en Firestore
      await _saveField(key, formatted);

      // ✅ 3) sincroniza el objeto local driver
      _updateDriverLocal(key, formatted);

      if (mounted) setState(() {});
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8.0),
      child: TextField(
        controller: controller,
        focusNode: focusNode,
        readOnly: true,              // ✅ no editable manual
        onTap: _pickDate,            // ✅ abre calendario
        decoration: InputDecoration(
          labelText: label,
          suffixIcon: IconButton(
            icon: const Icon(Icons.calendar_month),
            onPressed: _pickDate,
          ),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
        ),
      ),
    );
  }

  Future<void> getVehiculos() async {
    final snapshot = await FirebaseFirestore.instance
        .collection('Drivers')
        .doc(widget.driver.id)
        .collection('vehiculos')
        .get();

    vehiculos = snapshot.docs.map((doc) {
      final data = doc.data();
      data["id"] = doc.id;
      return data;
    }).toList();

    if (mounted) setState(() {});
  }

  void _initController(String key, String? value) {
    _controllers[key] = TextEditingController(text: value ?? '');
    _focusNodes[key] = FocusNode();
  }

  void _initAllControllers() {
    _initController("01_Nombres", widget.driver.the01Nombres);
    _initController("02_Apellidos", widget.driver.the02Apellidos);
    _initController("03_Numero_Documento", widget.driver.the03NumeroDocumento);
    _initController("05_Fecha_Expedicion_Documento", widget.driver.the05FechaExpedicionDocumento);
    _initController("08_Fecha_Nacimiento", widget.driver.the08FechaNacimiento);
    _initController("licencia_vigencia", widget.driver.licenciaVigencia);

    // Enteros
    _initController("34_Nueva_Recarga", (widget.driver.the34NuevaRecarga ?? 0).toString());
  }

  Future<void> eliminarVehiculo({
    required String driverId,
    required String placa,
  }) async {

    await FirebaseFirestore.instance
        .collection("Drivers")
        .doc(driverId)
        .collection("vehiculos")
        .doc(placa)
        .delete();
  }

  Future<void> confirmarEliminarVehiculo(
      String driverId,
      String placa,
      ) async {

    final confirmar = await showDialog<bool>(
      context: context,
      builder: (_) {

        return AlertDialog(
          title: const Text("Eliminar vehículo"),
          content: Text(
            "¿Vas a borrar el vehículo de placa $placa?\n\nEsta acción no se puede deshacer.",
          ),
          actions: [

            TextButton(
              onPressed: () {
                Navigator.pop(context, false);
              },
              child: const Text("Cancelar"),
            ),

            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.red,
              ),
              onPressed: () {
                Navigator.pop(context, true);
              },
              child: const Text(
                "Eliminar",
                style: TextStyle(color: Colors.white),
              ),
            ),
          ],
        );
      },
    );

    if (confirmar != true) return;

    try {

      if (placa == widget.driver.vehiculoActivoId) {
        throw Exception(
          "No se puede eliminar el vehículo activo",
        );
      }

      await eliminarVehiculo(
        driverId: driverId,
        placa: placa,
      );

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            "Vehículo $placa eliminado",
          ),
        ),
      );

    } catch (e) {

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            "Error: $e",
          ),
        ),
      );
    }
  }


  Color getStatusColor() {
    if (widget.driver.verificacionStatus == "registrado"
    ) {
      return Colors.blueGrey;
    }
    else if (widget.driver.verificacionStatus == "foto_tomada") {
      return Colors.amber;
    }
    else if (widget.driver.verificacionStatus == 'Procesando') {
      return Colors.blueAccent;
    }
    else if (widget.driver.verificacionStatus == 'corregida') {
      return Colors.purple;
    }

    else if (widget.driver.verificacionStatus == 'activado') {
      return Colors.green;
    }
    else if (widget.driver.verificacionStatus == 'bloqueado') {
      return Colors.red.shade900;
    }
    else if (widget.driver.verificacionStatus == 'bloqueo_AJ') {
      return Colors.deepOrange;
    }
    else if (widget.driver.verificacionStatus == '') {
      return Colors.brown.shade900;
    }
    else {
      return Colors.grey;
    }
  }

  Color getStatusColorFotos(String fotoStatus) {
    switch (fotoStatus) {
      case "rechazada":
        return Colors.red;
      case "corregida":
        return Colors.purple;
      case "aceptada":
        return Colors.green;
      default:
        return Colors.grey;  // Por si acaso el estado es diferente o nulo
    }
  }

  // Método para convertir booleanos en "SI" o "NO"
  String boolToYesNo(bool value) {
    return value ? 'SI' : 'NO';
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot>(
      stream: FirebaseFirestore.instance
          .collection("Drivers")
          .doc(widget.driver.id)
          .snapshots(),
      builder: (context, snapshot) {

        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }

        final doc = snapshot.data!;
        final data = doc.data() as Map<String, dynamic>;

        final driver = Driver.fromJson(data);
        driver.id = doc.id;

        return MainLayout(
          pageTitle: obtenerRolParaTitulo(),
          content: SingleChildScrollView(
            padding: const EdgeInsets.all(7),
            child: Container(
              margin: const EdgeInsets.only(bottom: 100),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
                boxShadow: [
                  BoxShadow(
                    color: Colors.grey.withOpacity(0.5),
                    spreadRadius: 1,
                    blurRadius: 5,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 20),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [

                        /// 🔥 IMPORTANTE: PASAR DRIVER ACTUALIZADO
                        _encabezadoSeccion(driver),

                        const Divider(),

                        _seccionDatosGenerales(driver),

                        const Divider(),

                        _seccionDocumentosdeIdentidad(driver),

                        const Divider(),

                        _seccionLicencia(driver),

                        const Divider(),

                        _seccionVehiculos(driver),

                        const SizedBox(height: 50),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _seccionVehiculos(Driver driver) {
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection('Drivers')
          .doc(driver.id)
          .collection('vehiculos')
          .snapshots(),
      builder: (context, snapshot) {

        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }

        final vehiculos = snapshot.data!.docs.map((doc) {
          final data = doc.data() as Map<String, dynamic>;
          data["id"] = doc.id;
          return data;
        }).toList();

        return _buildVehiculosUI(vehiculos, driver);
      },
    );
  }

  Widget _buildVehiculosUI(List vehiculos, Driver driver) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 700),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildSectionTitle("Vehículos del conductor"),
            const SizedBox(height: 10),

            if (vehiculos.isEmpty)
              const Text("Este conductor no tiene vehículos registrados"),

            ...vehiculos.map((vehiculo) {

              final isActivo = vehiculo["id"] == driver.vehiculoActivoId;

              /// 🔥 ESTADO
              String estado = vehiculo["estado_documentos"] ?? "procesando";
              Color colorEstado;
              IconData iconoEstado;

              /// 🔥 estados de fotos
              String estadoDelantera =
              (vehiculo["27_Tarjeta_Propiedad_Delantera_foto"] ?? "").toString();

              String estadoTrasera =
              (vehiculo["28_Tarjeta_Propiedad_Trasera_foto"] ?? "").toString();

              bool hayCorregida =
                  estadoDelantera == "corregida" || estadoTrasera == "corregida";


              if (hayCorregida) {
                colorEstado = Colors.purple;
                iconoEstado = Icons.refresh;
                estado = "corregida";
              } else {
                switch (estado) {
                  case "aprobado":
                    colorEstado = Colors.green;
                    iconoEstado = Icons.check_circle;
                    break;

                  case "rechazado":
                    colorEstado = Colors.red;
                    iconoEstado = Icons.cancel;
                    break;

                  default:
                    colorEstado = Colors.orange;
                    iconoEstado = Icons.access_time;
                }
              }

              /// 🔥 FALTANTES
              final faltantes = faltantesVehiculo(vehiculo);
              final incompleto = faltantes.isNotEmpty;

              return InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () {
                  Navigator.pushNamed(
                    context,
                    "detalle_vehiculo_page",
                    arguments: VehiculoDetailArgs(
                      vehiculo: vehiculo,
                      driverId: widget.driver.id,
                    ),
                  );
                },
                child: Card(
                  color: Colors.white,
                  margin: const EdgeInsets.symmetric(vertical: 6),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(
                      color: colorEstado,
                      width: 2,
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    child: Row(
                      children: [

                        /// INFO
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [

                              Row(
                                children: [

                                  Expanded(
                                    child: Text(
                                      "Placa: ${vehiculo["18_Placa"] ?? ""}",
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 16,
                                      ),
                                    ),
                                  ),

                                  IconButton(
                                    icon: const Icon(
                                      Icons.delete_forever,
                                      color: Colors.red,
                                    ),
                                    tooltip: "Eliminar vehículo",
                                    onPressed: () {

                                      confirmarEliminarVehiculo(
                                        driver.id,
                                        vehiculo["id"],
                                      );

                                    },
                                  ),

                                  if (isActivo)
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color: Colors.green,
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: const Text(
                                        "ACTIVO",
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontSize: 10,
                                        ),
                                      ),
                                    ),
                                ],
                              ),

                              const SizedBox(height: 6),

                              Text("Marca: ${vehiculo["15_Marca"] ?? ""}"),
                              Text("Modelo: ${vehiculo["17_Modelo"] ?? ""}"),

                              /// 🔥 FALTANTES
                              if (incompleto) ...[
                                const SizedBox(height: 6),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 4,
                                  children: faltantes.map((f) {
                                    return Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                      decoration: BoxDecoration(
                                        color: Colors.red.withOpacity(0.1),
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(color: Colors.red),
                                      ),
                                      child: Text(
                                        "Falta $f",
                                        style: const TextStyle(
                                          color: Colors.red,
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    );
                                  }).toList(),
                                ),
                              ],
                            ],
                          ),
                        ),

                        /// ESTADO
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: colorEstado.withOpacity(0.1),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(iconoEstado, color: colorEstado, size: 18),
                              const SizedBox(width: 5),
                              Text(
                                estado.toUpperCase(),
                                style: TextStyle(
                                  color: colorEstado,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }).toList(),
          ],
        ),
      ),
    );
  }


  List<String> validarDriver(Driver driver) {
    List<String> faltantes = [];

    if (driver.the29FotoPerfil != "aceptada") {
      faltantes.add("Foto de perfil");
    }

    if (driver.the25CedulaDelanteraFoto != "aceptada") {
      faltantes.add("Cédula delantera");
    }

    if (driver.the26CedulaTraseraFoto != "aceptada") {
      faltantes.add("Cédula trasera");
    }

    if ((driver.the05FechaExpedicionDocumento ?? "").isEmpty) {
      faltantes.add("Fecha expedición documento");
    }

    if ((driver.the08FechaNacimiento ?? "").isEmpty) {
      faltantes.add("Fecha nacimiento");
    }

    if ((driver.the09Genero ?? "").isEmpty) {
      faltantes.add("Género");
    }

    if ((driver.licenciaCategoria ?? "").isEmpty) {
      faltantes.add("Categoría licencia");
    }

    if ((driver.licenciaVigencia ?? "").isEmpty) {
      faltantes.add("Vigencia licencia");
    }

    return faltantes;
  }


  Widget _encabezadoSeccion(Driver driver) {
    return LayoutBuilder(
      builder: (context, constraints) {
        double screenWidth = constraints.maxWidth;
        double fontSize = screenWidth < 600 ? 12.0 : 16.0;
        bool isMobile = screenWidth < 600;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (driver.the38EstaBloqueado == true)
              _buildBloqueadoBanner(isMobile),
            Text(
              driver.id, // ✅
              style: TextStyle(fontSize: fontSize),
            ),

            isMobile
                ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Column(
                  children: [
                    Text(
                      '${driver.the01Nombres} ${driver.the02Apellidos}', // ✅
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      driver.the10FechaRegistroTimestamp != null
                          ? 'Conductor desde: ${DateFormat('dd/MM/yyyy HH:mm').format(driver.the10FechaRegistroTimestamp!.toDate())}'
                          : (driver.the10FechaRegistroString != null &&
                          driver.the10FechaRegistroString!.isNotEmpty
                          ? 'Conductor desde: ${driver.the10FechaRegistroString}'
                          : 'Conductor desde: no disponible'),
                      style: TextStyle(fontSize: fontSize),
                    ),
                  ],
                ),

                Divider(),

                _buildInfoEstadoConductor(
                  'Conectado:',
                  driver.the00_is_active ?? false, // ✅
                  fontSize,
                ),

                _buildInfoEstadoConductor(
                  'Trabajando:',
                  driver.the00_is_working ?? false, // ✅
                  fontSize,
                ),

                _buildInfoRowHorizontal(
                  'Crédito disponible',
                  _formatearNumero(driver.the32SaldoRecarga), // ✅
                ),

                const SizedBox(height: 20),

                Container(
                  alignment: Alignment.center,
                  width: 200,
                  child: _buildVerificationStatus(driver, fontSize),
                ),
              ],
            )
                : Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${driver.the01Nombres} ${driver.the02Apellidos}', // ✅
                      style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      driver.the10FechaRegistroTimestamp != null
                          ? 'Conductor desde: ${DateFormat('dd/MM/yyyy HH:mm').format(driver.the10FechaRegistroTimestamp!.toDate())}'
                          : (driver.the10FechaRegistroString != null &&
                          driver.the10FechaRegistroString!.isNotEmpty
                          ? 'Conductor desde: ${driver.the10FechaRegistroString}'
                          : 'Conductor desde: no disponible'),
                      style: TextStyle(fontSize: fontSize),
                    ),
                  ],
                ),

                Column(
                  children: [
                    _buildInfoEstadoConductor(
                      'Conectado:',
                      driver.the00_is_active ?? false, // ✅
                      fontSize,
                    ),
                    _buildInfoEstadoConductor(
                      'Trabajando:',
                      driver.the00_is_working ?? false, // ✅
                      fontSize,
                    ),
                  ],
                ),

                _buildInfoRow(
                  'Crédito disponible',
                  _formatearNumero(driver.the32SaldoRecarga), // ✅
                ),


                _buildVerificationStatus(driver, fontSize),
              ],
            ),

            const SizedBox(height: 20),

            Align(
              alignment: Alignment.centerLeft,
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: 450,
                ),
                child: _buildTarjetaSuscripcion(driver),
              ),
            ),

          ],
        );
      },
    );
  }

  Widget _buildTarjetaSuscripcion(Driver driver) {
    final desde = driver.suscripcionDesde?.toDate();
    final hasta = driver.suscripcionHasta?.toDate();
    final ahora = DateTime.now();

    final vigente = desde != null &&
        hasta != null &&
        !ahora.isBefore(desde) &&
        ahora.isBefore(hasta);

    final String estado = vigente
        ? 'Vigente'
        : hasta == null
        ? 'Sin suscripción'
        : ahora.isBefore(hasta)
        ? 'Pendiente de inicio'
        : 'Vencida';

    final tipos = {
      'prueba': 'Periodo de prueba',
      'promocion': 'Promoción',
      'mensual': 'Mensual',
      'cortesia': 'Cortesía',
    };

    final tipo = tipos[driver.suscripcionTipo] ?? 'No asignada';

    final ultimoDia = hasta == null
        ? 'No asignado'
        : DateFormat('dd/MM/yyyy').format(
      hasta.toUtc().subtract(
        const Duration(hours: 5, days: 1),
      ),
    );

    final colorEstado = vigente ? Colors.green : Colors.orange;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Suscripción Meta X',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),

            const Divider(),

            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('Estado'),
                Text(
                  estado,
                  style: TextStyle(
                    color: colorEstado,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),

            const SizedBox(height: 12),

            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('Tipo de suscripción'),
                Text(tipo),
              ],
            ),

            const SizedBox(height: 12),

            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('Último día de vigencia'),
                Text(ultimoDia),
              ],
            ),
            if (isRecargasvisible &&
                driver.verificacionStatus == 'activado' &&
                !driver.the38EstaBloqueado) ...[

              const SizedBox(height: 20),

              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () {
                    _mostrarRegistroPagoSuscripcion(driver);
                  },
                  icon: const Icon(Icons.payments_outlined),
                  label: const Text('Registrar pago de suscripción'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Theme.of(context).primaryColor,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 10),

            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () {
                  showModalBottomSheet<void>(
                    context: context,
                    isScrollControlled: true,
                    useSafeArea: true,
                    constraints: const BoxConstraints(
                      maxWidth: 650,
                    ),
                    shape: const RoundedRectangleBorder(
                      borderRadius: BorderRadius.vertical(
                        top: Radius.circular(20),
                      ),
                    ),
                    builder: (context) {
                      return Padding(
                        padding: const EdgeInsets.all(12),
                        child: SingleChildScrollView(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 40,
                                height: 4,
                                decoration: BoxDecoration(
                                  color: Colors.grey,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),

                              const SizedBox(height: 12),

                              _buildHistorialSuscripciones(driver),

                              const SizedBox(height: 10),

                              TextButton(
                                onPressed: () => Navigator.pop(context),
                                child: const Text('Cerrar'),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  );
                },
                icon: const Icon(Icons.history),
                label: const Text('Historial de suscripciones'),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHistorialSuscripciones(Driver driver) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Historial de suscripciones',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),

            const Divider(),

            StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: FirebaseFirestore.instance
                  .collection('suscripciones_pagos')
                  .where('conductor_id', isEqualTo: driver.id)
                  .where('estado', isEqualTo: 'aplicado')
                  .snapshots(),

              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return const Text(
                    'No fue posible consultar el historial.',
                  );
                }

                if (!snapshot.hasData) {
                  return const Center(
                    child: CircularProgressIndicator(),
                  );
                }

                final registros = snapshot.data!.docs
                    .map((doc) => doc.data())
                    .toList();

                registros.sort((a, b) {
                  final fechaA = a['pagado_en'];
                  final fechaB = b['pagado_en'];

                  final tiempoA = fechaA is Timestamp
                      ? fechaA.millisecondsSinceEpoch
                      : 0;

                  final tiempoB = fechaB is Timestamp
                      ? fechaB.millisecondsSinceEpoch
                      : 0;

                  return tiempoB.compareTo(tiempoA);
                });

                if (registros.isEmpty) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 20),
                    child: Center(
                      child: Text(
                        'No tiene pagos de suscripciones registrados.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  );
                }

                return ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxHeight: 400,
                  ),
                  child: ListView.separated(
                    shrinkWrap: true,
                    padding: EdgeInsets.zero,
                    itemCount: registros.length,

                    separatorBuilder: (_, __) =>
                    const Divider(),

                    itemBuilder: (context, index) {
                      final registro = registros[index];

                      String formatearFecha(
                          dynamic valor, {
                            bool ultimoDia = false,
                            bool incluirHora = false,
                          }) {
                        if (valor is! Timestamp) {
                          return 'No disponible';
                        }

                        var fecha = valor.toDate().toUtc().subtract(
                          const Duration(hours: 5),
                        );

                        if (ultimoDia) {
                          fecha = fecha.subtract(
                            const Duration(days: 1),
                          );
                        }

                        return DateFormat(
                          incluirHora
                              ? 'dd/MM/yyyy hh:mm a'
                              : 'dd/MM/yyyy',
                        ).format(fecha);
                      }

                      final fechaTexto = formatearFecha(
                        registro['pagado_en'],
                        incluirHora: true,
                      );

                      final medios = {
                        'wompi': 'Wompi',
                        'nequi': 'Nequi',
                        'efectivo': 'Efectivo',
                        'credito': 'Crédito disponible',
                      };

                      final medio =
                          medios[registro['medio_pago']] ??
                              'No disponible';

                      final tipo = registro['tipo'] == 'promocion'
                          ? 'Promoción de lanzamiento'
                          : 'Suscripción mensual';

                      final valorPagado =
                          (registro['valor_pagado'] as num?)
                              ?.toInt() ?? 0;

                      final creditoAplicado =
                          (registro['credito_aplicado'] as num?)
                              ?.toInt() ?? 0;

                      final valorSuscripcion =
                          (registro['valor_suscripcion'] as num?)
                              ?.toInt() ?? 0;

                      final operador =
                      registro['operador_nombre']
                          ?.toString().trim();

                      final datosVigencia =
                      registro['vigencia_otorgada'];

                      final vigencia = datosVigencia is Map
                          ? datosVigencia
                          : <String, dynamic>{};

                      final medioTexto =
                      creditoAplicado > 0 &&
                          registro['medio_pago'] != 'credito'
                          ? '$medio + crédito'
                          : medio;

                      return ExpansionTile(
                        tilePadding: EdgeInsets.zero,
                        childrenPadding: const EdgeInsets.only(
                          bottom: 12,
                        ),

                        title: Text(
                          tipo,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),

                        subtitle: Text(
                          '$fechaTexto\n$medioTexto',
                          style: const TextStyle(fontSize: 12),
                        ),

                        trailing: Text(
                          _formatearNumero(valorPagado),
                          style: const TextStyle(
                            color: Colors.green,
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                        ),

                        children: [
                          _buildInfoRowHorizontal(
                            'Valor suscripción',
                            _formatearNumero(valorSuscripcion),
                          ),

                          _buildInfoRowHorizontal(
                            'Crédito aplicado',
                            _formatearNumero(creditoAplicado),
                          ),

                          _buildInfoRowHorizontal(
                            'Valor pagado',
                            _formatearNumero(valorPagado),
                          ),

                          _buildInfoRowHorizontal(
                            'Medio de pago',
                            medioTexto,
                          ),

                          if (operador != null &&
                              operador.isNotEmpty)
                            _buildInfoRowHorizontal(
                              'Operador',
                              operador,
                            ),

                          if (registro['referencia_comprobante'] != null)
                            _buildInfoRowHorizontal(
                              'Comprobante',
                              registro['referencia_comprobante']
                                  .toString(),
                            ),

                          const Divider(),

                          _buildInfoRowHorizontal(
                            'Periodo desde',
                            formatearFecha(
                              vigencia['vigente_desde'],
                            ),
                          ),

                          _buildInfoRowHorizontal(
                            'Último día de vigencia',
                            formatearFecha(
                              vigencia['vigente_hasta'],
                              ultimoDia: true,
                            ),
                          ),

                          const SizedBox(height: 12),

                          const Text(
                            'Pago aprobado',
                            style: TextStyle(
                              color: Colors.green,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _mostrarRegistroPagoSuscripcion(Driver driver) async {
    final formularioKey = GlobalKey<FormState>();

    final valorController = TextEditingController();
    final comprobanteController = TextEditingController();

    String medioPago = 'nequi';

    final ahora = DateTime.now().toUtc().subtract(
      const Duration(hours: 5),
    );

    DateTime fechaPago = DateTime(
      ahora.year,
      ahora.month,
      ahora.day,
    );

    TimeOfDay horaPago = TimeOfDay(
      hour: ahora.hour,
      minute: ahora.minute,
    );

    bool registrando = false;
    String? mensajeError;

    bool consultando = true;
    bool pagoDisponible = false;

    int valorSuscripcion = 0;
    int creditoDisponible = 0;
    int creditoAplicado = 0;
    int valorAPagar = 0;

    String tipoSuscripcion = '';
    String? errorConsulta;

    Future<void> consultarPago() async {
      consultando = true;
      pagoDisponible = false;
      errorConsulta = null;
      valorController.clear();

      try {
        final fechaRealPago = DateTime.utc(
          fechaPago.year,
          fechaPago.month,
          fechaPago.day,
          horaPago.hour,
          horaPago.minute,
        ).add(const Duration(hours: 5));

        final respuesta = await _functions
            .httpsCallable('registrarPagoManualSuscripcion')
            .call({
          'conductorId': driver.id,
          'fechaPago': fechaRealPago.toIso8601String(),
          'soloConsultar': true,
        });

        final datos = respuesta.data;

        pagoDisponible = datos['disponible'] == true;

        valorSuscripcion =
            (datos['valorSuscripcion'] as num).toInt();

        creditoDisponible =
            (datos['creditoDisponible'] as num).toInt();

        creditoAplicado =
            (datos['creditoAplicado'] as num).toInt();

        valorAPagar =
            (datos['valorAPagar'] as num).toInt();

        tipoSuscripcion = datos['tipo'] == 'promocion'
            ? 'Promoción'
            : 'Mensual';

        errorConsulta = datos['mensaje'] as String?;

        if (pagoDisponible) {
          valorController.text = valorAPagar.toString();
        }

      } on FirebaseFunctionsException catch (e) {
        errorConsulta = e.message ??
            'No fue posible consultar la suscripción.';
      } catch (e) {
        errorConsulta =
        'No fue posible consultar el valor a pagar.';
      } finally {
        consultando = false;
      }
    }

    try {
      await consultarPago();

      if (!mounted) return;

      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) {
          return StatefulBuilder(
            builder: (context, setDialogState) {
              return PopScope(
                canPop: !registrando && !consultando,
                child: AlertDialog(
                  title: const Text(
                    'Registrar pago de suscripción',
                  ),
                  content: SizedBox(
                    width: 450,
                    child: SingleChildScrollView(
                      child: Form(
                        key: formularioKey,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment:
                          CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${driver.the01Nombres} '
                                  '${driver.the02Apellidos}',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 17,
                              ),
                            ),

                            const SizedBox(height: 8),

                            const Divider(height: 24),

                            if (consultando)
                              const Center(
                                child: CircularProgressIndicator(),
                              )
                            else if (errorConsulta != null)
                              Text(
                                errorConsulta!,
                                style: const TextStyle(
                                  color: Colors.orange,
                                  fontWeight: FontWeight.bold,
                                ),
                              )
                            else ...[
                                _buildInfoRowHorizontal(
                                  'Tipo de suscripción',
                                  tipoSuscripcion,
                                ),

                                _buildInfoRowHorizontal(
                                  'Valor de la suscripción',
                                  _formatearNumero(valorSuscripcion),
                                ),

                                _buildInfoRowHorizontal(
                                  'Crédito disponible',
                                  _formatearNumero(creditoDisponible),
                                ),

                                _buildInfoRowHorizontal(
                                  'Crédito aplicado',
                                  _formatearNumero(creditoAplicado),
                                ),

                                const Divider(),

                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    const Text(
                                      'Total a pagar',
                                      style: TextStyle(
                                        fontSize: 18,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    Text(
                                      _formatearNumero(valorAPagar),
                                      style: const TextStyle(
                                        fontSize: 22,
                                        color: Colors.green,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ],
                                ),
                              ],

                            const Divider(height: 30),

                            DropdownButtonFormField<String>(
                              value: medioPago,
                              decoration: const InputDecoration(
                                labelText: 'Medio de pago',
                                border: OutlineInputBorder(),
                              ),
                              items: const [
                                DropdownMenuItem(
                                  value: 'nequi',
                                  child: Text('Nequi'),
                                ),
                                DropdownMenuItem(
                                  value: 'efectivo',
                                  child: Text('Efectivo'),
                                ),
                              ],
                              onChanged: registrando
                                  ? null
                                  : (valor) {
                                if (valor != null) {
                                  setDialogState(() {
                                    medioPago = valor;
                                  });
                                }
                              },
                            ),

                            const SizedBox(height: 16),

                            TextFormField(
                              controller: valorController,
                              enabled: !registrando,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'Valor recibido',
                                prefixText: '\$ ',
                                border: OutlineInputBorder(),
                              ),
                              validator: (valor) {
                                final monto = int.tryParse(
                                  valor?.trim() ?? '',
                                );

                                if (monto == null || monto <= 0) {
                                  return 'Ingresa un valor válido';
                                }

                                if (monto != valorAPagar) {
                                  return 'El valor debe coincidir con el total a pagar';
                                }

                                return null;
                              },
                            ),

                            const SizedBox(height: 16),

                            TextFormField(
                              controller: comprobanteController,
                              enabled: !registrando,
                              maxLength: 100,
                              decoration: InputDecoration(
                                labelText: medioPago == 'nequi'
                                    ? 'Referencia del comprobante'
                                    : 'Número de recibo',
                                border: const OutlineInputBorder(),
                              ),
                              validator: (valor) {
                                if (valor == null ||
                                    valor.trim().isEmpty) {
                                  return 'Este campo es obligatorio';
                                }

                                return null;
                              },
                            ),

                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: const Icon(
                                Icons.calendar_today,
                              ),
                              title: const Text('Fecha real del pago'),
                              subtitle: Text(
                                DateFormat('dd/MM/yyyy')
                                    .format(fechaPago),
                              ),
                              onTap: registrando || consultando
                                  ? null
                                  : () async {
                                final seleccion =
                                await showDatePicker(
                                  context: context,
                                  initialDate: fechaPago,
                                  firstDate: DateTime(2026, 11, 28),
                                  lastDate: DateTime(
                                    ahora.year,
                                    ahora.month,
                                    ahora.day,
                                  ),
                                );

                                if (seleccion != null &&
                                    context.mounted) {
                                  setDialogState(() {
                                    fechaPago = seleccion;
                                    consultando = true;
                                  });

                                  await consultarPago();

                                  if (!context.mounted) return;

                                  setDialogState(() {});
                                }
                              },
                            ),

                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: const Icon(Icons.access_time),
                              title: const Text('Hora del pago'),
                              subtitle: Text(
                                horaPago.format(context),
                              ),
                              onTap: registrando || consultando
                                  ? null
                                  : () async {
                                final seleccion =
                                await showTimePicker(
                                  context: context,
                                  initialTime: horaPago,
                                );

                                if (seleccion != null &&
                                    context.mounted) {
                                  setDialogState(() {
                                    horaPago = seleccion;
                                    consultando = true;
                                  });

                                  await consultarPago();

                                  if (!context.mounted) return;

                                  setDialogState(() {});
                                }
                              },
                            ),

                            const Divider(),

                            const Text(
                              'Verifica que el dinero haya sido recibido '
                                  'antes de registrar el pago. '
                                  'El sistema calculará el crédito aplicado '
                                  'y la vigencia correspondiente.',
                              style: TextStyle(fontSize: 13),
                            ),

                            if (mensajeError != null) ...[
                              const SizedBox(height: 16),
                              Text(
                                mensajeError!,
                                style: const TextStyle(
                                  color: Colors.red,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                  actions: [
                    TextButton(
                      onPressed: registrando || consultando
                          ? null
                          : () => Navigator.pop(dialogContext),
                      child: const Text('Cancelar'),
                    ),

                    ElevatedButton(
                      onPressed: registrando || consultando || !pagoDisponible
                          ? null
                          : () async {
                        if (!formularioKey.currentState!
                            .validate()) {
                          return;
                        }

                        final fechaRealPago = DateTime.utc(
                          fechaPago.year,
                          fechaPago.month,
                          fechaPago.day,
                          horaPago.hour,
                          horaPago.minute,
                        ).add(const Duration(hours: 5));

                        if (fechaRealPago.isAfter(
                          DateTime.now().toUtc(),
                        )) {
                          setDialogState(() {
                            mensajeError =
                            'La fecha del pago no puede '
                                'ser futura.';
                          });
                          return;
                        }

                        setDialogState(() {
                          registrando = true;
                          mensajeError = null;
                        });

                        try {
                          final respuesta = await _functions
                              .httpsCallable(
                            'registrarPagoManualSuscripcion',
                          )
                              .call({
                            'conductorId': driver.id,
                            'medioPago': medioPago,
                            'referenciaComprobante':
                            comprobanteController.text.trim(),
                            'valorPagado': int.parse(
                              valorController.text.trim(),
                            ),
                            'fechaPago':
                            fechaRealPago.toIso8601String(),
                          });

                          if (respuesta.data['aplicado'] != true) {
                            throw Exception(
                              'El pago no fue aplicado.',
                            );
                          }

                          if (!dialogContext.mounted) return;

                          final yaAplicado =
                              respuesta.data['yaAplicado'] == true;

                          Navigator.pop(dialogContext);

                          if (!mounted) return;

                          ScaffoldMessenger.of(this.context)
                              .showSnackBar(
                            SnackBar(
                              backgroundColor: Colors.green,
                              content: Text(
                                yaAplicado
                                    ? 'Este pago ya estaba registrado.'
                                    : 'Pago registrado correctamente.',
                              ),
                            ),
                          );
                        } on FirebaseFunctionsException catch (e) {
                          if (!dialogContext.mounted) return;

                          setDialogState(() {
                            registrando = false;
                            mensajeError = e.message ??
                                'No fue posible registrar el pago.';
                          });
                        } catch (e) {
                          if (!dialogContext.mounted) return;

                          setDialogState(() {
                            registrando = false;
                            mensajeError =
                            'No se pudo confirmar el registro.';
                          });
                        }
                      },
                      child: registrando
                          ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                        ),
                      )
                          : const Text('Registrar pago'),
                    ),
                  ],
                ),
              );
            },
          );
        },
      );
    } finally {
      valorController.dispose();
      comprobanteController.dispose();
    }
  }

  Widget _buildBloqueadoBanner(bool isMobile) {

    return Container(

      width: double.infinity,

      margin: const EdgeInsets.only(
        top: 14,
        bottom: 20,
      ),

      padding: EdgeInsets.symmetric(
        horizontal: isMobile ? 14 : 18,
        vertical: isMobile ? 14 : 18,
      ),

      decoration: BoxDecoration(

        color: Colors.red.withOpacity(0.08),

        borderRadius: BorderRadius.circular(18),

        border: Border.all(
          color: Colors.red,
          width: 1.5,
        ),

        boxShadow: [
          BoxShadow(
            color: Colors.red.withOpacity(0.08),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),

      child: Row(

        children: [

          Container(

            padding: const EdgeInsets.all(10),

            decoration: BoxDecoration(

              color: Colors.red.withOpacity(0.12),

              shape: BoxShape.circle,
            ),

            child: Icon(

              Icons.block_rounded,

              color: Colors.red.shade700,

              size: isMobile ? 28 : 34,
            ),
          ),

          const SizedBox(width: 16),

          Expanded(

            child: Column(

              crossAxisAlignment:
              CrossAxisAlignment.start,

              children: [

                Text(

                  'CONDUCTOR BLOQUEADO',

                  style: TextStyle(

                    color: Colors.red.shade800,

                    fontWeight: FontWeight.w900,

                    fontSize:
                    isMobile ? 16 : 19,

                    letterSpacing: 0.4,
                  ),
                ),

                const SizedBox(height: 4),

                Text(

                  'Este conductor actualmente '
                      'no puede iniciar sesión '
                      'ni recibir servicios.',

                  style: TextStyle(

                    color: Colors.red.shade700,

                    fontWeight: FontWeight.w600,

                    fontSize:
                    isMobile ? 12 : 14,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _seccionDatosGenerales(Driver driver) {
    return LayoutBuilder(
      builder: (context, constraints) {
        double screenWidth = constraints.maxWidth;
        double fontSize = screenWidth < 600 ? 12.0 : 16.0;
        bool isMobile = screenWidth < 600;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _buildSectionTitle('Datos Generales'),
                botonesComunicacion(context),
              ],
            ),

            if (isMobile) Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildInfoColumns(driver), // ✅

                const SizedBox(height: 25),

                _buildActionButtonRow(context), // (no usa driver directamente)

                const SizedBox(height: 25),

                Row(
                  children: [
                    _buildPhotoStack(driver), // ✅
                    const SizedBox(width: 25),
                    _buildButtonRowAceptarRechazarFotoPerfil(context),
                  ],
                ),
                const SizedBox(height: 15),
                ComentariosAdminWidget(
                  driverId: widget.driver.id,
                  nombreOperador: "${nameOperador ?? ''} ${apellidosOperador ?? ''}".trim(),
                ),
              ],
            ) else Row(
              mainAxisAlignment: MainAxisAlignment.start,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Column(
                  children: [
                    _buildPhotoStack(driver), // ✅
                    const SizedBox(height: 30),
                    _buildButtonRowAceptarRechazarFotoPerfil(context),
                  ],
                ),

                const SizedBox(width: 50),

                _buildInfoColumns(driver), // ✅

                const SizedBox(width: 150),

                _buildActionButtonColumn(context),
                const SizedBox(width: 20),
                Expanded(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 400), // 🔥 ancho máximo
                      child: ComentariosAdminWidget(
                        driverId: widget.driver.id,
                        nombreOperador:
                        "${nameOperador ?? ''} ${apellidosOperador ?? ''}".trim(),
                      ),
                    ),
                  ),
                ),
              ],
            ),

            const SizedBox(height: 20),
          ],
        );
      },
    );
  }

  Widget _seccionDocumentosdeIdentidad(Driver driver){
    return LayoutBuilder(
      builder: (context, constraints){
        double screenWidth = constraints.maxWidth;
        // Define el tamaño de la letra según el ancho de la pantalla
        double fontSize = screenWidth < 600 ? 12.0 : 16.0;

        // Define si es móvil o no
        bool isMobile = screenWidth < 600;
        return Column(
          children: [
            isMobile ?
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    GestureDetector(
                        onTap: () {
                          setState(() {
                            isDocumentodeidentidadVisible = !isDocumentodeidentidadVisible;
                          });
                        },
                        child: _buildSectionTitle('Documento de identidad')),

                    IconButton(
                      onPressed: () {
                        setState(() {
                          isDocumentodeidentidadVisible = !isDocumentodeidentidadVisible;
                        });
                      },
                      icon: Icon(
                        isDocumentodeidentidadVisible ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down,
                        size: 30,
                      ),
                    ),
                  ],
                ),
                Visibility(
                  visible: isDocumentodeidentidadVisible,
                  child: Column(
                    children: [
                      Column(
                        mainAxisAlignment: MainAxisAlignment.start,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                         Column(
                              children: [
                                Stack(
                                  clipBehavior: Clip.none,  // Permitir que los elementos dentro del Stack se dibujen fuera de sus límites
                                  children: [
                                    _buildDocumentPhoto("Cédula parte delantera", driver.fotoCedulaDelantera),
                                    Positioned(
                                      top: -10,  // Ajusta la posición vertical para que el círculo no quede recortado
                                      right: -10,  // Ajusta la posición horizontal para que el círculo no quede recortado
                                      child: Container(
                                        width: 20,
                                        height: 20,
                                        decoration: BoxDecoration(
                                          color: getStatusColorFotos(driver.the25CedulaDelanteraFoto),
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                _buildTextField(driver.the01Nombres, 'Nombres', "01_Nombres"),
                                _buildTextField(driver.the02Apellidos, 'Apellidos', "02_Apellidos"),
                                _dropTipoDocumento (),
                                _buildTextField(driver.the03NumeroDocumento, 'Número de Documento', "03_Numero_Documento"),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.end,
                                  children: [
                                    SizedBox(
                                      height: 30,
                                      width: 30,
                                      child: ElevatedButton(
                                        onPressed: () {
                                          _showConfirmationFotoCedulaDelantera(context, "¿Aceptar la foto del documento de identidad en su parte delantera?", "aceptada");
                                        },
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: Colors.green,
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(10),
                                          ),
                                          padding: EdgeInsets.zero, // Ajuste para eliminar cualquier padding interno
                                        ),
                                        child: const Center(
                                          child: Icon(Icons.check_circle, color: Colors.white, size: 20), // Ajusta el tamaño del icono según sea necesario
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 25),
                                    SizedBox(
                                      height: 30,
                                      width: 30,
                                      child: ElevatedButton(
                                        onPressed: () {
                                          _showConfirmationFotoCedulaDelantera(
                                            context,
                                            "¿Está seguro de rechazar la foto del documento en su parte delantera?",
                                            "rechazada",
                                          );
                                        },
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: Colors.red,
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(10),
                                          ),
                                          padding: EdgeInsets.zero, // Ajuste para eliminar cualquier padding interno
                                        ),
                                        child: const Center(
                                          child: Icon(Icons.block, color: Colors.white, size: 20), // Ajusta el tamaño del icono según sea necesario
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 25),
                                Row(
                                  children: [
                                    SizedBox(
                                      height: 40,
                                      width: 40,
                                      child: ElevatedButton(
                                        onPressed: () {
                                          Navigator.pushNamed(context, "antecedentes_page");

                                        },
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: primary,
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(10),
                                          ),
                                          padding: EdgeInsets.zero, // Ajuste para eliminar cualquier padding interno
                                        ),
                                        child: const Center(
                                          child: Icon(Icons.add_chart_sharp, color: Colors.white, size: 30), // Ajusta el tamaño del icono según sea necesario
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 25),
                                    SizedBox(
                                      height: 40,
                                      width: 40,
                                      child: ElevatedButton(
                                        onPressed: () {

                                        },
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: Colors.red,
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(10),
                                          ),
                                          padding: EdgeInsets.zero, // Ajuste para eliminar cualquier padding interno
                                        ),
                                        child: const Center(
                                          child: Icon(Icons.person_off, color: Colors.white, size: 30), // Ajusta el tamaño del icono según sea necesario
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),

                          const SizedBox(height: 20),
                          Divider(),// Espacio entre columnas
                          const SizedBox(height: 20),
                          Column(
                              children: [
                                Stack(
                                  clipBehavior: Clip.none,  // Permitir que los elementos dentro del Stack se dibujen fuera de sus límites
                                  children: [
                                    _buildDocumentPhoto("Cédula parte trasera", driver.fotoCedulaTrasera),
                                    Positioned(
                                      top: -10,  // Ajusta la posición vertical para que el círculo no quede recortado
                                      right: -10,  // Ajusta la posición horizontal para que el círculo no quede recortado
                                      child: Container(
                                        width: 20,
                                        height: 20,
                                        decoration: BoxDecoration(
                                          color: getStatusColorFotos(driver.the26CedulaTraseraFoto),
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),

                                _buildDateField(
                                  label: 'Fecha de expedición',
                                  key: '05_Fecha_Expedicion_Documento',
                                  initialValue: driver.the05FechaExpedicionDocumento,
                                ),
                                _buildDateField(
                                  label: 'Fecha de nacimiento',
                                  key: '08_Fecha_Nacimiento',
                                  initialValue: driver.the08FechaNacimiento,
                                ),
                                _dropGenero(),
                                const SizedBox(height: 30),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.end,
                                  children: [
                                    SizedBox(
                                      height: 30,
                                      width: 30,
                                      child: ElevatedButton(
                                        onPressed: () {
                                          _showConfirmationFotoCedulaTrasera(context, "¿Aceptar la foto del documento de identidad en su parte trasera?", "aceptada");
                                        },
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: Colors.green,
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(10),
                                          ),
                                          padding: EdgeInsets.zero, // Ajuste para eliminar cualquier padding interno
                                        ),
                                        child: const Center(
                                          child: Icon(Icons.check_circle, color: Colors.white, size: 20), // Ajusta el tamaño del icono según sea necesario
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 25),
                                    SizedBox(
                                      height: 30,
                                      width: 30,
                                      child: ElevatedButton(
                                        onPressed: () {
                                          _showConfirmationFotoCedulaTrasera(
                                            context,
                                            "¿Está seguro de rechazar la foto del documento en su parte trasera?",
                                            "rechazada",
                                          );
                                        },
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: Colors.red,
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(10),
                                          ),
                                          padding: EdgeInsets.zero, // Ajuste para eliminar cualquier padding interno
                                        ),
                                        child: const Center(
                                          child: Icon(Icons.block, color: Colors.white, size: 20), // Ajusta el tamaño del icono según sea necesario
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 30),
                              ],
                            ),
                        ],
                      ),

                    ],
                  ),
                ),
              ],
            ) : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    GestureDetector(
                        onTap: () {
                          setState(() {
                            isDocumentodeidentidadVisible = !isDocumentodeidentidadVisible;
                          });
                        },
                        child: _buildSectionTitle('Documento de identidad')),

                    IconButton(
                      onPressed: () {
                        setState(() {
                          isDocumentodeidentidadVisible = !isDocumentodeidentidadVisible;
                        });
                      },
                      icon: Icon(
                        isDocumentodeidentidadVisible ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down,
                        size: 30,
                      ),
                    ),
                  ],
                ),
                Visibility(
                  visible: isDocumentodeidentidadVisible,
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.start,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              children: [
                                Stack(
                                  clipBehavior: Clip.none,  // Permitir que los elementos dentro del Stack se dibujen fuera de sus límites
                                  children: [
                                    _buildDocumentPhoto("Cédula parte delantera", driver.fotoCedulaDelantera),
                                    Positioned(
                                      top: -10,  // Ajusta la posición vertical para que el círculo no quede recortado
                                      right: -10,  // Ajusta la posición horizontal para que el círculo no quede recortado
                                      child: Container(
                                        width: 20,
                                        height: 20,
                                        decoration: BoxDecoration(
                                          color: getStatusColorFotos(driver.the25CedulaDelanteraFoto),
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                _buildTextField(driver.the01Nombres, 'Nombres', "01_Nombres"),
                                _buildTextField(driver.the02Apellidos, 'Apellidos', "02_Apellidos"),
                                _dropTipoDocumento (),
                                _buildTextField(driver.the03NumeroDocumento, 'Número de Documento', "03_Numero_Documento"),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.start,
                                  children: [
                                    SizedBox(
                                      height: 30,
                                      width: 30,
                                      child: ElevatedButton(
                                        onPressed: () {
                                          _showConfirmationFotoCedulaDelantera(context, "¿Aceptar la foto del documento de identidad en su parte delantera?", "aceptada");
                                        },
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: Colors.green,
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(10),
                                          ),
                                          padding: EdgeInsets.zero, // Ajuste para eliminar cualquier padding interno
                                        ),
                                        child: const Center(
                                          child: Icon(Icons.check_circle, color: Colors.white, size: 20), // Ajusta el tamaño del icono según sea necesario
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 25),
                                    SizedBox(
                                      height: 30,
                                      width: 30,
                                      child: ElevatedButton(
                                        onPressed: () {
                                          _showConfirmationFotoCedulaDelantera(
                                              context, "¿Está seguro de rechazar la foto del documento en su parte delantera?", "rechazada");

                                        },
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: Colors.red,
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(10),
                                          ),
                                          padding: EdgeInsets.zero, // Ajuste para eliminar cualquier padding interno
                                        ),
                                        child: const Center(
                                          child: Icon(Icons.block, color: Colors.white, size: 20), // Ajusta el tamaño del icono según sea necesario
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 20), // Espacio entre columnas
                          Expanded(
                            child: Column(
                              children: [
                                Stack(
                                  clipBehavior: Clip.none,  // Permitir que los elementos dentro del Stack se dibujen fuera de sus límites
                                  children: [
                                    _buildDocumentPhoto("Cédula parte trasera", driver.fotoCedulaTrasera),
                                    Positioned(
                                      top: -10,  // Ajusta la posición vertical para que el círculo no quede recortado
                                      right: -10,  // Ajusta la posición horizontal para que el círculo no quede recortado
                                      child: Container(
                                        width: 20,
                                        height: 20,
                                        decoration: BoxDecoration(
                                          color: getStatusColorFotos(driver.the26CedulaTraseraFoto),
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),

                                _buildDateField(
                                  label: 'Fecha de expedición',
                                  key: '05_Fecha_Expedicion_Documento',
                                  initialValue: driver.the05FechaExpedicionDocumento,
                                ),
                                _buildDateField(
                                  label: 'Fecha de nacimiento',
                                  key: '08_Fecha_Nacimiento',
                                  initialValue: driver.the08FechaNacimiento,
                                ),

                                _dropGenero(),
                                const SizedBox(height: 30),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.end,
                                  children: [
                                    SizedBox(
                                      height: 30,
                                      width: 30,
                                      child: ElevatedButton(
                                        onPressed: () {
                                          _showConfirmationFotoCedulaTrasera(context, "¿Aceptar la foto del documento de identidad en su parte trasera?", "aceptada");
                                        },
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: Colors.green,
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(10),
                                          ),
                                          padding: EdgeInsets.zero, // Ajuste para eliminar cualquier padding interno
                                        ),
                                        child: const Center(
                                          child: Icon(Icons.check_circle, color: Colors.white, size: 20), // Ajusta el tamaño del icono según sea necesario
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 25),
                                    SizedBox(
                                      height: 30,
                                      width: 30,
                                      child: ElevatedButton(
                                        onPressed: () {
                                          _showConfirmationFotoCedulaTrasera(
                                              context, "¿Está seguro de rechazar la foto del documento en su parte trasera?", "rechazada");
                                        },
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: Colors.red,
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(10),
                                          ),
                                          padding: EdgeInsets.zero, // Ajuste para eliminar cualquier padding interno
                                        ),
                                        child: const Center(
                                          child: Icon(Icons.block, color: Colors.white, size: 20), // Ajusta el tamaño del icono según sea necesario
                                        ),
                                      ),
                                    ),
                                  ],
                                ),

                                const SizedBox(height: 50),
                              ],
                            ),
                          ),
                        ],
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          Container(
                            margin: EdgeInsets.symmetric(vertical: 20),
                            height: 50, // Altura del botón
                            child: ElevatedButton.icon(
                              onPressed: () async {
                                const url = 'https://antecedentes.policia.gov.co:7005/WebJudicial/';
                                if (await canLaunch(url)) {
                                  await launch(url);
                                } else {
                                  throw 'Could not launch $url';
                                }
                              },
                              style: ElevatedButton.styleFrom(
                                padding: EdgeInsets.symmetric(horizontal: 20), backgroundColor: primary, // Color de fondo del botón
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                textStyle: const TextStyle(fontSize: 16),
                              ),
                              icon: const Icon(Icons.add_chart_sharp, color: Colors.white), // Icono de Correo
                              label: const Text('Antecedentes', style: TextStyle( color: blanco)),
                            ),
                          ),
                          Container(
                            margin: const EdgeInsets.symmetric(vertical: 20),
                            height: 50, // Altura del botón
                            child: ElevatedButton.icon(
                              onPressed: () {
                                _showConfirmationBloqueoAJ(context, "¿Está seguro de bloquear el conductor por AJ?", "bloqueo_AJ");

                              },
                              style: ElevatedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(horizontal: 20), backgroundColor: Colors.redAccent, // Color de fondo del botón
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                textStyle: const TextStyle(fontSize: 16),
                              ),
                              icon: const Icon(Icons.cancel, color: Colors.white), // Icono de Correo
                              label: const Text('Bloqueo AJ', style: TextStyle( color: blanco)),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        );
      }
    );
  }


  Widget _seccionLicencia(Driver driver) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final screenWidth = constraints.maxWidth;
        final isMobile = screenWidth < 600;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                GestureDetector(
                  onTap: () => setState(() => isLicenciaisible = !isLicenciaisible),
                  child: _buildSectionTitle('Licencia de conducción'),
                ),
                IconButton(
                  onPressed: () => setState(() => isLicenciaisible = !isLicenciaisible),
                  icon: Icon(
                    isLicenciaisible ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down,
                    size: 30,
                  ),
                ),
              ],
            ),

            Visibility(
              visible: isLicenciaisible,
              child: isMobile
                  ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _dropCategoriaLicencia(),

                  /// ✅ FECHA + BADGE
                  Row(
                    children: [
                      Expanded(
                        child: _buildDateField(
                          label: 'Vigencia Licencia (fecha BD)',
                          key: 'licencia_vigencia',
                          initialValue: driver.licenciaVigencia, // ✅
                        ),
                      ),
                      const SizedBox(width: 10),
                      badgeVigencia(
                        fechaBd: driver.licenciaVigencia, // ✅
                        calcularVence: vencimientoDiaAntesDesdeBD,
                        diasAlerta: 30,
                      ),
                    ],
                  ),

                  const SizedBox(height: 20),

                  SizedBox(
                    height: 50,
                    child: ElevatedButton.icon(
                      onPressed: () async {
                        const url = 'https://portalpublico.runt.gov.co/#/consulta-ciudadano-documento/consulta/consulta-ciudadano-documento';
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
                      label: const Text('Abrir página RUNT Conductores', style: TextStyle(color: blanco)),
                    ),
                  ),

                  const SizedBox(height: 30),
                ],
              )
                  : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  /// IZQUIERDA
                  Expanded(
                    flex: 2,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _dropCategoriaLicencia(),

                        Row(
                          children: [
                            Expanded(
                              child: _buildDateField(
                                label: 'Vigencia Licencia (fecha BD)',
                                key: 'licencia_vigencia',
                                initialValue: driver.licenciaVigencia, // ✅
                              ),
                            ),
                            const SizedBox(width: 10),
                            badgeVigencia(
                              fechaBd: driver.licenciaVigencia, // ✅
                              calcularVence: vencimientoDiaAntesDesdeBD,
                              diasAlerta: 30,
                            ),
                          ],
                        ),

                        const SizedBox(height: 20),
                      ],
                    ),
                  ),

                  const SizedBox(width: 60),

                  /// DERECHA
                  Expanded(
                    flex: 1,
                    child: Container(
                      margin: const EdgeInsets.only(top: 10),
                      height: 50,
                      child: ElevatedButton.icon(
                        onPressed: () async {
                          const url = 'https://portalpublico.runt.gov.co/#/consulta-ciudadano-documento/consulta/consulta-ciudadano-documento';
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
                        label: const Text('Abrir página RUNT Conductores', style: TextStyle(color: blanco)),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _seccionComunicacionNotificaciones(){
    return LayoutBuilder(
      builder: (context, constraints) {
        double screenWidth = constraints.maxWidth;
        // Define el tamaño de la letra según el ancho de la pantalla
        double fontSize = screenWidth < 600 ? 12.0 : 16.0;

        // Define si es móvil o no
        bool isMobile = screenWidth < 600;

        return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  GestureDetector(
                      onTap: (){
                        setState(() {
                          isComunicacionNotificacionesVisible = !isComunicacionNotificacionesVisible;
                        });
                      },
                      child: _buildSectionTitle('Activación y notificaciones')),
                  IconButton(
                    onPressed: () {
                      setState(() {
                        isComunicacionNotificacionesVisible = !isComunicacionNotificacionesVisible;
                      });
                    },
                    icon: Icon(
                      isComunicacionNotificacionesVisible ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down,
                      size: 30,
                    ),
                  ),
                ],
              ),
              Visibility(
                visible: isComunicacionNotificacionesVisible,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      flex: 1,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SizedBox(height: 30),
                          Row(
                            children: [
                              SizedBox(
                                height: 50,
                                child: ElevatedButton.icon(
                                  onPressed: () {
                                    // Lógica para informar activación por WhatsApp
                                  },
                                  style: ElevatedButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(horizontal: 20),
                                    backgroundColor: Colors.green,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    textStyle: const TextStyle(fontSize: 12),
                                  ),
                                  icon: const Icon(Icons.message, color: Colors.white, size: 14,),
                                  label: const Text('WhatsApp', style: TextStyle(color: Colors.white)),
                                ),
                              ),
                              const SizedBox(width: 30),
                              SizedBox(
                                height: 50,
                                child: ElevatedButton.icon(
                                  onPressed: () {
                                    // Lógica para informar activación por Mail
                                  },
                                  style: ElevatedButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(horizontal: 20),
                                    backgroundColor: Colors.red,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    textStyle: const TextStyle(fontSize: 12),
                                  ),
                                  icon: const Icon(Icons.email, color: Colors.white, size: 14,),
                                  label: const Text('EMail', style: TextStyle(color: Colors.white)),
                                ),
                              ),
                            ],
                          ),

                          const SizedBox(height: 30),
                          const TextField(
                            decoration: InputDecoration(
                              labelText: 'Mensaje de Notificación',
                              border: OutlineInputBorder(),
                            ),
                          ),
                          const SizedBox(height: 20),
                          SizedBox(
                            height: 50,
                            child: ElevatedButton.icon(
                              onPressed: () {
                                // Lógica para enviar notificación directa
                              },
                              style: ElevatedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(horizontal: 20),
                                backgroundColor: Theme.of(context).primaryColor,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                textStyle: const TextStyle(fontSize: 12),
                              ),
                              icon: const Icon(Icons.send, color: Colors.white, size: 14,),
                              label: const Text('Notificación', style: TextStyle(color: Colors.white)),
                            ),
                          ),
                          const SizedBox(height: 20),
                        ],
                      ),
                    ),
                    const SizedBox(width: 30),
                  ],
                ),
              ),
            ],
          );

      },
    );
  }


  void getOperadorInfo() async {
    var user = _authProvider.getUser();
    if (user != null) {
      operador = await _operadorProvider.getById(user.uid);
      if (operador != null) {
        rol = operador?.the20Rol;
        nameOperador =operador?.the01Nombres;
        apellidosOperador= operador?.the02Apellidos;
        if(rol == "Master" || rol == "Recarga Carros"){
          setState(() {
            isRecargasvisible = true;
          });
        }
      }
    }
    print('Datos del operador ***************************************** $rol, $nameOperador , $apellidosOperador');
  }

  Widget botonesComunicacion (context){
    bool isMobile = !kIsWeb;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        GestureDetector(
          onTap: () async {

            try {

              showDialog(

                context: context,
                barrierDismissible: false,

                builder: (_) {

                  return const AlertDialog(

                    content: Row(

                      children: [

                        CircularProgressIndicator(),

                        SizedBox(width: 15),

                        Text(
                          "Enviando mensaje...",
                        ),
                      ],
                    ),
                  );
                },
              );

              final telefono =
                  widget.driver.the07Celular;

              final nombre =
                  "${widget.driver.the01Nombres} ${widget.driver.the02Apellidos}";

              /// 🔥 ASEGURAR CONVERSACIÓN
              await FirebaseFirestore.instance
                  .collection(
                  'whatsapp_conversations_metax')
                  .doc("57$telefono")
                  .set({

                "conversationId": "57$telefono",

                "nombre": nombre,

                "foto":
                widget.driver.image,

                "tipo": "Conductor",

                "lastMessageAt":
                Timestamp.now(),

              }, SetOptions(merge: true));

              /// 🔥 ENVIAR PLANTILLA
              final callable =
              FirebaseFunctions.instanceFor(
                region: 'us-central1',
              ).httpsCallable(
                'enviarInicioConversacion',
              );

              final response = await callable.call({

                "telefono": "57$telefono",

                "nombre":
                widget.driver.the01Nombres,

              });

              final wamid =
              response.data['messages'][0]['id'];

              /// 🔥 MENSAJE
              final mensaje =

                  "Hola ${widget.driver.the01Nombres}, este mensaje corresponde a una gestión relacionada con tu cuenta de conductor en Meta X.\n\n¿Nos puedes atender un momento?\n\nEquipo de Meta X";

              /// 🔥 GUARDAR MENSAJE
              await FirebaseFirestore.instance
                  .collection(
                  'whatsapp_messages_metax')
                  .add({

                "conversationId":
                "57$telefono",

                "text":
                mensaje,

                "from_me": true,

                "timestamp":
                Timestamp.now(),

                "tipo": "template",

                "status": "sent",

                "wamid": wamid,
              });

              /// 🔥 ACTUALIZAR CONVERSACIÓN
              await FirebaseFirestore.instance
                  .collection(
                  'whatsapp_conversations_metax')
                  .doc("57$telefono")
                  .update({

                "lastMessage":
                mensaje,

                "lastMessageAt":
                Timestamp.now(),

                "unread": 0,
              });

              if (context.mounted) {
                Navigator.pop(context);
              }

              ScaffoldMessenger.of(context)
                  .showSnackBar(

                const SnackBar(

                  backgroundColor:
                  Colors.green,

                  content: Text(
                    "✅ Plantilla enviada correctamente",
                  ),
                ),
              );

            } catch (e) {

              if (context.mounted) {
                Navigator.pop(context);
              }

              ScaffoldMessenger.of(context)
                  .showSnackBar(

                SnackBar(

                  backgroundColor:
                  Colors.red,

                  content: Text(
                    "❌ Error enviando plantilla: $e",
                  ),
                ),
              );
            }
          },
          child: Image.asset(
            'assets/icono_whatsapp.png', // Ruta de la imagen de WhatsApp
            width: 30,
            height: 30,
          ),
        ),
        const SizedBox(width: 20), // Espacio entre la imagen y el icono
        GestureDetector(
          onTap: () {
            makePhoneCall(widget.driver.the07Celular);
          },
          child: const Icon(
            Icons.phone,
            color: Colors.black, // Color del icono de llamada
            size: 30,
          ),
        ),
        Divider()
      ],
    );
  }

  Widget _buildButtonRowAceptarRechazarFotoPerfil(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        SizedBox(
          height: 30,
          width: 30,
          child: ElevatedButton(
            onPressed: () {
              _showConfirmationFotoPerfil(context, "¿Aceptar la foto de perfil?", "aceptada");
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.green,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              padding: EdgeInsets.zero, // Ajuste para eliminar cualquier padding interno
            ),
            child: const Center(
              child: Icon(Icons.check_circle, color: Colors.white, size: 20), // Ajusta el tamaño del icono según sea necesario
            ),
          ),
        ),
        const SizedBox(width: 35),
        SizedBox(
          height: 30,
          width: 30,
          child: ElevatedButton(
            onPressed: () {
              _showConfirmationFotoPerfil(
                context,
                "¿Está seguro de rechazar la foto de perfil?",
                "rechazada",
              );
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              padding: EdgeInsets.zero, // Ajuste para eliminar cualquier padding interno
            ),
            child: const Center(
              child: Icon(Icons.block, color: Colors.white, size: 20), // Ajusta el tamaño del icono según sea necesario
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPhotoStack(Driver driver) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        _buildPerfilPhoto(driver.image),
        Positioned(
          top: -10,
          right: -10,
          child: Container(
            width: 20,
            height: 20,
            decoration: BoxDecoration(
              color: getStatusColorFotos(driver.the29FotoPerfil),
              shape: BoxShape.circle,
            ),
          ),
        ),
      ],
    );
  }


  Widget _buildInfoColumns(Driver driver) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildInfoRowHorizontal('Fecha activación:', driver.the12FechaActivacion),
        _buildInfoRowHorizontal('Activador:', driver.the13NombreActivador),
        _buildInfoRowHorizontal('Email:', driver.the06Email),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Celular: ${driver.the07Celular}',
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.bold,
              ),
            ),
            if (rol == 'Master') ...[
              const SizedBox(width: 8),
              IconButton(
                tooltip: 'Cambiar celular',
                icon: const Icon(Icons.edit, color: Colors.blue, size: 20),
                onPressed: () => _cambiarCelularConductor(driver),
              ),
            ],
          ],
        ),
        _buildInfoRowHorizontalBold('Viajes:', driver.the30NumeroViajes.toString()),
        _buildInfoRowHorizontalIconoEstrella('Calificación:', averageRating.toStringAsFixed(1)),
        _buildInfoRowHorizontalIconocancel('Cancelaciones:', driver.the40NumeroCancelaciones.toString()),
      ],
    );
  }


  Future<void> _cambiarCelularConductor(Driver driver) async {
    final controller = TextEditingController();

    final nuevoCelular = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Cambiar celular del conductor'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Número actual: ${driver.the07Celular}'),
            const SizedBox(height: 16),
            TextField(
              controller: controller,
              keyboardType: TextInputType.phone,
              maxLength: 10,
              decoration: const InputDecoration(
                labelText: 'Nuevo número de celular',
                prefixText: '+57 ',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancelar'),
          ),
          ElevatedButton(
            onPressed: () {
              final numero = controller.text.trim();

              if (!RegExp(r'^3\d{9}$').hasMatch(numero)) {
                ScaffoldMessenger.of(dialogContext).showSnackBar(
                  const SnackBar(
                    content: Text(
                      'Ingresa un celular colombiano válido de 10 dígitos',
                    ),
                  ),
                );
                return;
              }

              Navigator.pop(dialogContext, numero);
            },
            child: const Text('Continuar'),
          ),
        ],
      ),
    );

    controller.dispose();

    if (!mounted || nuevoCelular == null) return;

    if (nuevoCelular == driver.the07Celular) {
      _showSnackBar(context, 'El número es igual al actual');
      return;
    }

    final confirmado = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Confirmar cambio'),
        content: Text(
          '¿Confirmas cambiar el celular de '
              '${driver.the01Nombres} ${driver.the02Apellidos}?\n\n'
              'Actual: ${driver.the07Celular}\n'
              'Nuevo: $nuevoCelular\n\n'
              'Se actualizarán Firebase Authentication y Firestore '
              'sin cambiar el UID del conductor.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Confirmar cambio'),
          ),
        ],
      ),
    );

    if (!mounted || confirmado != true) return;

    bool cargando = false;

    try {
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (_) => const AlertDialog(
          content: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(),
              SizedBox(width: 16),
              Text('Actualizando celular...'),
            ],
          ),
        ),
      );

      cargando = true;

      final resultado = await _functions
          .httpsCallable('cambiarCelularConductorAdmin')
          .call({
        'driverId': driver.id,
        'nuevoCelular': nuevoCelular,
      });

      if (!mounted) return;

      Navigator.of(context, rootNavigator: true).pop();
      cargando = false;

      if (resultado.data['ok'] == true) {
        setState(() {
          widget.driver.the07Celular = nuevoCelular;
          driver.the07Celular = nuevoCelular;
        });

        _showSnackBar(
          context,
          'Celular actualizado correctamente',
        );
      }
    } on FirebaseFunctionsException catch (e) {
      if (!mounted) return;

      if (cargando) {
        Navigator.of(context, rootNavigator: true).pop();
      }

      _showSnackBar(
        context,
        'Error al cambiar celular: ${e.message ?? e.code}',
      );
    } catch (e) {
      if (!mounted) return;

      if (cargando) {
        Navigator.of(context, rootNavigator: true).pop();
      }

      _showSnackBar(
        context,
        'No se pudo actualizar el celular: $e',
      );
    }
  }


  void getClientRatings() async {
    final driverId = widget.driver.id;  // Obtienes el ID del conductor

    try {
      final ratingsSnapshot = await FirebaseFirestore.instance
          .collection('Drivers')
          .doc(driverId)
          .collection('ratings')
          .get();

      if (ratingsSnapshot.docs.isNotEmpty) {
        double totalRating = 0;
        int ratingCount = ratingsSnapshot.docs.length;

        for (var doc in ratingsSnapshot.docs) {
          totalRating += doc['calificacion'];  // Asegúrate de que 'calificacion' esté en cada documento de la subcolección
        }

        // Calcular la calificación promedio
        setState(() {
          averageRating = totalRating / ratingCount;  // Guardar la calificación promedio
        });
      } else {
        setState(() {
          averageRating = 0.0;  // Si no hay calificaciones, asignar 0
        });
      }
    } catch (e) {
      setState(() {
        averageRating = 0.0;  // Si ocurre algún error, asignar 0
      });
      print("Error obteniendo calificaciones: $e");
    }
  }

  Widget _buildActionButtonColumn(BuildContext context) {
    return Column(
      children: [
        SizedBox(
          height: 40,
          child: ElevatedButton.icon(
            onPressed: () {
              _showConfirmationDialogBloquearusuario(context, "¿Está seguro de bloquear este conductor?", true);
            },
            style: ElevatedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              backgroundColor: Colors.red,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            icon: const Icon(Icons.block, color: Colors.white),
            label: const Text('BLOQUEAR', style: TextStyle(color: Colors.white, fontSize: 12)),
          ),
        ),

        const SizedBox(height: 30),

        SizedBox(
          height: 40,
          child: ElevatedButton.icon(
            onPressed: () {
              validarAntesDeActivar(context);
            },
            style: ElevatedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              backgroundColor: Colors.green,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            icon: const Icon(Icons.check_circle, color: Colors.white),
            label: const Text('ACTIVAR', style: TextStyle(color: Colors.white, fontSize: 12)),
          ),
        ),

        /// 🟠 NUEVO BOTÓN (SOLO AGREGADO)
        const SizedBox(height: 30),

        SizedBox(
          height: 40,
          child: ElevatedButton.icon(
            onPressed: () async {
              try {

                showDialog(
                  context: context,
                  barrierDismissible: false,
                  builder: (_) => const AlertDialog(
                    content: Row(
                      children: [
                        CircularProgressIndicator(),
                        SizedBox(width: 15),
                        Text("Enviando solicitud..."),
                      ],
                    ),
                  ),
                );

                final telefono = widget.driver.the07Celular;
                final nombre = widget.driver.the01Nombres;

                final functions = FirebaseFunctions.instanceFor(region: 'us-central1');

                await functions
                    .httpsCallable('enviarCorreccionDocumentos')
                    .call({
                  "telefono": telefono,
                  "nombre": nombre,
                });

                if (context.mounted) Navigator.pop(context);

                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text("📲 Solicitud de corrección enviada"),
                  ),
                );

              } catch (e) {

                if (context.mounted) Navigator.pop(context);

                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text("❌ Error: $e"),
                  ),
                );
              }
            },
            style: ElevatedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              backgroundColor: Colors.orange,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            icon: const Icon(Icons.warning, color: Colors.white),
            label: const Text(
              'SOLICITAR CORRECCIÓN FOTO DE PERFIL',
              style: TextStyle(color: Colors.white, fontSize: 12),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> validarAntesDeActivar(BuildContext context) async {


    /// 🔥 SI ESTÁ ACTIVADO Y NO BLOQUEADO
    if (
    widget.driver.verificacionStatus == "activado" &&
        widget.driver.the38EstaBloqueado != true
    ) {

      _showSnackBar(
        context,
        'El conductor ya está activado',
      );

      return;
    }

    /// 🔥 2. VALIDAR DRIVER
    final faltantesDriver = validarDriver(widget.driver);

    if (faltantesDriver.isNotEmpty) {
      _showSnackBar(
        context,
        "Faltan datos del conductor: ${faltantesDriver.join(", ")}",
      );
      return;
    }

    /// 🔥 3. VALIDAR VEHÍCULOS (REALTIME 🔥)
    final snapshot = await FirebaseFirestore.instance
        .collection("Drivers")
        .doc(widget.driver.id)
        .collection("vehiculos")
        .where("estado_documentos", isEqualTo: "aprobado")
        .limit(1)
        .get();

    final tieneVehiculo = snapshot.docs.isNotEmpty;

    if (!tieneVehiculo) {
      if(context.mounted){
        _showSnackBar(context, "Debe tener al menos un vehículo aprobado");
        return;
      }
    }

   if(context.mounted){
     _showConfirmationDialogActivarusuario(
       context,
       "¿Está seguro de activar este conductor?",
       false,
     );
   }
  }

  Widget _buildActionButtonRow(BuildContext context) {
    return Row(
      mainAxisAlignment:MainAxisAlignment.spaceEvenly ,
      children: [
        SizedBox(
          height: 40, // Altura del botón
          child: ElevatedButton.icon(
            onPressed: () {
              _showConfirmationDialogBloquearusuario(context, "¿Está seguro de bloquear este conductor?", true);
            },
            style: ElevatedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              backgroundColor: Colors.red, // Color de fondo del botón
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              textStyle: const TextStyle(fontSize: 16),
            ),
            icon: const Icon(Icons.block, color: Colors.white), // Icono de Correo
            label: const Text('BLOQUEAR', style: TextStyle(color: Colors.white, fontSize: 12)),
          ),
        ),
        const SizedBox(height: 30),
        SizedBox(
          height: 40, // Altura del botón
          child: ElevatedButton.icon(
            onPressed: () {
              validarAntesDeActivar(context);
            },
            style: ElevatedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              backgroundColor: Colors.green, // Color de fondo del botón
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              textStyle: const TextStyle(fontSize: 16),
            ),
            icon: const Icon(Icons.check_circle, color: Colors.white), // Icono de Correo
            label: const Text('ACTIVAR', style: TextStyle(color: Colors.white, fontSize: 12)),
          ),
        ),
      ],
    );
  }

  Widget _dropTipoDocumento() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Tipo de Documento', style: TextStyle(fontSize: 14)),
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                value: selectedTipoDocumento,
                items: const [
                  DropdownMenuItem(value: "", child: Text("")),
                  DropdownMenuItem(
                    value: "Cédula de Ciudadanía",
                    child: Text("Cédula de Ciudadanía"),
                  ),
                  DropdownMenuItem(
                    value: "Cédula de extranjería",
                    child: Text("Cédula de extranjería"),
                  ),
                  DropdownMenuItem(value: "Pasaporte", child: Text("Pasaporte")),
                ],
                onChanged: (value) {
                  setState(() {
                    selectedTipoDocumento = value;
                  });
                },
                decoration: InputDecoration(
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
            ),
            IconButton(
              icon: const Icon(Icons.save),
              onPressed: () async {
                final valueToSave = (selectedTipoDocumento ?? "").trim();

                await _saveField("04_Tipo_Documento", valueToSave);

                setState(() {
                  widget.driver.the04TipoDocumento = valueToSave;
                });
              },
            ),
          ],
        ),
        const SizedBox(height: 10),
      ],
    );
  }


  Widget _dropGenero() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Género', style: TextStyle(fontSize: 14)),
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                value: selectedGenero,
                items: const [
                  DropdownMenuItem(value: "", child: Text("")),
                  DropdownMenuItem(value: "Masculino", child: Text("Masculino")),
                  DropdownMenuItem(value: "Femenino", child: Text("Femenino")),
                  DropdownMenuItem(value: "Otro", child: Text("Otro")),
                ],
                onChanged: (value) {
                  setState(() {
                    selectedGenero = value;
                  });
                },
                decoration: InputDecoration(
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ),
            IconButton(
              icon: const Icon(Icons.save),
              onPressed: () async {
                final valueToSave = (selectedGenero ?? "").trim();

                await _saveField("09_Genero", valueToSave);

                setState(() {
                  widget.driver.the09Genero = valueToSave;
                });
              },
            ),
          ],
        ),
        const SizedBox(height: 10),
      ],
    );
  }


  Widget _dropCategoriaLicencia() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Categoría', style: TextStyle(fontSize: 14)),
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                value: selectedcategoriaLicencia,
                items: const [
                  DropdownMenuItem(value: "", child: Text("")),
                  DropdownMenuItem(value: "A1", child: Text("A1")),
                  DropdownMenuItem(value: "A2", child: Text("A2")),
                  DropdownMenuItem(value: "B1", child: Text("B1")),
                  DropdownMenuItem(value: "B2", child: Text("B2")),
                  DropdownMenuItem(value: "B3", child: Text("B3")),
                  DropdownMenuItem(value: "C1", child: Text("C1")),
                  DropdownMenuItem(value: "C2", child: Text("C2")),
                  DropdownMenuItem(value: "C3", child: Text("C3")),
                ],
                onChanged: (value) {
                  setState(() {
                    selectedcategoriaLicencia = value;
                  });
                },
                decoration: InputDecoration(
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ),
            IconButton(
              icon: const Icon(Icons.save),
              onPressed: () async {
                final valueToSave = (selectedcategoriaLicencia ?? "").trim();

                await _saveField("licencia_categoria", valueToSave);

                setState(() {
                  widget.driver.licenciaCategoria = valueToSave;
                });
              },
            ),
          ],
        ),
        const SizedBox(height: 10),
      ],
    );
  }


  Widget _buildTextField(String initialValue, String label, String key) {
    final controller = _controllers[key] ??= TextEditingController(text: initialValue);
    final focusNode = _focusNodes[key] ??= FocusNode();

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8.0),
      child: TextField(
        controller: controller,
        focusNode: focusNode,
        decoration: InputDecoration(
          labelText: label,
          suffixIcon: IconButton(
            icon: const Icon(Icons.save),
            onPressed: () async {
             _saveField(key, controller.text);

              // ✅ actualiza el modelo local para que la UI siempre refleje lo mismo
              _updateDriverLocal(key, controller.text);

              if (mounted) focusNode.unfocus();
            },
          ),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
        ),
      ),
    );
  }
  //new

  void _updateDriverLocal(String key, String value) {
    setState(() {
      switch (key) {
        case "01_Nombres":
          widget.driver.the01Nombres = value;
          break;
        case "02_Apellidos":
          widget.driver.the02Apellidos = value;
          break;
        case "03_Numero_Documento":
          widget.driver.the03NumeroDocumento = value;
          break;
        case "05_Fecha_Expedicion_Documento":
          widget.driver.the05FechaExpedicionDocumento = value;
          break;
        case "08_Fecha_Nacimiento":
          widget.driver.the08FechaNacimiento = value;
          break;

        case "licencia_vigencia":
          widget.driver.licenciaVigencia = value;
          break;
      }
    });
  }



  Future<bool> activarConductorEnFirestore() async {
    bool activado = false;

    try {
      // Mostrar diálogo de carga.
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (_) => const AlertDialog(
          content: Row(
            children: [
              CircularProgressIndicator(),
              SizedBox(width: 15),
              Text("Activando y enviando mensaje..."),
            ],
          ),
        ),
      );

      // Activar conductor y asignar prueba desde el backend.
      await _functions
          .httpsCallable('activarConductorConPrueba')
          .call({
        "conductorId": widget.driver.id,
      });

      activado = true;

      // Enviar WhatsApp.
      final telefono = widget.driver.the07Celular;
      final nombre = widget.driver.the01Nombres;

      await _functions
          .httpsCallable('enviarPlantillaActivacion')
          .call({
        "telefono": telefono,
        "nombre": nombre,
      });

      if (context.mounted) {
        Navigator.pop(context);

        _showSnackBar(
          context,
          '✅ Conductor activado y mensaje enviado',
        );
      }

      return true;

    } catch (e) {
      if (context.mounted) {
        Navigator.pop(context);

        if (activado) {
          _showSnackBar(
            context,
            '⚠️ Conductor activado, pero no se pudo enviar el mensaje',
          );
        } else {
          _showSnackBar(
            context,
            '❌ Error al activar conductor: ${e.toString()}',
          );
        }
      }

      return activado;
    }
  }

  bool tieneVehiculoAprobado(List vehiculos) {
    return vehiculos.any((v) => v["estado_documentos"] == "aprobado");
  }


  void bloquearUsuario(BuildContext context) {

    if (widget.driver.the38EstaBloqueado == true) {

      showDialog(
        context: context,
        builder: (BuildContext context) {
          return AlertDialog(
            title: const Text('Bloquear Conductor'),
            content: const Text('El conductor ya se encuentra bloqueado'),
            actions: <Widget>[
              TextButton(
                child: const Text('OK'),
                onPressed: () {
                  Navigator.of(context).pop();
                },
              ),
            ],
          );
        },
      );

      return;
    }

    showDialog(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: const Text('Bloquear Conductor'),
          content: const Text(
            '¿Está seguro de bloquear al conductor?',
          ),
          actions: <Widget>[

            TextButton(
              child: const Text('Bloquear'),
              onPressed: () async {

                /// 🔥 ACTUALIZAR DRIVER
                await FirebaseFirestore.instance
                    .collection('Drivers')
                    .doc(widget.driver.id)
                    .update({

                  "38_Esta_bloqueado": true,
                  "00_is_active": false,
                  "00_is_working": false,

                });

                /// 🔥 ELIMINAR LOCATION
                await FirebaseFirestore.instance
                    .collection('Locations')
                    .doc(widget.driver.id)
                    .delete();

                setState(() {

                  widget.driver.the38EstaBloqueado = true;
                  widget.driver.the00_is_active= false;
                  widget.driver.the00_is_working = false;

                });

                Navigator.of(context).pop();
              },
            ),

            TextButton(
              child: const Text('Cancelar'),
              onPressed: () {
                Navigator.of(context).pop();
              },
            ),
          ],
        );
      },
    );
  }

  String _formatearNumero(int valor) {
    final format = NumberFormat("#,###", "es_CO");
    return '\$ ${format.format(valor)}';
  }


  void _showConfirmationDialogActivarusuario(BuildContext context, String message, bool isBloquear) {
    showDialog(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: Text(message),
          actions: <Widget>[
            TextButton(
              child: const Text("No"),
              onPressed: () {
                Navigator.of(context).pop(); // Cerrar el diálogo
              },
            ),
            TextButton(
              child: const Text("Sí"),
              onPressed: () async {
                Navigator.of(context).pop(); // cerrar diálogo primero

                final activado = await activarConductorEnFirestore();

                if (!activado || !context.mounted) return;

                setState(() {
                  widget.driver.the38EstaBloqueado = false;
                  widget.driver.verificacionStatus = "activado";
                });
              },
            ),
          ],
        );
      },
    );
  }

  bool tieneErrores(Driver driver, List vehiculos) {

    /// 🔴 DRIVER
    if (driver.the29FotoPerfil == "rechazada" ||
        driver.the25CedulaDelanteraFoto == "rechazada" ||
        driver.the26CedulaTraseraFoto == "rechazada") {
      return true;
    }

    /// 🔴 VEHÍCULOS
    for (var v in vehiculos) {

      if (v["estado_documentos"] == "rechazado") return true;

      if (v["27_Tarjeta_Propiedad_Delantera_foto"] == "rechazada") return true;

      if (v["28_Tarjeta_Propiedad_Trasera_foto"] == "rechazada") return true;
    }

    return false;
  }

  Widget alertaCorreccionWidget(Driver driver) {
    return Positioned(
      top: 20,
      right: 20,
      child: Material(
        elevation: 8,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          width: 280,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.orange.shade50,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.orange),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [

              const Text(
                "⚠️ Documentos por corregir",
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                ),
              ),

              const SizedBox(height: 6),

              const Text(
                "Este conductor tiene documentos rechazados.",
                style: TextStyle(fontSize: 12),
              ),

              const SizedBox(height: 10),

              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () async {
                    await enviarCorreccion(driver);
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.orange,
                  ),
                  child: const Text("Informar corrección"),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> enviarCorreccion(Driver driver) async {
    try {

      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (_) => const AlertDialog(
          content: Row(
            children: [
              CircularProgressIndicator(),
              SizedBox(width: 15),
              Text("Enviando aviso..."),
            ],
          ),
        ),
      );

      await _functions.httpsCallable('enviarCorreccionDocumentos').call({
        "telefono": driver.the07Celular,
        "nombre": driver.the01Nombres,
      });

      if (context.mounted) Navigator.pop(context);

      _showSnackBar(context, "📲 Corrección informada");

    } catch (e) {

      if (context.mounted) Navigator.pop(context);

      _showSnackBar(context, "❌ Error: $e");
    }
  }

  void _showConfirmationDialogBloquearusuario(BuildContext context, String message, bool isBloquear) {
    showDialog(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: Text(message),
          actions: <Widget>[
            TextButton(
              child: const Text("No"),
              onPressed: () {
                Navigator.of(context).pop(); // Cerrar el diálogo
              },
            ),
            TextButton(
              child: const Text("Sí"),
              onPressed: () {
                Navigator.of(context).pop(); // Cerrar el diálogo
                bloquearUsuario(context); // Llama al método para activar el usuario

              },
            ),
          ],
        );
      },
    );
  }

  void _showConfirmationFotoPerfil(BuildContext context, String message, String isBloquear) {
    showDialog(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: Text(message),
          actions: <Widget>[
            TextButton(
              child: const Text("Sí"),
              onPressed: () {
                Navigator.of(context).pop(); // Cerrar el diálogo
                _saveField("29_Foto_perfil", isBloquear);
                setState(() {
                  widget.driver.the29FotoPerfil = isBloquear;
                });// Llama al método para guardar el campo
              },
            ),
          ],
        );
      },
    );
  }

  void _showConfirmationFotoCedulaDelantera(BuildContext context, String message, String isBloquear) {
    showDialog(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: Text(message),
          actions: <Widget>[

            TextButton(
              child: const Text("Sí"),
              onPressed: () {
                Navigator.of(context).pop(); // Cerrar el diálogo
                _saveField("25_Cedula_Delantera_foto", isBloquear); // Llama al método para guardar el campo
                setState(() {
                  widget.driver.the25CedulaDelanteraFoto = isBloquear;
                });
              },
            ),
          ],
        );
      },
    );
  }

  void _showConfirmationFotoCedulaTrasera(BuildContext context, String message, String isBloquear) {
    showDialog(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: Text(message),
          actions: <Widget>[

            TextButton(
              child: const Text("Sí"),
              onPressed: () {
                Navigator.of(context).pop(); // Cerrar el diálogo
                _saveField("26_Cedula_Trasera_foto", isBloquear); // Llama al método para guardar el campo
                setState(() {
                  widget.driver.the26CedulaTraseraFoto = isBloquear;
                });
              },
            ),
          ],
        );
      },
    );
  }



  void _showConfirmationBloqueoAJ(BuildContext context, String message, String isBloquear) {
    showDialog(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: Text(message),
          actions: <Widget>[

            TextButton(
              child: Text("Sí"),
              onPressed: () {
                Navigator.of(context).pop(); // Cerrar el diálogo
                _saveField("Verificacion_Status", isBloquear); // Llama al método para guardar el campo
                setState(() {
                  widget.driver.verificacionStatus= isBloquear;
                });
              },
            ),
          ],
        );
      },
    );
  }

  //// metodo para guardar los editfield enteros/////
  Future<void> _saveFieldEnteros(String key, String value) async {
    try {
      await FirebaseFirestore.instance
          .collection('Drivers')
          .doc(widget.driver.id)
          .update({key: int.parse(value)});
      print('Campo guardado exitosamente con key: $key y valor: $value');
    } catch (error) {
      print('Error al guardar campo con key: $key y valor: $value. Error: $error');
      throw error;
    }
  }

  Future<void> _saveField(String key, dynamic value) async {
    try {
      await FirebaseFirestore.instance
          .collection('Drivers')
          .doc(widget.driver.id)
          .update({key: value});

      if (context.mounted) {
        _showSnackBar(context, 'Actualización exitosa');
      }
    } catch (error) {
      if (context.mounted) {
        _showSnackBar(context, 'Error al actualizar: $error');
      }
    }
  }


  void _showSnackBar(BuildContext context, String message) {
    final snackBar = SnackBar(
      content: Text(message),
      duration: const Duration(seconds: 2),
    );
    ScaffoldMessenger.of(context).showSnackBar(snackBar);
  }

  String obtenerRolParaTitulo() {
    String rol = widget.driver.rol;
    if (rol == "moto") {
      return 'Motociclista: ${widget.driver.the01Nombres} ${widget.driver.the02Apellidos}';
    } else {
      return 'Conductor: ${widget.driver.the01Nombres} ${widget.driver.the02Apellidos}';
    }
  }



  Widget _buildVerificationStatus(Driver driver, double fontSize) {
    Color statusColor = getStatusColor();
    String statusText = '';

    if (driver.verificacionStatus == "registrado") {
      statusText = 'Registrado';
    } else if (driver.verificacionStatus == "foto_tomada") {
      statusText = 'Fotos faltantes';
    } else if (driver.verificacionStatus == 'Procesando') {
      statusText = 'Procesando';
    }
    else if (driver.verificacionStatus == 'corregida') {
      statusText = 'Corregida';
    }
    else if (driver.verificacionStatus == 'activado') {
      statusText = 'Activado';
    }
    else if (driver.verificacionStatus == 'bloqueado') {
      statusText = 'Bloqueado';
    }else if (driver.verificacionStatus == 'bloqueo_AJ') {
      statusText = 'BloqueoAJ';
    }

    else {
      statusText = 'En Espera';
    }

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: blanco,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: statusColor, width: 2)
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 10,
            backgroundColor: statusColor,
          ),
          const SizedBox(width: 8),
          Text(
            statusText,
            style: const TextStyle(
              color: negro,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
      child: Text(
        title,
        style: const TextStyle(fontWeight: FontWeight.bold),
      ),
    );
  }

  Widget _buildInfoRow(String label, String value ) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 0, vertical: 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 3),
          Text(value),
        ],
      ),
    );
  }

  Widget _buildInfoRowHorizontal(String label, String value) {
    return Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: const TextStyle(fontWeight: FontWeight.w500, fontSize: 12),
          ),
          const SizedBox(height: 3),
          Text(value, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900)),
        ],
      );
  }

  Widget _buildInfoRowHorizontalBold(String label, String value) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: const TextStyle(fontWeight: FontWeight.w500, fontSize: 12),
        ),
        const SizedBox(height: 3),
        Text(value, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
      ],
    );
  }

  Widget _buildInfoRowHorizontalIconoEstrella(String label, String value) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: const TextStyle(fontWeight: FontWeight.w500, fontSize: 12),
        ),
        const SizedBox(height: 3),
        Row(
          children: [
            Text(
              value,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
            ),
            const SizedBox(width: 4), // Espacio entre el valor y el icono
            const Icon(
              Icons.star,
              size: 16,
              color: Colors.amber, // Puedes ajustar el color según tu preferencia
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildInfoRowHorizontalIconocancel(String label, String value) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: const TextStyle(fontWeight: FontWeight.w500, fontSize: 12),
        ),
        const SizedBox(height: 3),
        Row(
          children: [
            Text(
              value,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
            ),
            const SizedBox(width: 4), // Espacio entre el valor y el icono
            const Icon(
              Icons.cancel,
              size: 16,
              color: Colors.redAccent, // Puedes ajustar el color según tu preferencia
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildInfoEstadoConductor(String label, bool value, double fontSize) {
    return  Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(fontWeight: FontWeight.w500, fontSize: fontSize),
          ),
          const SizedBox(width: 3),
          Text(
            boolToYesNo(value), // Utilizamos la función de conversión
            style:TextStyle(fontWeight: FontWeight.bold, fontSize: fontSize),
          ),
        ],
      );
  }

  Widget _buildDocumentPhotoStatus(String label, bool hasPhoto) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 5),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          Icon(
            hasPhoto ? Icons.check_circle : Icons.cancel,
            color: hasPhoto ? Colors.green : Colors.red,
          ),
        ],
      ),
    );
  }

  Widget _buildDocumentPhoto(String title, String? imageUrl) {
    return Column(
      children: [
        if (imageUrl != null && imageUrl.isNotEmpty)
          GestureDetector(
            onTap: () => _openFloatingViewer(imageUrl),
            child: Container(
              width: 150,
              height: 100,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                image: DecorationImage(
                  fit: BoxFit.cover,
                  image: NetworkImage(imageUrl),
                ),
              ),
            ),
          )
        else
          const Icon(Icons.image, size: 100),

        const SizedBox(height: 10),

        Text(
          title,
          style: const TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }

  void _openFloatingViewer(String imageUrl) {
    showDialog(
      context: context,
      barrierColor: Colors.black54,
      builder: (context) {
        return _FloatingImageViewer(imageUrl: imageUrl);
      },
    );
  }

  void _showImageDialog(String imageUrl) {
    showDialog(
      context: context,
      barrierColor: Colors.black.withOpacity(0.9),
      builder: (context) {
        return Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.all(10),
          child: Stack(
            children: [
              Center(
                child: InteractiveViewer(
                  minScale: 0.5,
                  maxScale: 4,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.network(imageUrl),
                  ),
                ),
              ),

              /// Botón cerrar
              Positioned(
                top: 20,
                right: 20,
                child: GestureDetector(
                  onTap: () => Navigator.pop(context),
                  child: const CircleAvatar(
                    backgroundColor: Colors.black54,
                    child: Icon(Icons.close, color: Colors.white),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildPerfilPhoto(String? photoUrl) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 180,
            height: 180, // Ajusta el tamaño cuadrado aquí
            decoration: BoxDecoration(
              color: Colors.grey.shade200,
              borderRadius: BorderRadius.circular(10),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: photoUrl != null
                  ? Image.network(
                photoUrl,
                fit: BoxFit.cover,
                errorBuilder: (BuildContext context, Object exception, StackTrace? stackTrace) {
                  return const Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.image,
                          color: Colors.grey,
                          size: 50, // Ajusta el tamaño del ícono aquí
                        ),
                        SizedBox(height: 10),
                        Text(
                          'Foto no disponible',
                          style: TextStyle(color: Colors.grey),
                        ),
                      ],
                    ),
                  );
                },
              )
                  : const Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.image,
                      color: Colors.grey,
                      size: 50, // Ajusta el tamaño del ícono aquí
                    ),
                    SizedBox(height: 10),
                    Text(
                      'Foto no disponible',
                      style: TextStyle(color: Colors.grey),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _openWhatsApp(BuildContext context) async {
    String phoneNumber = widget.driver.the07Celular;
    String? name = widget.driver.the01Nombres;
    String message = 'Hola $name, mi nombre es $nameOperador del equipo de asistencia de Metax.';
    final whatsappLink = Uri.parse('whatsapp://send?phone=+57$phoneNumber&text=$message');
    try {
      await launchUrl(whatsappLink);
    } catch (e) {
      showNoWhatsAppInstalledDialog(context);
    }
  }


  void _openWhatsAppActivacion(BuildContext context) async {
    String phoneNumber = widget.driver.the07Celular;
    String? driverName = widget.driver.the01Nombres;
    String message = '''Hola *$driverName*,

Soy $nameOperador del grupo de soporte de *Metax* y me complace informarte que tu cuenta de *Conductor* ya está activada.

¡Ingresa ahora mismo a tu aplicación. *¡Empieza a recibir servicios!*

Si tienes alguna duda, no dudes en contactarnos.

Saludos cordiales,
El equipo de Metax''';


    final whatsappLink = Uri.parse('whatsapp://send?phone=+57$phoneNumber&text=$message');
    try {
      await launchUrl(whatsappLink);
    } catch (e) {
      showNoWhatsAppInstalledDialog(context);
    }
  }


  void _openWhatsAppWeb(BuildContext context) async {
    String phoneNumber = widget.driver.the07Celular;
    String? driverName = widget.driver.the01Nombres;
    String message = 'Hola $driverName, mi nombre es $nameOperador del equipo de asistencia de Metax.';
    sendWhatsAppWeb(phone: phoneNumber, text: message);
  }

  void _openWhatsAppWebActivacion(BuildContext context) async {
    String phoneNumber = widget.driver.the07Celular;
    String? driverName = widget.driver.the01Nombres;

    String message = '''Hola *$driverName*,

Soy $nameOperador del grupo de soporte de *Metax* y me complace informarte que tu cuenta de *Conductor* ya está activada.

¡Ingresa ahora mismo a tu aplicación. *¡Empieza a recibir servicios!*

Si tienes alguna duda, no dudes en contactarnos.

Saludos cordiales,
El equipo de Metax''';

    // Asegurarse de que el número de teléfono tiene el código de país
    final String fullPhoneNumber = "57$phoneNumber".replaceAll(RegExp(r'\s+'), '');

    // Codificar el mensaje para la URL utilizando encodeFull, que maneja caracteres especiales
    final String encodedMessage = Uri.encodeFull(message);

    // Crear la URL con el número de teléfono y el mensaje codificado
    final Uri whatsappWebUri = Uri.parse("https://wa.me/$fullPhoneNumber?text=$encodedMessage");

    // Intentar abrir WhatsApp Web con la URL generada
    if (!await launchUrl(whatsappWebUri, mode: LaunchMode.externalApplication)) {
      throw Exception('No se puede enviar un mensaje a $fullPhoneNumber');
    }
  }

////metodo para abrir whatsapp web
  Future<void> sendWhatsAppWeb({required String phone, required String text}) async {
    const String countryCode = "57"; // Código de país para Colombia
    final String fullPhoneNumber = "$countryCode$phone".replaceAll(RegExp(r'\s+'), '');

    // Codifica el mensaje completamente
    final String encodedText = Uri.encodeFull(text);

    final Uri whatsappWebUri = Uri.parse("https://wa.me/$fullPhoneNumber?text=$encodedText");

    if (!await launchUrl(whatsappWebUri, mode: LaunchMode.externalApplication)) {
      throw Exception('No se puede enviar un mensaje a $fullPhoneNumber');
    }
  }

  void showNoWhatsAppInstalledDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: const Text('WhatsApp no instalado', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          content: const Text('No tienes WhatsApp en tu dispositivo. Instálalo e intenta de nuevo'),
          actions: <Widget>[
            TextButton(
              onPressed: () {
                Navigator.of(context).pop();
              },
              child: const Text('Aceptar', style: TextStyle(color: negro, fontWeight: FontWeight.w900, fontSize: 14)),
            ),
          ],
        );
      },
    );
  }

  void makePhoneCall(String phoneNumber) async {
    final phoneCallUrl = 'tel:$phoneNumber';

    try {
      await launch(phoneCallUrl);
    } catch (e) {
      print('No se pudo realizar la llamada: $e');
    }
  }

  Widget verPaginaantecedentes() {
    return Stack(
      children: [
        InAppWebView(
          initialUrlRequest: URLRequest(
            url: Uri.parse('https://antecedentes.policia.gov.co:7005/WebJudicial/'),
          ),
          onWebViewCreated: (InAppWebViewController controller) {
            inAppWebViewController = controller;
          },
          onProgressChanged: (InAppWebViewController controller, int progress) {
            setState(() {
              _progress = progress / 100;
            });
          },
        ),
        _progress < 1 ? Container(
          child: LinearProgressIndicator(
            backgroundColor: grisMedio,
            minHeight: 8,
            value: _progress,
          ),
        ) : const SizedBox()
      ],
    );
  }

  Widget verPaginaRuntVehiculo() {
    return Stack(
      children: [
        InAppWebView(
          initialUrlRequest: URLRequest(
            url: Uri.parse('https://www.runt.com.co/consultaCiudadana/#/consultaVehiculo'),
          ),
          onWebViewCreated: (InAppWebViewController controller) {
            inAppWebViewController = controller;
          },
          onProgressChanged: (InAppWebViewController controller, int progress) {
            setState(() {
              _progress = progress / 100;
            });
          },
        ),
        _progress < 1 ? Container(
          child: LinearProgressIndicator(
            backgroundColor: grisMedio,
            minHeight: 8,
            value: _progress,
          ),
        ) : const SizedBox()
      ],
    );
  }

  Widget verPaginaRuntConductor() {
    return Stack(
      children: [
        InAppWebView(
          initialUrlRequest: URLRequest(
            url: Uri.parse('https://portalpublico.runt.gov.co/#/consulta-ciudadano-documento/consulta/consulta-ciudadano-documento'),
          ),
          onWebViewCreated: (InAppWebViewController controller) {
            inAppWebViewController = controller;
          },
          onProgressChanged: (InAppWebViewController controller, int progress) {
            setState(() {
              _progress = progress / 100;
            });
          },
        ),
        _progress < 1 ? Container(
          child: LinearProgressIndicator(
            backgroundColor: grisMedio,
            minHeight: 8,
            value: _progress,
          ),
        ) : const SizedBox()
      ],
    );
  }



  //Funciones para calcular la fecha real de vencimiento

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


  Color _colorEstado(VigenciaEstado e) {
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

  Widget badgeVigencia({
    required String? fechaBd,
    required DateTime? Function(String?) calcularVence,
    int diasAlerta = 30,
  }) {
    final fechaVence = calcularVence(fechaBd);
    final info = calcularEstadoVigencia(fechaVence, diasAlerta: diasAlerta);
    final c = _colorEstado(info.estado);

    final venceStr = (info.fechaVence == null)
        ? ""
        : DateFormat('dd/MM/yyyy').format(info.fechaVence!);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: c.withOpacity(0.12),
        border: Border.all(color: c, width: 1.5),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        venceStr.isEmpty ? textoEstado(info) : "${textoEstado(info)} · Vence: $venceStr",
        style: TextStyle(color: c, fontWeight: FontWeight.w800, fontSize: 12),
      ),
    );
  }

  Widget _dateWithBadge({
    required String label,
    required String key,
    required String initialValue,
    required String? fechaBd,
    required DateTime? Function(String?) calcularVence,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: _buildDateField(
            label: label,
            key: key,
            initialValue: initialValue,
          ),
        ),
        const SizedBox(width: 10),
        badgeVigencia(
          fechaBd: fechaBd,
          calcularVence: calcularVence,
          diasAlerta: 30,
        ),
      ],
    );
  }
}
// class para calcular la fecha real de vencimiento
enum VigenciaEstado { sinFecha, vencido, porVencer, vigente }

class VigenciaInfo {
  final VigenciaEstado estado;
  final int? diasRestantes;
  final DateTime? fechaVence;

  VigenciaInfo(this.estado, this.diasRestantes, this.fechaVence);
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
class VehiculoDetailArgs {
  final Map<String, dynamic> vehiculo;
  final String driverId;

  VehiculoDetailArgs({
    required this.vehiculo,
    required this.driverId,
  });
}

class _FloatingImageViewer extends StatefulWidget {
  final String imageUrl;

  const _FloatingImageViewer({required this.imageUrl});

  @override
  State<_FloatingImageViewer> createState() => _FloatingImageViewerState();
}

class _FloatingImageViewerState extends State<_FloatingImageViewer> {
  double top = 100;
  double left = 50;

  double width = 300;
  double height = 400;

  double rotation = 0;

  Offset lastPosition = Offset.zero;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        /// Fondo (tap para cerrar)
        GestureDetector(
          onTap: () => Navigator.pop(context),
          child: Container(color: Colors.transparent),
        ),

        /// Ventana flotante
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
              elevation: 10,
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
                    /// 🔝 Barra superior (controles)
                    Container(
                      height: 40,
                      decoration: BoxDecoration(
                        color: Colors.black87,
                        borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
                      ),
                      child: Row(
                        children: [
                          IconButton(
                            icon: const Icon(Icons.rotate_right, color: Colors.white),
                            onPressed: () {
                              setState(() {
                                rotation += 0.25; // 90 grados
                              });
                            },
                          ),

                          IconButton(
                            icon: const Icon(Icons.zoom_out_map, color: Colors.white),
                            onPressed: () {
                              setState(() {
                                width += 50;
                                height += 50;
                              });
                            },
                          ),

                          IconButton(
                            icon: const Icon(Icons.zoom_in_map, color: Colors.white),
                            onPressed: () {
                              setState(() {
                                width = (width - 50).clamp(200, 800);
                                height = (height - 50).clamp(200, 800);
                              });
                            },
                          ),

                          const Spacer(),

                          IconButton(
                            icon: const Icon(Icons.close, color: Colors.white),
                            onPressed: () => Navigator.pop(context),
                          ),
                        ],
                      ),
                    ),

                    /// 🖼️ Imagen con zoom + rotación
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

                    /// 🔽 Esquina para redimensionar
                    GestureDetector(
                      onPanUpdate: (details) {
                        setState(() {
                          width += details.delta.dx;
                          height += details.delta.dy;

                          width = width.clamp(200, 800);
                          height = height.clamp(200, 800);
                        });
                      },
                      child: Container(
                        height: 20,
                        width: double.infinity,
                        alignment: Alignment.bottomRight,
                        padding: const EdgeInsets.all(4),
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

class ComentariosAdminWidget extends StatelessWidget {
  final String driverId;
  final String nombreOperador;

  const ComentariosAdminWidget({
    super.key,
    required this.driverId,
    required this.nombreOperador,
  });

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection("Drivers")
          .doc(driverId)
          .collection("comentarios_admin")
          .orderBy("fecha", descending: true)
          .limit(2)
          .snapshots(),
      builder: (context, snapshot) {

        if (!snapshot.hasData) {
          return const SizedBox();
        }

        final comentarios = snapshot.data!.docs;

        return GestureDetector(
          onTap: () => _verTodosComentarios(context),
          child: Card(
            color: Colors.white,
            surfaceTintColor: Colors.white,
            elevation: 3,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [

                  /// 🔝 HEADER
                  Row(
                    children: [
                      const Icon(Icons.comment, color: Colors.blue),
                      const SizedBox(width: 6),
                      const Text(
                        "Comentarios",
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const Spacer(),

                      IconButton(
                        icon: const Icon(Icons.add),
                        onPressed: () => _agregarComentario(context),
                      ),
                    ],
                  ),

                  const SizedBox(height: 10),

                  /// 📄 LISTA
                  if (comentarios.isEmpty)
                    const Text("Sin comentarios"),

                  ...comentarios.map((doc) {
                    final data = doc.data() as Map<String, dynamic>;

                    DateTime? fecha;

                    if (data["fecha"] != null && data["fecha"] is Timestamp) {
                      fecha = (data["fecha"] as Timestamp).toDate();
                    }

                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: Colors.grey.shade100,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(data["texto"] ?? ""),
                            const SizedBox(height: 4),
                            Text(
                              fecha != null
                                  ? "${data["operador"]} · ${DateFormat('dd/MM/yyyy HH:mm').format(fecha)}"
                                  : "Guardando...",
                              style: const TextStyle(
                                fontSize: 10,
                                color: Colors.grey,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }).toList(),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  /// 🔍 VER TODOS
  void _verTodosComentarios(BuildContext context) {
    showDialog(
      context: context,
      builder: (_) {
        return Dialog(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.white,
          child: SizedBox(
            width: 200,
            height: 500,
            child: Column(
              children: [

                /// HEADER
                const Padding(
                  padding: EdgeInsets.all(10),
                  child: Text(
                    "Todos los comentarios",
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),

                const Divider(),

                /// LISTA COMPLETA
                Expanded(
                  child: StreamBuilder<QuerySnapshot>(
                    stream: FirebaseFirestore.instance
                        .collection("Drivers")
                        .doc(driverId)
                        .collection("comentarios_admin")
                        .orderBy("fecha", descending: true)
                        .snapshots(),
                    builder: (context, snapshot) {

                      if (!snapshot.hasData) {
                        return const Center(child: CircularProgressIndicator());
                      }

                      final comentarios = snapshot.data!.docs;

                      return ListView.builder(
                        itemCount: comentarios.length,
                        itemBuilder: (_, i) {
                          final data = comentarios[i].data() as Map<String, dynamic>;
                          final fecha = (data["fecha"] as Timestamp).toDate();

                          return ListTile(
                            title: Text(data["texto"] ?? ""),
                            subtitle: Text(
                              "${data["operador"]} · ${DateFormat('dd/MM/yyyy HH:mm').format(fecha)}",
                            ),
                          );
                        },
                      );
                    },
                  ),
                ),

                /// BOTÓN AGREGAR
                ElevatedButton.icon(
                  onPressed: () => _agregarComentario(context),
                  icon: const Icon(Icons.add),
                  label: const Text("Agregar comentario"),
                ),

                const SizedBox(height: 10),
              ],
            ),
          ),
        );
      },
    );
  }

  /// ➕ AGREGAR
  void _agregarComentario(BuildContext context) {
    final controller = TextEditingController();

    showDialog(
      context: context,
      builder: (_) {
        return AlertDialog(
          title: const Text("Nuevo comentario"),
          content: TextField(
            controller: controller,
            maxLines: 3,
            decoration: const InputDecoration(
              hintText: "Escribe el comentario...",
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text("Cancelar"),
            ),
            ElevatedButton(
              onPressed: () async {

                if (controller.text.trim().isEmpty) return;

                final comentario = controller.text.trim();

                /// 🔥 GUARDA EL COMENTARIO
                await FirebaseFirestore.instance
                    .collection("Drivers")
                    .doc(driverId)
                    .collection("comentarios_admin")
                    .add({

                  "texto": comentario,

                  "fecha": FieldValue.serverTimestamp(),

                  "operador": nombreOperador,

                  "operadorId":
                  FirebaseAuth.instance.currentUser!.uid,
                });

                /// 🔥 ACTUALIZA ESTADO PRINCIPAL
                await FirebaseFirestore.instance
                    .collection("Drivers")
                    .doc(driverId)
                    .update({

                  "revision_estado": "comentario",

                  "revision_comentario": comentario,

                  "revision_fecha":
                  FieldValue.serverTimestamp(),

                  "revision_por": nombreOperador,
                });

                Navigator.pop(context);
              },
              child: const Text("Guardar"),
            ),
          ],
        );
      },
    );
  }

  Future<void> enviarActivacion(String telefono, String nombre) async {

    final functions = FirebaseFunctions.instanceFor(region: 'us-central1');

    try {

      final response = await functions
          .httpsCallable('enviarPlantillaActivacion')
          .call({
        "telefono": telefono,
        "nombre": nombre,
      });

      print("ACTIVACIÓN ENVIADA: ${response.data}");

    } catch (e) {
      print("ERROR ACTIVACIÓN: $e");
    }
  }
}


