const admin =
    require("firebase-admin");

const axios =
    require("axios");

const {
  onCall,
  HttpsError,
} = require(
  "firebase-functions/v2/https"
);

const {
  defineSecret,
} = require(
  "firebase-functions/params"
);

admin.initializeApp();

/// 🔥 SECRETS
const TOKEN_METAX =
    defineSecret("TOKEN_METAX");

const PHONE_NUMBER_ID =
    defineSecret("PHONE_NUMBER_ID");

/// 🔥 ENVIAR PLANTILLAS
exports.enviarPlantillaConductores = onCall(

  {
    region: "us-central1",

    secrets: [
      TOKEN_METAX,
      PHONE_NUMBER_ID,
    ],
  },

  async (request) => {

    try {

      const telefono =
          request.data.telefono;

      const nombre =
          request.data.nombre;

      const plantilla =
          request.data.plantilla;

          const uid =
              request.data.uid;

      if (!telefono || !plantilla) {

        throw new HttpsError(
          "invalid-argument",
          "Faltan datos",
        );
      }

      const url =

          `https://graph.facebook.com/v22.0/${PHONE_NUMBER_ID.value()}/messages`;

          let mensajeGuardado = "";

          switch (plantilla) {

            case "agradecimiento_conductores_activos":

              mensajeGuardado =

                  `Hola ${nombre} 👋

          Queremos agradecerte porque hemos notado que has mantenido tu cuenta activa y te has conectado juiciosamente a Meta X durante estos días 🚕💜

          Conductores comprometidos como tú ayudan a mejorar el servicio y hacen crecer nuestra comunidad cada día 💪

          Gracias por seguir rodando con nosotros 🙌`;

              break;

            case "reactivacion_conductores":

              mensajeGuardado =

                  `Hola ${nombre} 👋

          Hemos notado que llevas algunos días sin conectarte a Meta X 🚕💜

          Queremos invitarte nuevamente a activar tu aplicación y seguir trabajando con nosotros 💪

          La ciudad sigue moviéndose y hay usuarios esperando conductores comprometidos como tú.

          Te esperamos nuevamente en línea 🙌`;

              break;

            case "seguimiento_conductores_inactivos":

              mensajeGuardado =

                  `Hola ${nombre} 👋

          Hace varios días no vemos actividad en tu cuenta de conductor Meta X 🚕

          Queremos saber si todo está bien y si podemos ayudarte en algo para que vuelvas a conectarte 💜

          Tu cuenta sigue activa y nos gustaría seguir contando contigo 💪

          Estamos atentos para apoyarte 🙌`;

              break;

            case "conductores_destacados":

              mensajeGuardado =

                  `🎉🥳 Hola ${nombre} 👋

          Queremos felicitarte porque eres uno de los conductores más comprometidos y activos de Meta X 🚕💜

          Tu constancia y dedicación ayudan a que cada vez más usuarios confíen en nuestra plataforma 💪

          Gracias por representar a Meta X cada día 🙌🎊`;

              break;
          }

      const response =
          await axios.post(

            url,

            {

              messaging_product:
                  "whatsapp",

              to: telefono,

              type: "template",

              template: {

                name: plantilla,

                language: {
                  code: "es",
                },

                components: [

                  {
                    type: "body",

                    parameters: [

                      {
                        type: "text",

                        text:
                            nombre || "Conductor",
                      },
                    ],
                  },
                ],
              },
            },

            {

              headers: {

                Authorization:
                    `Bearer ${TOKEN_METAX.value()}`,

                "Content-Type":
                    "application/json",
              },
            },
          );

      console.log(
        `✅ Plantilla enviada: ${plantilla} -> ${telefono}`
      );

      /// 🔥 GUARDAR CONVERSACIÓN
      await admin.firestore()

          .collection(
              "whatsapp_conversations_metax"
          )

          .doc(telefono)

          .set({

            phone: telefono,

            name: nombre || "Conductor",

           lastMessage:
           mensajeGuardado,

            lastMessageAt:
                admin.firestore
                    .FieldValue
                    .serverTimestamp(),

            from_me: true,

          }, { merge: true });


      /// 🔥 GUARDAR MENSAJE
      await admin.firestore()

          .collection(
              "whatsapp_messages_metax"
          )

          .add({

            conversationId:
                telefono,

           text:
           mensajeGuardado,

            from_me: true,

            timestamp:
                admin.firestore
                    .FieldValue
                    .serverTimestamp(),

            tipo:
                "template",

            plantilla,

          });

          /// 🔥 ACTUALIZAR HISTORIAL DEL CONDUCTOR
          await admin.firestore()

              .collection("drivers_inactivos")

              .doc(request.data.uid)

              .set({

                ultimaPlantilla:
                    plantilla,

                ultimoMensajeAt:
                    admin.firestore
                        .FieldValue
                        .serverTimestamp(),

                cantidadMensajes:
                    admin.firestore
                        .FieldValue
                        .increment(1),

                historialMensajes:

                    admin.firestore
                        .FieldValue
                        .arrayUnion({

                      plantilla:
                          plantilla,

                      fecha:
                          new Date(),

                    }),

              }, { merge: true });

      return response.data;

    } catch (error) {

      console.error(
        "❌ Error enviando plantilla",
        error?.response?.data || error,
      );

      throw new HttpsError(

        "internal",

        error?.response?.data?.error?.message ||

        "Error enviando plantilla",
      );
    }
  }
);

exports.activarConductorConPrueba = onCall(
  { region: "us-central1" },
  async (request) => {
    if (!request.auth) {
      throw new HttpsError(
        "unauthenticated",
        "Debe iniciar sesión."
      );
    }

    const conductorId = request.data?.conductorId;

    if (
      typeof conductorId !== "string" ||
      !conductorId.trim() ||
      conductorId.includes("/")
    ) {
      throw new HttpsError(
        "invalid-argument",
        "Conductor inválido."
      );
    }

    const db = admin.firestore();
    const operadorRef = db.collection("Operadores")
      .doc(request.auth.uid);

    const conductorRef = db.collection("Drivers")
      .doc(conductorId);

    const configRef = db.collection("Prices")
      .doc("suscripciones");

    const vehiculosQuery = conductorRef
      .collection("vehiculos")
      .where("estado_documentos", "==", "aprobado")
      .limit(1);

    try {
      const resultado = await db.runTransaction(async (tx) => {
        const operadorSnap = await tx.get(operadorRef);
        const conductorSnap = await tx.get(conductorRef);
        const configSnap = await tx.get(configRef);
        const vehiculosSnap = await tx.get(vehiculosQuery);

        if (
          !operadorSnap.exists ||
          operadorSnap.data().activo !== true
        ) {
          throw new HttpsError(
            "permission-denied",
            "Operador no autorizado."
          );
        }

        if (!conductorSnap.exists) {
          throw new HttpsError(
            "not-found",
            "Conductor no encontrado."
          );
        }

        if (vehiculosSnap.empty) {
          throw new HttpsError(
            "failed-precondition",
            "No hay vehículos aprobados."
          );
        }

        const operador = operadorSnap.data();
        const conductor = conductorSnap.data();
        const vehiculoDoc = vehiculosSnap.docs[0];
        const vehiculo = vehiculoDoc.data();

        const ahora = new Date();

        // Fecha y hora de Colombia.
        const colombia = new Date(
          ahora.getTime() - 5 * 60 * 60 * 1000
        );

        const meses = [
          "enero", "febrero", "marzo", "abril",
          "mayo", "junio", "julio", "agosto",
          "septiembre", "octubre", "noviembre",
          "diciembre"
        ];

        const dosDigitos = (valor) =>
          String(valor).padStart(2, "0");

        const fechaActivacion =
          `${colombia.getUTCDate()} de ` +
          `${meses[colombia.getUTCMonth()]}/` +
          `${colombia.getUTCFullYear()} - ` +
          `${dosDigitos(colombia.getUTCHours())}:` +
          `${dosDigitos(colombia.getUTCMinutes())}:` +
          `${dosDigitos(colombia.getUTCSeconds())}`;

        const primeraActivacion =
          conductor["11_Esta_activado"] === false &&
          conductor["Verificacion_Status"] !== "activado" &&
          !conductor["12_Fecha_Activacion"] &&
          !conductor["13_Nombre_Activador"];

        const suscripcion = conductor.suscripcion || {};

        const data = {
          "Verificacion_Status": "activado",
          "11_Esta_activado": true,
          "38_Esta_bloqueado": false,
          "vehiculoActivoId": vehiculoDoc.id,
          "placaActiva": vehiculo["18_Placa"],
          "13_Nombre_Activador":
            `${operador["01_Nombres"] || "Nombre"} ` +
            `${operador["02_Apellidos"] || "Apellido"}`,
          "12_Fecha_Activacion": fechaActivacion
        };

        let pruebaAsignada = false;

        if (
          primeraActivacion &&
          suscripcion.prueba_utilizada !== true &&
          !suscripcion.vigente_hasta
        ) {
          const config = configSnap.data();

          if (
            !configSnap.exists ||
            config.habilitado !== true ||
            !Number.isInteger(config.dias_prueba) ||
            config.dias_prueba <= 0
          ) {
            throw new HttpsError(
              "failed-precondition",
              "Configuración de prueba no disponible."
            );
          }

          // Inicio del día calendario en Colombia.
          const inicio = new Date(Date.UTC(
            colombia.getUTCFullYear(),
            colombia.getUTCMonth(),
            colombia.getUTCDate(),
            5, 0, 0
          ));

          // Vencimiento exclusivo.
          const fin = new Date(
            inicio.getTime() +
            config.dias_prueba * 24 * 60 * 60 * 1000
          );

          data.suscripcion = {
            ...suscripcion,
            vigente_desde:
              admin.firestore.Timestamp.fromDate(inicio),
            vigente_hasta:
              admin.firestore.Timestamp.fromDate(fin),
            tipo_vigencia: "prueba",
            prueba_utilizada: true,
            promocion_utilizada:
              suscripcion.promocion_utilizada === true,
            actualizado_en:
              admin.firestore.FieldValue.serverTimestamp()
          };

          pruebaAsignada = true;
        }

        tx.update(conductorRef, data);

        return {
          activado: true,
          pruebaAsignada
        };
      });

      console.log("[ACTIVACION_CONDUCTOR]", resultado);

      return resultado;

    } catch (error) {
      console.error(
        "[ACTIVACION_CONDUCTOR] Error:",
        error
      );

      if (error instanceof HttpsError) {
        throw error;
      }

      throw new HttpsError(
        "internal",
        "No fue posible activar el conductor."
      );
    }
  }
);
