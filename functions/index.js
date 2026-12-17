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

exports.registrarPagoManualSuscripcion = onCall(
  { region: "us-central1" },
  async (request) => {

    if (!request.auth) {
      throw new HttpsError(
        "unauthenticated",
        "Debe iniciar sesión."
      );
    }

    const {
      conductorId,
      medioPago,
      referenciaComprobante,
      valorPagado,
      fechaPago,
      planId = "mensual",
      soloConsultar = false,
    } = request.data || {};

    if (!["semanal", "quincenal", "mensual"].includes(planId)) {
      throw new HttpsError(
        "invalid-argument",
        "Plan de suscripción inválido."
      );
    }

    if (
      typeof conductorId !== "string" ||
      !conductorId.trim() ||
      conductorId.includes("/") ||
      typeof fechaPago !== "string" ||
      typeof soloConsultar !== "boolean" ||
      (
        !soloConsultar &&
        (
          !["nequi", "efectivo"].includes(medioPago) ||
          typeof referenciaComprobante !== "string" ||
          !referenciaComprobante.trim() ||
          referenciaComprobante.length > 100 ||
          !Number.isSafeInteger(valorPagado) ||
          valorPagado <= 0
        )
      )
    ) {
      throw new HttpsError(
        "invalid-argument",
        "Datos del pago inválidos."
      );
    }

    const ahora = new Date();
    const fechaRealPago = new Date(fechaPago);

    if (
      !Number.isFinite(fechaRealPago.getTime()) ||
      fechaRealPago > ahora
    ) {
      throw new HttpsError(
        "invalid-argument",
        "Fecha de pago inválida."
      );
    }

    const db = admin.firestore();
    const crypto = require("crypto");

    const comprobante = soloConsultar
      ? ""
      : referenciaComprobante.trim().toUpperCase();

    // Una misma referencia no puede aplicarse dos veces.
    const identificador = crypto
      .createHash("sha256")
      .update(`${medioPago}:${comprobante}`)
      .digest("hex");

    const referencia = `manual_${identificador}`;

    const operadorRef = db.collection("Operadores")
      .doc(request.auth.uid);

    const conductorRef = db.collection("Drivers")
      .doc(conductorId);

    const configRef = db.collection("Prices")
      .doc("suscripciones");

    const ordenRef = db.collection("suscripciones_pagos")
      .doc(referencia);

    const DIA_MS = 86400000;
    const COLOMBIA_MS = 5 * 3600000;

    const diaColombia = fecha =>
      Math.floor(
        (fecha.getTime() - COLOMBIA_MS) / DIA_MS
      );

    try {

      const resultado = await db.runTransaction(async (tx) => {

        const [
          operadorSnap,
          conductorSnap,
          configSnap,
          ordenSnap,
        ] = await Promise.all([
          tx.get(operadorRef),
          tx.get(conductorRef),
          tx.get(configRef),
          tx.get(ordenRef),
        ]);

        // Validar permisos del operador.
        const operador = operadorSnap.data();

        if (
          !operadorSnap.exists ||
          operador.activo !== true ||
          !["Master", "Recarga Carros"].includes(
            operador["20_Rol"]
          )
        ) {
          throw new HttpsError(
            "permission-denied",
            "Operador no autorizado para registrar pagos."
          );
        }

        // Evitar aplicar nuevamente un comprobante.
        if (!soloConsultar && ordenSnap.exists) {

          const anterior = ordenSnap.data();

          if (
            anterior.estado === "aplicado" &&
            anterior.conductor_id === conductorId &&
            anterior.tipo === planId &&
            anterior.valor_pagado === valorPagado &&
            anterior.pagado_en?.toMillis() ===
              fechaRealPago.getTime()
          ) {
            return {
              aplicado: true,
              yaAplicado: true,
              referencia,
            };
          }

          throw new HttpsError(
            "already-exists",
            "Este comprobante ya fue registrado."
          );
        }

        if (!conductorSnap.exists || !configSnap.exists) {
          throw new HttpsError(
            "not-found",
            "Información de suscripción no disponible."
          );
        }

        const conductor = conductorSnap.data();
        const config = configSnap.data();

        if (
          config.habilitado !== true ||
          conductor.Verificacion_Status !== "activado" ||
          conductor["38_Esta_bloqueado"] === true
        ) {
          throw new HttpsError(
            "failed-precondition",
            "Suscripción no disponible."
          );
        }

       const suscripcion = conductor.suscripcion || {};

        // No aplicar pagos anteriores a otro pago ya registrado.
        if (suscripcion.ultimo_pago_id) {

          const ultimoPagoRef = db
            .collection("suscripciones_pagos")
            .doc(suscripcion.ultimo_pago_id);

          const ultimoPagoSnap = await tx.get(ultimoPagoRef);

          if (!ultimoPagoSnap.exists) {
            throw new HttpsError(
              "failed-precondition",
              "No se pudo verificar el último pago."
            );
          }

          const ultimoPago = ultimoPagoSnap.data();

          if (
            ultimoPago.pagado_en &&
            fechaRealPago.getTime() <
              ultimoPago.pagado_en.toMillis()
          ) {
            throw new HttpsError(
              "failed-precondition",
              "Existe un pago posterior ya aplicado."
            );
          }
        }

        // Obtener el plan seleccionado.
        const plan = config.planes?.[planId];

        if (!plan || plan.habilitado !== true) {
          throw new HttpsError(
            "failed-precondition",
            "El plan de suscripción no está disponible."
          );
        }

        const diasServicio = plan.duracion_dias;

        // Determinar la tarifa según la fecha real del pago.
        const tarifas = (plan.tarifas || [])
          .filter(t => t.desde.toDate() <= fechaRealPago)
          .sort((a, b) =>
            b.desde.toMillis() - a.desde.toMillis()
          );

        if (tarifas.length === 0) {
          throw new HttpsError(
            "failed-precondition",
            "No existe una tarifa para la fecha del pago."
          );
        }

        const valorSuscripcion = tarifas[0].valor;

        if (suscripcion.vigente_hasta) {
          const hasta = suscripcion.vigente_hasta.toDate();

          const diasRestantes =
            diaColombia(hasta) -
            diaColombia(fechaRealPago);

          if (
            hasta > fechaRealPago &&
            diasRestantes > config.dias_anticipacion_renovacion
          ) {
            throw new HttpsError(
              "failed-precondition",
              "El conductor todavía no podía renovar."
            );
          }
        }

        if (
          !Number.isSafeInteger(valorSuscripcion) ||
          valorSuscripcion <= 0 ||
          !Number.isSafeInteger(diasServicio) ||
          diasServicio <= 0
        ) {
          throw new HttpsError(
            "failed-precondition",
            "Configuración de suscripción inválida."
          );
        }

        // Aplicar las mismas reglas de crédito que Wompi.
        const saldo = conductor["32_Saldo_Recarga"] ?? 0;

        if (!Number.isSafeInteger(saldo)) {
          throw new HttpsError(
            "failed-precondition",
            "Crédito inválido."
          );
        }

        const creditoDisponible = Math.max(0, saldo);

        const creditoAplicado =
          creditoDisponible >= valorSuscripcion
            ? valorSuscripcion
            : Math.min(
                creditoDisponible,
                Math.max(0, valorSuscripcion - 3000)
              );

        const valorPendiente =
          valorSuscripcion - creditoAplicado;

          if (soloConsultar) {
            return {
              disponible: valorPendiente > 0,
              tipo: planId,
              diasServicio,
              valorSuscripcion,
              creditoDisponible,
              creditoAplicado,
              valorAPagar: valorPendiente,
              mensaje: valorPendiente === 0
                ? "El conductor puede pagar completamente con su crédito."
                : null,
            };
          }

        if (valorPagado !== valorPendiente) {
          throw new HttpsError(
            "failed-precondition",
            `El valor esperado del pago es $${valorPendiente}.`
          );
        }

        const saldoRestante = saldo - creditoAplicado;

        // Calcular vigencia en días calendario de Colombia.
        const inicioDiaPago =
          diaColombia(fechaRealPago) * DIA_MS +
          COLOMBIA_MS;

        const vencimientoActual =
          suscripcion.vigente_hasta?.toMillis() ?? 0;

        const inicio = Math.max(
          inicioDiaPago,
          vencimientoActual
        );

        const fin = inicio + diasServicio * DIA_MS;

        if (
          fin <= inicio ||
          fin <= fechaRealPago.getTime()
        ) {
          throw new HttpsError(
            "failed-precondition",
            "Vigencia de suscripción inválida."
          );
        }

        const vigencia = {
          vigente_desde:
            admin.firestore.Timestamp.fromMillis(inicio),

          vigente_hasta:
            admin.firestore.Timestamp.fromMillis(fin),
        };

        const conservarInicio =
          suscripcion.vigente_desde &&
          suscripcion.vigente_hasta &&
          suscripcion.vigente_hasta.toMillis() >
            fechaRealPago.getTime();

        // Revisar si existe una orden pendiente de Wompi.
        let ordenPendienteRef = null;

        if (conductor.suscripcion_pago_pendiente) {

          const pendienteRef = db
            .collection("suscripciones_pagos")
            .doc(conductor.suscripcion_pago_pendiente);

          const pendienteSnap = await tx.get(pendienteRef);

          if (pendienteSnap.exists) {

            const pendiente = pendienteSnap.data();

            if (pendiente.conductor_id !== conductorId) {
              throw new HttpsError(
                "failed-precondition",
                "Orden pendiente inconsistente."
              );
            }

            if (pendiente.estado === "pendiente") {
              ordenPendienteRef = pendienteRef;
            }
          }
        }

        const timestamp =
          admin.firestore.FieldValue.serverTimestamp();

        const nuevaSuscripcion = {
          ...suscripcion,

          vigente_desde: conservarInicio
            ? suscripcion.vigente_desde
            : vigencia.vigente_desde,

          vigente_hasta: vigencia.vigente_hasta,

         tipo_vigencia: planId,

         promocion_utilizada:
           suscripcion.promocion_utilizada === true,

          ultimo_pago_id: referencia,

          actualizado_en: timestamp,
        };

        // Sustituir la orden pendiente anterior.
        if (ordenPendienteRef) {

          tx.update(ordenPendienteRef, {
            estado: "sustituido",
            sustituido_por: referencia,
            sustituido_en: timestamp,
          });
        }

        // Actualizar suscripción y crédito del conductor.
        tx.update(conductorRef, {

          "32_Saldo_Recarga": saldoRestante,

          suscripcion: nuevaSuscripcion,

          suscripcion_pago_pendiente:
            admin.firestore.FieldValue.delete(),
        });

        // Registrar en el mismo historial de suscripciones.
        tx.create(ordenRef, {

          conductor_id: conductorId,

          referencia,

          tipo: planId,

          valor_suscripcion: valorSuscripcion,

          credito_aplicado: creditoAplicado,

          credito_restante: saldoRestante,

          valor_pendiente: valorPendiente,

          valor_pagado: valorPagado,

          dias_servicio: diasServicio,

          vigente_hasta_promocion: null,

          limite_pago_promocion: null,

          estado: "aplicado",

          medio_pago: medioPago,

          wompi_transaction_id: null,

          referencia_comprobante: comprobante,

          operador_id: request.auth.uid,

          operador_nombre:
            `${operador["01_Nombres"] || ""} ` +
            `${operador["02_Apellidos"] || ""}`,

          operador_rol: operador["20_Rol"],

          vigencia_anterior:
            suscripcion.vigente_hasta ?? null,

          vigencia_otorgada: vigencia,

          creado_en: timestamp,

          pagado_en:
            admin.firestore.Timestamp.fromDate(fechaRealPago),

          aplicado_en: timestamp,
        });

        return {
          aplicado: true,
          yaAplicado: false,
          referencia,
          valorPagado,
          creditoAplicado,
          saldoRestante,
          vigenteHasta: fin,
        };

      });

      console.log(
        "[PAGO_MANUAL_SUSCRIPCION]",
        resultado
      );

      return resultado;

    } catch (error) {

      console.error(
        "[PAGO_MANUAL_SUSCRIPCION] Error:",
        error.message
      );

      if (error instanceof HttpsError) {
        throw error;
      }

      throw new HttpsError(
        "internal",
        "No fue posible registrar el pago."
      );
    }
  }
);

exports.otorgarSuscripcionCortesia = onCall(
  { region: "us-central1" },
  async (request) => {

    if (!request.auth) {
      throw new HttpsError(
        "unauthenticated",
        "Debe iniciar sesión."
      );
    }

    const {
      conductorId,
      dias,
      motivo,
      operacionId,
    } = request.data || {};

       if (
         typeof conductorId !== "string" ||
         !conductorId.trim() ||
         conductorId.includes("/") ||
         !Number.isSafeInteger(dias) ||
         dias <= 0 ||
         typeof motivo !== "string" ||
         !motivo.trim() ||
         typeof operacionId !== "string" ||
         !/^[A-Za-z0-9]{20}$/.test(operacionId)
       ) {
         throw new HttpsError(
           "invalid-argument",
           "Datos de cortesía inválidos."
         );
       }

       const db = admin.firestore();

    const operadorRef = db.collection("Operadores")
      .doc(request.auth.uid);

    const conductorRef = db.collection("Drivers")
      .doc(conductorId);

    const historialRef = db
      .collection("suscripciones_pagos")
      .doc(`cortesia_${operacionId}`);

    const DIA_MS = 86400000;
    const COLOMBIA_MS = 5 * 3600000;

    try {

      const resultado = await db.runTransaction(async (tx) => {

        const [
          operadorSnap,
          conductorSnap,
          historialSnap,
        ] = await Promise.all([
          tx.get(operadorRef),
          tx.get(conductorRef),
          tx.get(historialRef),
        ]);

        const operador = operadorSnap.data();

        // Exclusivamente Master.
        if (
          !operadorSnap.exists ||
          operador.activo !== true ||
          operador["20_Rol"] !== "Master"
        ) {
          throw new HttpsError(
            "permission-denied",
            "Solo el Master puede otorgar cortesías."
          );
        }

        // Evitar aplicar dos veces la misma cortesía.
        if (historialSnap.exists) {

          const anterior = historialSnap.data();

          if (
            anterior.tipo === "cortesia" &&
            anterior.estado === "aplicado" &&
            anterior.conductor_id === conductorId &&
            anterior.dias_servicio === dias &&
            anterior.motivo === motivo.trim() &&
            anterior.operador_id === request.auth.uid
          ) {
            return {
              aplicado: true,
              yaAplicado: true,
              referencia: historialRef.id,
              diasOtorgados: dias,
              vigenteHasta:
                anterior.vigencia_otorgada.vigente_hasta.toMillis(),
            };
          }

          throw new HttpsError(
            "already-exists",
            "Esta operación ya fue registrada."
          );
        }

        if (!conductorSnap.exists) {
          throw new HttpsError(
            "not-found",
            "Conductor no encontrado."
          );
        }

        const conductor = conductorSnap.data();
        const suscripcion = conductor.suscripcion || {};

        if (
          conductor.Verificacion_Status !== "activado" ||
          conductor["38_Esta_bloqueado"] === true
        ) {
          throw new HttpsError(
            "failed-precondition",
            "El conductor debe estar activado y no bloqueado."
          );
        }

        const ahora = Date.now();

        const inicioHoy =
          Math.floor(
            (ahora - COLOMBIA_MS) / DIA_MS
          ) * DIA_MS + COLOMBIA_MS;

        const vencimientoActual =
          suscripcion.vigente_hasta?.toMillis() ?? 0;

        const inicio = Math.max(
          inicioHoy,
          vencimientoActual
        );

        const fin = inicio + dias * DIA_MS;

        if (
          !Number.isSafeInteger(fin) ||
          fin > 253402300799999 ||
          fin <= ahora
        ) {
          throw new HttpsError(
            "invalid-argument",
            "La vigencia solicitada es inválida."
          );
        }

        const timestamp =
          admin.firestore.FieldValue.serverTimestamp();

        const vigenteDesde =
          admin.firestore.Timestamp.fromMillis(inicio);

        const vigenteHasta =
          admin.firestore.Timestamp.fromMillis(fin);

        const nuevaSuscripcion = {
          ...suscripcion,

          vigente_desde:
            vencimientoActual > ahora &&
            suscripcion.vigente_desde
              ? suscripcion.vigente_desde
              : vigenteDesde,

          vigente_hasta: vigenteHasta,

          tipo_vigencia: "cortesia",

          actualizado_en: timestamp,
        };

        // Actualizar únicamente la suscripción.
        tx.update(conductorRef, {
          suscripcion: nuevaSuscripcion,
        });

        // Registrar la cortesía en el historial.
        tx.create(historialRef, {

          conductor_id: conductorId,

          referencia: historialRef.id,

          tipo: "cortesia",

          estado: "aplicado",

          medio_pago: "cortesia",

          valor_suscripcion: 0,

          valor_pagado: 0,

          valor_pendiente: 0,

          credito_aplicado: 0,

          credito_restante:
            conductor["32_Saldo_Recarga"] ?? 0,

          dias_servicio: dias,
          motivo: motivo.trim(),

          operador_id: request.auth.uid,

          operador_nombre:
            `${operador["01_Nombres"] || ""} ` +
            `${operador["02_Apellidos"] || ""}`,

          operador_rol: "Master",

          vigencia_anterior:
            suscripcion.vigente_hasta ?? null,

          vigencia_otorgada: {
            vigente_desde: vigenteDesde,
            vigente_hasta: vigenteHasta,
          },

          creado_en: timestamp,

          aplicado_en: timestamp,
        });

        return {
          aplicado: true,
          referencia: historialRef.id,
          diasOtorgados: dias,
          vigenteHasta: fin,
        };

      });

      console.log(
        "[SUSCRIPCION_CORTESIA]",
        resultado
      );

      return resultado;

    } catch (error) {

      console.error(
        "[SUSCRIPCION_CORTESIA] Error:",
        error.message
      );

      if (error instanceof HttpsError) {
        throw error;
      }

      throw new HttpsError(
        "internal",
        "No fue posible otorgar la cortesía."
      );
    }
  }
);

// ======================================================
// GESTIÓN DE GASTOS - META X ADMINISTRADOR
// ======================================================

async function verificarPermisoGastos(request, soloMaster = false) {
  if (!request.auth) {
    throw new HttpsError(
      "unauthenticated",
      "Debe iniciar sesión."
    );
  }

  const operadorSnap = await admin.firestore()
    .collection("Operadores")
    .doc(request.auth.uid)
    .get();

  const operador = operadorSnap.data();

  if (!operadorSnap.exists || operador.activo !== true) {
    throw new HttpsError(
      "permission-denied",
      "Operador no autorizado."
    );
  }

  const rol = operador["20_Rol"];

  const autorizado = soloMaster
    ? rol === "Master"
    : rol === "Master" || rol === "contador";

  if (!autorizado) {
    throw new HttpsError(
      "permission-denied",
      "No tiene permisos para esta operación."
    );
  }

  return {
    uid: request.auth.uid,
    rol: rol,
    nombre: (
      `${operador["01_Nombres"] || ""} ` +
      `${operador["02_Apellidos"] || ""}`
    ).trim(),
  };
}


// ======================================================
// CONSULTAR GASTOS POR MES Y AÑO
// ======================================================

exports.consultarGastos = onCall(
  { region: "us-central1" },
  async (request) => {

    await verificarPermisoGastos(request);

    const { mes, anio } = request.data || {};

    if (
      !Number.isInteger(mes) ||
      mes < 1 ||
      mes > 12 ||
      !Number.isInteger(anio) ||
      anio < 2000 ||
      anio > 2100
    ) {
      throw new HttpsError(
        "invalid-argument",
        "El período seleccionado no es válido."
      );
    }

    // Inicio y fin del mes en horario de Colombia.
    const inicio = new Date(
      Date.UTC(anio, mes - 1, 1, 5, 0, 0)
    );

    const fin = new Date(
      Date.UTC(anio, mes, 1, 5, 0, 0)
    );

    const snapshot = await admin.firestore()
      .collection("Gastos")
      .where("fecha_gasto", ">=", inicio)
      .where("fecha_gasto", "<", fin)
      .orderBy("fecha_gasto", "desc")
      .get();

    let total = 0;

    const gastos = snapshot.docs.map((doc) => {
      const datos = doc.data();

      const valor = Number.isSafeInteger(datos.valor)
        ? datos.valor
        : 0;

      total += valor;

      return {
        id: doc.id,
        concepto: datos.concepto || "",
        valor: valor,
        fecha_gasto:
          datos.fecha_gasto?.toMillis() ?? null,
        soporte_nombre: datos.soporte_nombre || "",
        tiene_soporte: Boolean(datos.soporte_ruta),
        registrado_por: datos.registrado_por || "",
        registrado_por_nombre:
          datos.registrado_por_nombre || "",
        creado_en:
          datos.creado_en?.toMillis() ?? null,
        actualizado_en:
          datos.actualizado_en?.toMillis() ?? null,
      };
    });

    return {
      gastos: gastos,
      total: total,
      cantidad: gastos.length,
    };
  }
);

// ======================================================
// REGISTRAR GASTO - EXCLUSIVAMENTE MASTER
// ======================================================

exports.registrarGasto = onCall(
  { region: "us-central1" },
  async (request) => {

    const operador = await verificarPermisoGastos(
      request,
      true
    );

    const {
      concepto,
      valor,
      fechaGasto,
      operacionId,
    } = request.data || {};

    if (
      typeof concepto !== "string" ||
      !concepto.trim() ||
      concepto.trim().length > 300 ||
      !Number.isSafeInteger(valor) ||
      valor <= 0 ||
      typeof fechaGasto !== "string" ||
      !/^\d{4}-\d{2}-\d{2}$/.test(fechaGasto) ||
      typeof operacionId !== "string" ||
      !/^[A-Za-z0-9]{20}$/.test(operacionId)
    ) {
      throw new HttpsError(
        "invalid-argument",
        "Los datos del gasto no son válidos."
      );
    }

    // Fecha del gasto en horario de Colombia.
    const fecha = new Date(
      `${fechaGasto}T00:00:00-05:00`
    );

    if (
      !Number.isFinite(fecha.getTime()) ||
      fecha.toISOString().slice(0, 10) !== fechaGasto ||
      fechaGasto < "2000-01-01" ||
      fechaGasto > "2100-12-31"
    ) {
      throw new HttpsError(
        "invalid-argument",
        "La fecha del gasto no es válida."
      );
    }

    const db = admin.firestore();

    const gastoRef = db
      .collection("Gastos")
      .doc(operacionId);

    return await db.runTransaction(async (tx) => {

      const existente = await tx.get(gastoRef);

      if (existente.exists) {

        const anterior = existente.data();

        if (
          anterior.registrado_por === operador.uid &&
          anterior.concepto === concepto.trim() &&
          anterior.valor === valor &&
          anterior.fecha_gasto?.toMillis() === fecha.getTime()
        ) {
          return {
            registrado: true,
            gastoId: gastoRef.id,
            yaRegistrado: true,
          };
        }

        throw new HttpsError(
          "already-exists",
          "La operación ya fue utilizada."
        );
      }

      tx.create(gastoRef, {

        concepto: concepto.trim(),

        valor: valor,

        fecha_gasto:
          admin.firestore.Timestamp.fromDate(fecha),

        soporte_ruta: null,

        soporte_nombre: null,

        registrado_por: operador.uid,

        registrado_por_nombre: operador.nombre,

        creado_en:
          admin.firestore.FieldValue.serverTimestamp(),

        actualizado_en:
          admin.firestore.FieldValue.serverTimestamp(),

      });

      return {
        registrado: true,
        gastoId: gastoRef.id,
        yaRegistrado: false,
      };

    });
  }
);

// ======================================================
// EDITAR GASTO - EXCLUSIVAMENTE MASTER
// ======================================================

exports.editarGasto = onCall(
  { region: "us-central1" },
  async (request) => {

    const operador = await verificarPermisoGastos(
      request,
      true
    );

    const {
      gastoId,
      concepto,
      valor,
      fechaGasto,
    } = request.data || {};

    if (
      typeof gastoId !== "string" ||
      !/^[A-Za-z0-9]{20}$/.test(gastoId) ||
      typeof concepto !== "string" ||
      !concepto.trim() ||
      concepto.trim().length > 300 ||
      !Number.isSafeInteger(valor) ||
      valor <= 0 ||
      typeof fechaGasto !== "string" ||
      !/^\d{4}-\d{2}-\d{2}$/.test(fechaGasto)
    ) {
      throw new HttpsError(
        "invalid-argument",
        "Los datos del gasto no son válidos."
      );
    }

    const fecha = new Date(
      `${fechaGasto}T00:00:00-05:00`
    );

    if (
      !Number.isFinite(fecha.getTime()) ||
      fecha.toISOString().slice(0, 10) !== fechaGasto ||
      fechaGasto < "2000-01-01" ||
      fechaGasto > "2100-12-31"
    ) {
      throw new HttpsError(
        "invalid-argument",
        "La fecha del gasto no es válida."
      );
    }

    const db = admin.firestore();

    const gastoRef = db
      .collection("Gastos")
      .doc(gastoId);

    await db.runTransaction(async (tx) => {

      const snapshot = await tx.get(gastoRef);

      if (!snapshot.exists) {
        throw new HttpsError(
          "not-found",
          "El gasto no existe."
        );
      }

      tx.update(gastoRef, {

        concepto: concepto.trim(),

        valor: valor,

        fecha_gasto:
          admin.firestore.Timestamp.fromDate(fecha),

        actualizado_en:
          admin.firestore.FieldValue.serverTimestamp(),

        actualizado_por: operador.uid,

        actualizado_por_nombre: operador.nombre,

      });

    });

    return {
      actualizado: true,
      gastoId: gastoId,
    };
  }
);

// ======================================================
// ADJUNTAR SOPORTE DE GASTO - EXCLUSIVAMENTE MASTER
// ======================================================

exports.adjuntarSoporteGasto = onCall(
  {
    region: "us-central1",
    memory: "256MiB",
  },
  async (request) => {

    const operador = await verificarPermisoGastos(
      request,
      true
    );

    const {
      gastoId,
      nombreArchivo,
      archivoBase64,
    } = request.data || {};

    const MAX_BYTES = 5 * 1024 * 1024;

    if (
      typeof gastoId !== "string" ||
      !/^[A-Za-z0-9]{20}$/.test(gastoId) ||
      typeof nombreArchivo !== "string" ||
      !nombreArchivo.trim() ||
      nombreArchivo.length > 200 ||
      /[\/\\\x00-\x1F]/.test(nombreArchivo) ||
      typeof archivoBase64 !== "string" ||
      !archivoBase64 ||
      archivoBase64.length > Math.ceil(MAX_BYTES / 3) * 4 ||
      !/^[A-Za-z0-9+/]+={0,2}$/.test(archivoBase64)
    ) {
      throw new HttpsError(
        "invalid-argument",
        "El archivo adjunto no es válido."
      );
    }

    const extension = nombreArchivo
      .split(".")
      .pop()
      .toLowerCase();

    const formatos = {
      pdf: "application/pdf",
      jpg: "image/jpeg",
      jpeg: "image/jpeg",
      png: "image/png",
    };

    const contentType = formatos[extension];

    if (!contentType) {
      throw new HttpsError(
        "invalid-argument",
        "Solo se permiten archivos PDF, JPG, JPEG y PNG."
      );
    }

    const archivo = Buffer.from(
      archivoBase64,
      "base64"
    );

    if (
      archivo.length === 0 ||
      archivo.length > MAX_BYTES
    ) {
      throw new HttpsError(
        "invalid-argument",
        "El archivo no puede superar los 5 MB."
      );
    }

    // Verificar la firma básica del archivo.
    const esPdf =
      archivo.subarray(0, 5).toString() === "%PDF-";

    const esJpeg =
      archivo.length >= 3 &&
      archivo[0] === 0xff &&
      archivo[1] === 0xd8 &&
      archivo[2] === 0xff;

    const esPng =
      archivo.subarray(0, 8).equals(
        Buffer.from([
          137, 80, 78, 71, 13, 10, 26, 10,
        ])
      );

    if (
      (extension === "pdf" && !esPdf) ||
      (["jpg", "jpeg"].includes(extension) && !esJpeg) ||
      (extension === "png" && !esPng)
    ) {
      throw new HttpsError(
        "invalid-argument",
        "El contenido no corresponde al formato del archivo."
      );
    }

    const db = admin.firestore();

    const gastoRef = db
      .collection("Gastos")
      .doc(gastoId);

    const snapshot = await gastoRef.get();

    if (!snapshot.exists) {
      throw new HttpsError(
        "not-found",
        "El gasto no existe."
      );
    }

    const bucket = admin.storage().bucket(
      "apptaxi-e641d.firebasestorage.app"
    );

    const archivoId = db.collection("Gastos").doc().id;

    const rutaNueva =
      `gastos/${gastoId}/${archivoId}.${extension}`;

    const archivoNuevo = bucket.file(rutaNueva);

    await archivoNuevo.save(archivo, {
      resumable: false,
      metadata: {
        contentType: contentType,
        cacheControl: "private, no-store",
      },
    });

    let rutaAnterior;

    try {

      rutaAnterior = await db.runTransaction(async (tx) => {

        const actual = await tx.get(gastoRef);

        if (!actual.exists) {
          throw new HttpsError(
            "not-found",
            "El gasto no existe."
          );
        }

        const anterior = actual.data().soporte_ruta;

        tx.update(gastoRef, {

          soporte_ruta: rutaNueva,

          soporte_nombre: nombreArchivo.trim(),

          soporte_tipo: contentType,

          soporte_tamano: archivo.length,

          actualizado_en:
            admin.firestore.FieldValue.serverTimestamp(),

          actualizado_por: operador.uid,

          actualizado_por_nombre: operador.nombre,

        });

        return anterior || null;

      });

    } catch (error) {

      console.error(
        "Error actualizando soporte del gasto:",
        gastoId,
        error.message
      );

      throw new HttpsError(
        "internal",
        "No fue posible confirmar el soporte del gasto."
      );
    }

    // Eliminar el soporte anterior después de guardar
    // correctamente la referencia del nuevo archivo.
    if (
      typeof rutaAnterior === "string" &&
      rutaAnterior.startsWith(`gastos/${gastoId}/`) &&
      rutaAnterior !== rutaNueva
    ) {
      try {

        await bucket.file(rutaAnterior).delete({
          ignoreNotFound: true,
        });

      } catch (error) {

        console.warn(
          "No fue posible eliminar el soporte anterior:",
          gastoId,
          error.message
        );

      }
    }

    return {
      adjuntado: true,
      gastoId: gastoId,
      soporte_nombre: nombreArchivo.trim(),
    };
  }
);

// ======================================================
// CONSULTAR SOPORTE DE GASTO - MASTER Y CONTADOR
// ======================================================

exports.consultarSoporteGasto = onCall(
  {
    region: "us-central1",
    memory: "256MiB",
  },
  async (request) => {

    await verificarPermisoGastos(request);

    const { gastoId } = request.data || {};

    if (
      typeof gastoId !== "string" ||
      !/^[A-Za-z0-9]{20}$/.test(gastoId)
    ) {
      throw new HttpsError(
        "invalid-argument",
        "El identificador del gasto no es válido."
      );
    }

    const snapshot = await admin.firestore()
      .collection("Gastos")
      .doc(gastoId)
      .get();

    if (!snapshot.exists) {
      throw new HttpsError(
        "not-found",
        "El gasto no existe."
      );
    }

    const datos = snapshot.data();

    const ruta = datos.soporte_ruta;

    if (
      typeof ruta !== "string" ||
      !ruta.startsWith(`gastos/${gastoId}/`)
    ) {
      throw new HttpsError(
        "not-found",
        "El gasto no tiene un soporte disponible."
      );
    }

    const bucket = admin.storage().bucket(
      "apptaxi-e641d.firebasestorage.app"
    );

    const archivo = bucket.file(ruta);

    try {

      const [metadata] = await archivo.getMetadata();

      const tamano = Number(metadata.size);

      if (
        !Number.isSafeInteger(tamano) ||
        tamano <= 0 ||
        tamano > 5 * 1024 * 1024
      ) {
        throw new HttpsError(
          "failed-precondition",
          "El tamaño del soporte no es válido."
        );
      }

      const [contenido] = await archivo.download();

      return {
        nombreArchivo: datos.soporte_nombre,
        contentType: datos.soporte_tipo,
        archivoBase64: contenido.toString("base64"),
      };

    } catch (error) {

      if (error instanceof HttpsError) {
        throw error;
      }

      console.error(
        "Error consultando soporte del gasto:",
        gastoId,
        error.message
      );

      throw new HttpsError(
        "internal",
        "No fue posible consultar el soporte."
      );
    }
  }
);

// ======================================================
// SISTEMA DE COMUNICACIONES META X
// ======================================================

exports.enviarComunicado =
  require("./comunicaciones/comunicados").enviarComunicado;

exports.obtenerComunicadoConductor =
  require("./comunicaciones/comunicados")
    .obtenerComunicadoConductor;

exports.listarComunicadosConductor =
  require("./comunicaciones/comunicados")
    .listarComunicadosConductor;

 exports.confirmarComunicadoConductor =
   require("./comunicaciones/comunicados")
     .confirmarComunicadoConductor;

 // ======================================================
 // CATEGORÍAS DE COMUNICACIONES META X
 // ======================================================

 exports.crearCategoriaComunicados =
   require("./comunicaciones/categorias")
     .crearCategoriaComunicados;

 exports.editarCategoriaComunicados =
   require("./comunicaciones/categorias")
     .editarCategoriaComunicados;

 exports.listarCategoriasComunicados =
   require("./comunicaciones/categorias")
     .listarCategoriasComunicados;

 exports.cambiarEstadoCategoriaComunicados =
   require("./comunicaciones/categorias")
     .cambiarEstadoCategoriaComunicados;

 exports.previsualizarDestinatariosComunicados =
   require("./comunicaciones/categorias")
     .previsualizarDestinatariosComunicados;

 exports.listarHistorialComunicados =
   require("./comunicaciones/comunicados")
     .listarHistorialComunicados;

 exports.obtenerDetalleComunicadoAdmin =
   require("./comunicaciones/comunicados")
     .obtenerDetalleComunicadoAdmin;


// ======================================================
// POSTULACIONES META X VIP
// ======================================================

exports.registrarPostulacionVip =
  require("./vip/postulaciones").registrarPostulacionVip;

exports.consultarPostulacionVip =
  require("./vip/postulaciones").consultarPostulacionVip;

exports.listarPostulacionesVip =
  require("./vip/postulaciones").listarPostulacionesVip;

exports.obtenerDetallePostulacionVip =
  require("./vip/postulaciones").obtenerDetallePostulacionVip;

exports.resolverPostulacionVip =
  require("./vip/postulaciones").resolverPostulacionVip;