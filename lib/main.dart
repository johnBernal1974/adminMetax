import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:metax_administrador/providers/client_provider.dart';
import 'package:metax_administrador/providers/operador_provider.dart';
import 'package:metax_administrador/ranking_conductores_page.dart';
import 'package:metax_administrador/vehiculos_admin_page/detalle_vehiculo.dart';
import 'package:metax_administrador/vehiculos_admin_page/vehiculos_admin_page.dart';
import 'package:provider/provider.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:metax_administrador/Pages/HistorialViajesPage/historia_viajes_page.dart';
import 'package:metax_administrador/Pages/InfoRecargas/info_recargas.dart';
import 'package:metax_administrador/src/color.dart';
import 'Pages/Login_page/login_page.dart';
import 'Pages/ConductoresPage/conductores_page.dart';
import 'Pages/GeneralPage/general_page.dart';
import 'Pages/OperadoresPage/operadores_page.dart';
import 'Pages/PricesPage/prices_page.dart';
import 'Pages/SinPermisos/sin_permisos_page.dart';
import 'Pages/SingUp_page/View/singUp_page.dart';
import 'Pages/Splash/splash.dart';
import 'Pages/Suscripciones/suscripciones_admin_page.dart';
import 'Pages/UsuariosPage/usuarios_page.dart';
import 'Pages/adminMapDriversPage/adminMapDriversPage.dart';
import 'Pages/bonos_admin_page/bonos_admin_page.dart';
import 'Pages/bonos_admin_page/detalle_bonos_page.dart';
import 'Pages/bonos_admin_page/historial_bonos_page.dart';
import 'Pages/campañas_whasApp/campanas_whatsApp_clientes.dart';
import 'Pages/campañas_whasApp/campañas_whasApp.dart';
import 'Pages/drivers_activity_admin_page.dart';
import 'Pages/gestor_conexion_drivers/gestor_conexion_drivers.dart';
import 'Pages/paginasExternasPage/verificacion_antecedentes_page.dart';
import 'Pages/porterias/editar_porteria_page.dart';
import 'Pages/porterias/historial_porteria_page.dart';
import 'Pages/porterias/porterias_page.dart';
import 'Pages/porterias/registro_porterias_page.dart';
import 'Pages/satelital/panel_operador_satelital.dart';
import 'Pages/whatsApp_page/whatsApp_page.dart';
import 'controllers/menu_controller.dart';
import 'providers/driver_provider.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'Pages/Suscripciones/estado_suscripciones_page.dart';
import 'Pages/Gastos/gastos_page.dart';
import 'Pages/Comunicaciones/comunicaciones_page.dart';

// ✅ IMPORTA el guard (debes crear este archivo)
import 'helpers/admin_guard.dart';
import 'package:metax_administrador/pendientes_suscripcion_page.dart';
import 'Pages/Vip/meta_x_vip_page.dart';
import 'common/zoom_global.dart';


void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);
  await initializeDateFormatting('es_ES', null);

  if (kIsWeb) {
    await Firebase.initializeApp(
      options: const FirebaseOptions(
        apiKey: 'AIzaSyCXELqMHM7D8lT-0kexYu4jfqehfLNoRC0',
        appId: '1:632604677797:web:5424d065b508865c3d1f4c',
        messagingSenderId: '632604677797',
        projectId: 'apptaxi-e641d',
        authDomain: 'apptaxi-e641d.firebaseapp.com',
        storageBucket: 'apptaxi-e641d.firebasestorage.app',
        measurementId: 'G-VBGVGQZ8KG',
      ),
    );

    // ✅ App Check WEB (usa la CLAVE DE SITIO, NO la secreta)
    await FirebaseAppCheck.instance.activate(
      webProvider: ReCaptchaV3Provider('6Letqn0sAAAAAFE8dTR-yCqgarDPhQRjNcPLsEvn'),
    );
  } else {
    await Firebase.initializeApp();
  }

  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  // ✅ Ruta normal (sin guard)
  Route<dynamic> _buildRoute(Widget page, RouteSettings settings) {
    return MaterialPageRoute(builder: (_) => page, settings: settings);
  }

  // 🔒 Ruta protegida: si no es operador permitido -> Login
  Route<dynamic> _guardedRoute(Widget page, RouteSettings settings) {
    final raw = settings.name ?? '';
    final routeName = raw.startsWith('/') ? raw.substring(1) : raw;

    return MaterialPageRoute(
      settings: settings,
      builder: (_) {
        return FutureBuilder<bool>(
          future: AdminGuard.canAccess(routeName),
          builder: (context, snap) {

            if (snap.connectionState != ConnectionState.done) {
              return const Splash();
            }

            final user = FirebaseAuth.instance.currentUser;

            /// 🔴 NO LOGUEADO
            if (user == null) {
              return LoginPage();
            }

            /// 🔴 SIN PERMISOS
            if (snap.data != true) {
              return const SinPermisosPage();
            }

            /// 🟢 ACCESO PERMITIDO
            return page;
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (context) => MyMenuController()),
        ChangeNotifierProvider(create: (context) => DriverProvider()),
        ChangeNotifierProvider(create: (context) => ClientProvider()),
        ChangeNotifierProvider(create: (context) => OperadorProvider()),
      ],
      child: MaterialApp(
        builder: (context, child) {
          return kIsWeb
              ? ZoomGlobal(
            child: child ?? const SizedBox.shrink(),
          )
              : child ?? const SizedBox.shrink();
        },
        title: 'Metax Administrador',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(primaryColor: primary, fontFamily: 'Poppins'),

        // ✅ se mantiene tu inicial
        initialRoute: 'splash',

        // ✅ Reemplaza routes: {} por onGenerateRoute (para poder proteger)
        onGenerateRoute: (settings) {
          final raw = settings.name ?? '';
          final name = raw.startsWith('/') ? raw.substring(1) : raw;

          // =========================
          // RUTAS PÚBLICAS
          // =========================
          if (name == 'splash') return _buildRoute(const Splash(), settings);
          if (name == 'login_page') return _buildRoute(LoginPage(), settings);
          if (name == 'signUp') return _buildRoute(SignUpPage(), settings);

          // =========================
          // RUTAS PROTEGIDAS (ADMIN)
          // =========================
          if (name == 'general_page') return _guardedRoute(const GeneralPage(), settings);
          if (name == 'conductores_page') return _guardedRoute(ConductoresPage(), settings);
          if (name == 'drivers_activity_admin_page') { return _guardedRoute( const DriversActivityAdminPage(), settings,);}
          if (name == 'usuarios_page') return _guardedRoute(const UsuariosPage(), settings);
          if (name == 'operadores_page') return _guardedRoute(const OperadoresPage(), settings);
          if (name == 'antecedentes_page') return _guardedRoute(const Paginaantecedentes(), settings);
          if (name == 'prices_page') return _guardedRoute(const PricesPage(), settings);
          if (name == 'recarga_info_page') return _guardedRoute(const AdminTransaccionesPage(), settings);
          if (name == 'suscripciones_admin_page') return _guardedRoute(const SuscripcionesAdminPage(), settings);
          if (name == 'gastos_page') return _guardedRoute(const GastosPage(), settings);
          if (name == 'comunicaciones_page') return _guardedRoute(const ComunicacionesPage(), settings);
          if (name == 'meta_x_vip_page') return _guardedRoute(const MetaXVipPage(), settings);
          if (name == 'pendientes_suscripcion_page') return _guardedRoute(const PendientesSuscripcionPage(), settings);
          if (name == 'estado_suscripciones_page') return _guardedRoute(const EstadoSuscripcionesPage(), settings);
          if (name == 'historial_viajes_page') return _guardedRoute(const TravelHistoryPage(), settings);
          if (name == 'map_drivers_admin_page') return _guardedRoute(const AdminDriversMapPage(), settings);
          if (name == 'registro_porteria_page') return _guardedRoute(const RegistroPorteriaPage(), settings);
          if (name == 'porterias_page') return _guardedRoute(const PorteriasPage(), settings);
          if (name == 'editar_porteria_page') { return _guardedRoute(const EditarPorteriaPage(), settings);
          }
          if (name == 'historial_porteria_page') {return _guardedRoute( const HistorialPorteriaPage(), settings,
            );
          }
          // 🏆 RANKING DE CONDUCTORES - TOP 50
          if (name == 'ranking_conductores_page') {
            return _guardedRoute(const RankingConductoresPage(), settings);
          }

          if (name == 'bonos_admin_page') { return _guardedRoute( const BonosAdminPage(), settings,
            );
          }

          if (name == 'detalle_bonos_driver') { return _guardedRoute( const DetalleBonosDriverPage(), settings,
            );
          }
          if (name == 'historial_bonos_page') {

            return _guardedRoute(

              const HistorialBonosPage(),

              settings,
            );
          }
          // 📻 NUEVA RUTA: Panel de Operadora / Radio
          if (name == 'panel_operadora_page') return _guardedRoute(const PanelOperadoraPage(), settings);

          if (name == 'vehiculos_page') return _guardedRoute(const VehiculosAdminPage(), settings);
          if (name == 'detalle_vehiculo_page') return _guardedRoute(const VehiculoDetailAdminPage(), settings);
          if (name == 'whatsapp_metax_page') return _guardedRoute(const WhatsAppMetaXPage(), settings);
          if (name == 'campanas_whatsapp_clientes_page') return _guardedRoute(const CampanasWhatsAppClientesPage(), settings);

          if (name == 'campanas_whatsapp_page') {return _guardedRoute(const CampanasWhatsAppPage(), settings);}
          if (name == 'gestor_conexion_drivers_page') { return _guardedRoute(const GestorConexionDriversPage(), settings); }



          // =========================
          // DEFAULT
          // =========================
          return _buildRoute(LoginPage(), settings);
        },

        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [
          Locale('es', 'CO'),
          Locale('es', 'ES'),
          Locale('en', 'US'),
        ],
      ),
    );
  }
}