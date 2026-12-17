"use strict";

const admin = require("firebase-admin");

const {
  onCall,
  HttpsError,
} = require("firebase-functions/v2/https");

const {
  prepararComunicadoMasivo,
  procesarComunicadoMasivo,
} = require("./comunicados_masivos");

// ======================================================
// ROLES AUTORIZADOS PARA COMUNICACIONES
// ======================================================

const ROLES_ENVIO_MASIVO = new Set([
  "Master",
  "operadorFull",
]);

const ROLES_ENVIO_INDIVIDUAL = new Set([
  "Master",
  "operadorFull",
  "operador1",
  "operador2",
]);

// ======================================================
// VERIFICAR PERMISOS DEL OPERADOR
// ======================================================

async function verificarPermisoComunicados(
  request,
  tipoEnvio
) {
  if (!request.auth) {
    throw new HttpsError(
      "unauthenticated",
      "Debes iniciar sesión."
    );
  }

  if (!["individual", "masivo"].includes(tipoEnvio)) {
    throw new HttpsError(
      "invalid-argument",
      "Tipo de envío no válido."
    );
  }

  const uid = request.auth.uid;

  const documento = await admin
    .firestore()
    .collection("Operadores")
    .doc(uid)
    .get();

  if (!documento.exists) {
    throw new HttpsError(
      "permission-denied",
      "Operador no autorizado."
    );
  }

  const operador = documento.data();

  if (operador.activo !== true) {
    throw new HttpsError(
      "permission-denied",
      "El operador no está activo."
    );
  }

  const rol = operador["20_Rol"];

  const autorizado = tipoEnvio === "masivo"
    ? ROLES_ENVIO_MASIVO.has(rol)
    : ROLES_ENVIO_INDIVIDUAL.has(rol);

  if (!autorizado) {
    throw new HttpsError(
      "permission-denied",
      "No tienes permisos para este tipo de envío."
    );
  }

  const nombre = (
    `${operador["01_Nombres"] || ""} ` +
    `${operador["02_Apellidos"] || ""}`
  ).trim();

  console.info(
    "[COMUNICADOS] Operador autorizado",
    {
      rol,
      tipoEnvio,
    }
  );

  return {
    uid,
    rol,
    nombre,
  };
}

// ======================================================
// VALIDAR CONTENIDO DEL COMUNICADO
// ======================================================

function validarContenidoComunicado(datos) {
  if (
    !datos ||
    typeof datos !== "object" ||
    Array.isArray(datos)
  ) {
    throw new HttpsError(
      "invalid-argument",
      "Los datos del comunicado no son válidos."
    );
  }

  function validarTexto(valor, nombre, maximo) {
    if (typeof valor !== "string") {
      throw new HttpsError(
        "invalid-argument",
        `${nombre} es obligatorio.`
      );
    }

    const texto = valor.trim();

    if (!texto || texto.length > maximo) {
      throw new HttpsError(
        "invalid-argument",
        `${nombre} debe contener entre 1 y ${maximo} caracteres.`
      );
    }

    return texto;
  }

  const titulo = validarTexto(
    datos.titulo,
    "El título",
    100
  );

  const mensajeCorto = validarTexto(
    datos.mensaje_corto,
    "El mensaje corto",
    200
  );

  const contenido = validarTexto(
    datos.contenido,
    "El contenido",
    10000
  );

  const tipoEnvio = datos.tipo_envio;

  if (!["individual", "masivo"].includes(tipoEnvio)) {
    throw new HttpsError(
      "invalid-argument",
      "Tipo de envío no válido."
    );
  }

  const accion = datos.accion ?? "ninguna";

  if (
    !["ninguna", "adquirir_suscripcion", "postular_vip"].includes(accion)
  ) {
    throw new HttpsError(
      "invalid-argument",
      "Acción del comunicado no válida."
    );
  }

  if (datos.imagen_url != null) {
    throw new HttpsError(
      "invalid-argument",
      "La carga de imágenes aún no está habilitada."
    );
  }

  console.info(
    "[COMUNICADOS] Contenido validado",
    {
      tipoEnvio,
      accion,
      longitudTitulo: titulo.length,
      longitudMensaje: mensajeCorto.length,
      longitudContenido: contenido.length,
    }
  );

  return {
    titulo,
    mensaje_corto: mensajeCorto,
    contenido,
    tipo_envio: tipoEnvio,
    accion,
    imagen_url: null,
  };
}

// ======================================================
// VALIDAR DESTINATARIO INDIVIDUAL
// ======================================================

async function obtenerDestinatarioIndividual(conductorId) {
  if (
    typeof conductorId !== "string" ||
    !conductorId.trim() ||
    conductorId.length > 128 ||
    conductorId.includes("/") ||
    conductorId !== conductorId.trim() ||
    conductorId === "." ||
    conductorId === ".."
  ) {
    throw new HttpsError(
      "invalid-argument",
      "El identificador del conductor no es válido."
    );
  }

  const documento = await admin
    .firestore()
    .collection("Drivers")
    .doc(conductorId)
    .get();

  if (!documento.exists) {
    throw new HttpsError(
      "not-found",
      "El conductor no existe."
    );
  }

  const conductor = documento.data();

  if (conductor.Verificacion_Status !== "activado") {
    throw new HttpsError(
      "failed-precondition",
      "El conductor no está activado."
    );
  }

  const token =
    typeof conductor.token === "string" &&
    conductor.token.trim()
      ? conductor.token.trim()
      : null;

  console.info(
    "[COMUNICADOS] Destinatario validado",
    {
      tieneToken: token !== null,
    }
  );

  return {
    conductor_id: documento.id,
    token,
  };
}

// ======================================================
// ALMACENAR COMUNICADO INDIVIDUAL
// ======================================================

async function guardarComunicadoIndividual(
  contenido,
  operador,
  destinatario,
  operacionId
) {
  const db = admin.firestore();

  const fecha =
    admin.firestore.FieldValue.serverTimestamp();

  const comunicadoId = generarIdComunicado(
    operador.uid,
    operacionId
  );

  const comunicadoRef = db
    .collection("comunicados")
    .doc(comunicadoId);

  const destinatarioRef = db
    .collection("comunicados_destinatarios")
    .doc(
      `${comunicadoId}_${destinatario.conductor_id}`
    );

  const resultado = await db.runTransaction(
    async (transaction) => {
      const existente =
        await transaction.get(comunicadoRef);

      if (existente.exists) {
        const anterior = existente.data();

        const mismaOperacion =
          anterior.creado_por === operador.uid &&
          anterior.operacion_id === operacionId &&
          anterior.conductor_id === destinatario.conductor_id &&
          anterior.titulo === contenido.titulo &&
          anterior.mensaje_corto === contenido.mensaje_corto &&
          anterior.contenido === contenido.contenido &&
          anterior.accion === contenido.accion &&
          anterior.imagen_url === contenido.imagen_url &&
          anterior.tipo_envio === "individual";

        if (!mismaOperacion) {
          throw new HttpsError(
            "already-exists",
            "El identificador ya pertenece a otro comunicado."
          );
        }

        return {
          yaExistia: true,
          estado: anterior.estado,
        };
      }

      transaction.create(comunicadoRef, {
        operacion_id: operacionId,

        titulo: contenido.titulo,
        mensaje_corto: contenido.mensaje_corto,
        contenido: contenido.contenido,
        imagen_url: contenido.imagen_url,
        accion: contenido.accion,

        tipo_envio: "individual",
        segmento: "individual",
        conductor_id: destinatario.conductor_id,

        creado_por: operador.uid,
        creado_por_nombre: operador.nombre,
        creado_por_rol: operador.rol,
        creado_en: fecha,

        estado: "pendiente",

        total_destinatarios: 1,
        total_enviados_fcm: 0,
        total_fallidos: 0,
        total_sin_token: 0,
        total_leidos: 0,
      });

      transaction.create(destinatarioRef, {
        comunicado_id: comunicadoId,
        conductor_id: destinatario.conductor_id,

        asignado_en: fecha,

        estado_envio: "pendiente",

        leido: false,
        leido_en: null,
      });

      return {
        yaExistia: false,
        estado: "pendiente",
      };
    }
  );

  console.info(
    "[COMUNICADOS] Almacenamiento procesado",
    {
      comunicadoId,
      yaExistia: resultado.yaExistia,
      estado: resultado.estado,
    }
  );

  return {
    comunicadoId,
    destinatarioId: destinatarioRef.id,
    yaExistia: resultado.yaExistia,
    estado: resultado.estado,
  };
}

// ======================================================
// ENVIAR NOTIFICACIÓN DE COMUNICADO
// ======================================================

async function enviarNotificacionComunicado(
  comunicadoId,
  destinatario,
  contenido
) {
  if (!destinatario.token) {
    console.info(
      "[COMUNICADOS] Destinatario sin token FCM",
      { comunicadoId }
    );

    return {
      estado: "sin_token",
      mensajeId: null,
      codigoError: null,
    };
  }

  const mensaje = {
    token: destinatario.token,

   notification: {
     title: contenido.titulo,
     body: contenido.mensaje_corto,
   },

    data: {
      tipo: "comunicado",
      comunicado_id: comunicadoId,
    },

    android: {
      priority: "high",
      ttl: 24 * 60 * 60 * 1000,

      notification: {
        channelId: "metax_comunicados_v2",
        sound: "default",
        clickAction: "FLUTTER_NOTIFICATION_CLICK",
      },
    },
  };

  try {
    const mensajeId = await admin
      .messaging()
      .send(mensaje);

    console.info(
      "[COMUNICADOS] Envío aceptado por FCM",
      { comunicadoId }
    );

    return {
      estado: "enviado_fcm",
      mensajeId,
      codigoError: null,
    };

  } catch (error) {
    const codigoError =
      typeof error.code === "string"
        ? error.code
        : "error_desconocido";

    console.warn(
      "[COMUNICADOS] Error de envío FCM",
      {
        comunicadoId,
        codigoError,
      }
    );

    return {
      estado: "fallido",
      mensajeId: null,
      codigoError,
    };
  }
}

// ======================================================
// REGISTRAR RESULTADO DEL ENVÍO INDIVIDUAL
// ======================================================

async function registrarResultadoComunicado(
  comunicadoId,
  destinatarioId,
  resultado
) {
  const estadosValidos = [
    "enviado_fcm",
    "sin_token",
    "fallido",
  ];

  if (!estadosValidos.includes(resultado.estado)) {
    throw new HttpsError(
      "internal",
      "Resultado de envío no válido."
    );
  }

  const db = admin.firestore();

  const comunicadoRef = db
    .collection("comunicados")
    .doc(comunicadoId);

  const destinatarioRef = db
    .collection("comunicados_destinatarios")
    .doc(destinatarioId);

  const fecha =
    admin.firestore.FieldValue.serverTimestamp();

  await db.runTransaction(async (transaction) => {
    const comunicadoSnap =
      await transaction.get(comunicadoRef);

    const destinatarioSnap =
      await transaction.get(destinatarioRef);

    if (
      !comunicadoSnap.exists ||
      !destinatarioSnap.exists
    ) {
      throw new HttpsError(
        "not-found",
        "No se encontró el comunicado o su destinatario."
      );
    }

    const destinatario = destinatarioSnap.data();

    if (destinatario.comunicado_id !== comunicadoId) {
      throw new HttpsError(
        "internal",
        "El destinatario no corresponde al comunicado."
      );
    }

    if (destinatario.estado_envio !== "pendiente") {
      return;
    }

    transaction.update(destinatarioRef, {
      estado_envio: resultado.estado,
      fcm_mensaje_id: resultado.mensajeId ?? null,
      codigo_error: resultado.codigoError ?? null,
      procesado_en: fecha,
    });

    transaction.update(comunicadoRef, {
      estado: "procesado",

      total_enviados_fcm:
        resultado.estado === "enviado_fcm" ? 1 : 0,

      total_fallidos:
        resultado.estado === "fallido" ? 1 : 0,

      total_sin_token:
        resultado.estado === "sin_token" ? 1 : 0,

      procesado_en: fecha,
    });
  });

  console.info(
    "[COMUNICADOS] Resultado procesado",
    {
      comunicadoId,
      estado: resultado.estado,
    }
  );
}

// ======================================================
// VALIDAR IDENTIFICADOR DE OPERACIÓN
// ======================================================

function validarOperacionComunicado(operacionId) {
  if (
    typeof operacionId !== "string" ||
    !/^[a-zA-Z0-9]{20}$/.test(operacionId)
  ) {
    throw new HttpsError(
      "invalid-argument",
      "El identificador de operación no es válido."
    );
  }

  return operacionId;
}

// ======================================================
// GENERAR IDENTIFICADOR ÚNICO DEL COMUNICADO
// ======================================================

function generarIdComunicado(operadorId, operacionId) {
  const crypto = require("node:crypto");

  return crypto
    .createHash("sha256")
    .update(`${operadorId}:${operacionId}`)
    .digest("hex");
}

// ======================================================
// ENVIAR COMUNICADO
// ======================================================

exports.enviarComunicado = onCall(
  {
    region: "us-central1",
    timeoutSeconds: 540,
  },

  async (request) => {
    try {
      const contenido =
        validarContenidoComunicado(request.data);

      const operador =
        await verificarPermisoComunicados(
          request,
          contenido.tipo_envio
        );


      const operacionId =
        validarOperacionComunicado(
          request.data.operacion_id
        );

      // ==================================================
      // PROCESAMIENTO DE COMUNICADOS MASIVOS
      // ==================================================

      if (contenido.tipo_envio === "masivo") {

        if (request.data.conductor_id != null) {
          throw new HttpsError(
            "invalid-argument",
            "El envío masivo no admite un destinatario individual."
          );
        }

        console.info(
          "[COMUNICADOS][MASIVO] Operación solicitada",
          {
            rol: operador.rol,
            segmento: request.data.segmento,
          }
        );

        const preparacion =
          await prepararComunicadoMasivo(
            contenido,
            operador,
            operacionId,
            request.data
          );

        // Una operación finalizada no debe volver a enviarse.

        if (preparacion.estado === "procesado") {

          console.info(
            "[COMUNICADOS][MASIVO] Operación existente finalizada",
            {
              comunicadoId:
                preparacion.comunicadoId,
            }
          );

          return preparacion;
        }

        // No iniciar FCM si las asignaciones
        // todavía no están completamente almacenadas.

        if (
          !["pendiente", "procesando"].includes(
            preparacion.estado
          ) ||
          preparacion.total_asignados !==
            preparacion.total_destinatarios
        ) {

          console.warn(
            "[COMUNICADOS][MASIVO] Preparación pendiente",
            {
              comunicadoId:
                preparacion.comunicadoId,
              estado: preparacion.estado,
            }
          );

          return preparacion;
        }

        const resultado =
          await procesarComunicadoMasivo(
            preparacion.comunicadoId
          );

        console.info(
          "[COMUNICADOS][MASIVO] Resultado de ejecución",
          {
            comunicadoId:
              resultado.comunicadoId,

            estado: resultado.estado,

            totalDestinatarios:
              resultado.total_destinatarios,

            enviados:
              resultado.total_enviados_fcm,

            fallidos:
              resultado.total_fallidos,

            sinToken:
              resultado.total_sin_token,

            inciertos:
              resultado.total_inciertos,

            noElegibles:
              resultado.total_no_elegibles,
          }
        );

        return {
          ...resultado,
          yaExistia: preparacion.yaExistia,
        };
      }

      // ==================================================
      // PROCESAMIENTO DE COMUNICADOS INDIVIDUALES
      // ==================================================


      const destinatario =
        await obtenerDestinatarioIndividual(
          request.data.conductor_id
        );

      const registro =
        await guardarComunicadoIndividual(
          contenido,
          operador,
          destinatario,
          operacionId
        );

      // Evitar repetir una operación existente.
      if (registro.yaExistia) {
        console.info(
          "[COMUNICADOS] Operación existente",
          {
            comunicadoId: registro.comunicadoId,
            estado: registro.estado,
          }
        );

        return {
          guardado: true,
          yaExistia: true,
          comunicadoId: registro.comunicadoId,
          estado: registro.estado,
        };
      }

      // Enviar la notificación.
     const resultado =
       await enviarNotificacionComunicado(
         registro.comunicadoId,
         destinatario,
         contenido
       );

      // Registrar el resultado.
      await registrarResultadoComunicado(
        registro.comunicadoId,
        registro.destinatarioId,
        resultado
      );

      console.info(
        "[COMUNICADOS] Operación finalizada",
        {
          comunicadoId: registro.comunicadoId,
          estado: resultado.estado,
        }
      );

      return {
        guardado: true,
        yaExistia: false,
        comunicadoId: registro.comunicadoId,
        estado: "procesado",
        estado_envio: resultado.estado,
      };

    } catch (error) {
      if (error instanceof HttpsError) {
        throw error;
      }

      console.error(
        "[COMUNICADOS] Error procesando comunicado",
        {
          codigo: error.code || "desconocido",
        }
      );

      throw new HttpsError(
        "internal",
        "No se pudo confirmar el resultado de la operación."
      );
    }
  }
);

// ======================================================
// CONSULTAR COMUNICADO ASIGNADO AL CONDUCTOR
// ======================================================

exports.obtenerComunicadoConductor = onCall(
  {
    region: "us-central1",
  },

  async (request) => {
    try {
      // 1. Verificar autenticación.
      if (!request.auth) {
        throw new HttpsError(
          "unauthenticated",
          "Debes iniciar sesión."
        );
      }

      // La identidad se obtiene exclusivamente de Firebase Auth.
      const conductorId = request.auth.uid;

      const comunicadoId =
        request.data?.comunicado_id;

      // 2. Validar identificador del comunicado.
      if (
        typeof comunicadoId !== "string" ||
        !/^[a-f0-9]{64}$/.test(comunicadoId)
      ) {
        throw new HttpsError(
          "invalid-argument",
          "El identificador del comunicado no es válido."
        );
      }

      console.info(
        "[COMUNICADOS][CONSULTA] Consulta iniciada"
      );

      const db = admin.firestore();

      // 3. Verificar estado del conductor.
      const conductorSnap = await db
        .collection("Drivers")
        .doc(conductorId)
        .get();

      if (
        !conductorSnap.exists ||
        conductorSnap.data().Verificacion_Status !== "activado"
      ) {
        throw new HttpsError(
          "permission-denied",
          "No tienes autorización para consultar comunicados."
        );
      }

      if (
        conductorSnap.data()["38_Esta_bloqueado"] === true
      ) {
        throw new HttpsError(
          "permission-denied",
          "No tienes autorización para consultar comunicados."
        );
      }

      // 4. Verificar asignación al conductor autenticado.
      const destinatarioSnap = await db
        .collection("comunicados_destinatarios")
        .doc(`${comunicadoId}_${conductorId}`)
        .get();

      if (!destinatarioSnap.exists) {
        throw new HttpsError(
          "not-found",
          "El comunicado no está disponible."
        );
      }

      const destinatario = destinatarioSnap.data();

      if (
        destinatario.conductor_id !== conductorId ||
        destinatario.comunicado_id !== comunicadoId
      ) {
        throw new HttpsError(
          "not-found",
          "El comunicado no está disponible."
        );
      }

      // 5. Consultar contenido autorizado.
      const comunicadoSnap = await db
        .collection("comunicados")
        .doc(comunicadoId)
        .get();

      if (!comunicadoSnap.exists) {
        throw new HttpsError(
          "not-found",
          "El comunicado no está disponible."
        );
      }


      const comunicado = comunicadoSnap.data();

      // Verificar disponibilidad de comunicados masivos.
      // No entregar contenido mientras las asignaciones
      // estén incompletas.

      if (comunicado.tipo_envio === "masivo") {

        const disponible =
          ["pendiente", "procesando", "procesado"]
            .includes(comunicado.estado) &&
          Number.isSafeInteger(
            comunicado.total_destinatarios
          ) &&
          comunicado.total_destinatarios > 0 &&
          comunicado.total_asignados ===
            comunicado.total_destinatarios;

        if (!disponible) {
          throw new HttpsError(
            "not-found",
            "El comunicado no está disponible."
          );
        }
      }

      // Validación adicional para comunicados individuales.

      if (
        comunicado.tipo_envio === "individual" &&
        comunicado.conductor_id !== conductorId
      ) {
        throw new HttpsError(
          "not-found",
          "El comunicado no está disponible."
        );
      }

      console.info(
        "[COMUNICADOS][CONSULTA] Consulta autorizada"
      );

      // 6. Entregar exclusivamente los campos necesarios.
      return {
        comunicado_id: comunicadoId,
        titulo: comunicado.titulo,
        mensaje_corto: comunicado.mensaje_corto,
        contenido: comunicado.contenido,
        imagen_url: comunicado.imagen_url ?? null,
        accion: comunicado.accion ?? "ninguna",

        creado_en:
          comunicado.creado_en?.toMillis() ?? null,

        leido: destinatario.leido === true,

        leido_en:
          destinatario.leido_en?.toMillis() ?? null,
      };

    } catch (error) {
      if (error instanceof HttpsError) {
        console.warn(
          "[COMUNICADOS][CONSULTA] Consulta rechazada",
          {
            codigo: error.code,
          }
        );

        throw error;
      }

      console.error(
        "[COMUNICADOS][CONSULTA] Error de consulta",
        {
          codigo: error.code || "desconocido",
        }
      );

      throw new HttpsError(
        "internal",
        "No se pudo consultar el comunicado."
      );
    }
  }
);

// ======================================================
// LISTAR COMUNICADOS ASIGNADOS AL CONDUCTOR
// ======================================================

exports.listarComunicadosConductor = onCall(
  {
    region: "us-central1",
  },

  async (request) => {
    try {
      if (!request.auth) {
        throw new HttpsError(
          "unauthenticated",
          "Debes iniciar sesión."
        );
      }

      const conductorId = request.auth.uid;
      const db = admin.firestore();

      console.info(
        "[COMUNICADOS][BANDEJA] Consulta iniciada"
      );

      // Verificar autorización del conductor.

      const conductorSnap = await db
        .collection("Drivers")
        .doc(conductorId)
        .get();

      if (
        !conductorSnap.exists ||
        conductorSnap.data().Verificacion_Status !== "activado" ||
        conductorSnap.data()["38_Esta_bloqueado"] === true
      ) {
        throw new HttpsError(
          "permission-denied",
          "No tienes autorización para consultar comunicados."
        );
      }

      // Consultar exclusivamente sus asignaciones.

      const destinatariosSnap = await db
        .collection("comunicados_destinatarios")
        .where("conductor_id", "==", conductorId)
        .get();

      if (destinatariosSnap.empty) {
        return {
          comunicados: [],
          total: 0,
          total_sin_leer: 0,
        };
      }

      const asignaciones = new Map();

      for (const doc of destinatariosSnap.docs) {
        const datos = doc.data();
        const comunicadoId = datos.comunicado_id;

        if (
          typeof comunicadoId !== "string" ||
          !/^[a-f0-9]{64}$/.test(comunicadoId) ||
          datos.conductor_id !== conductorId ||
          doc.id !== `${comunicadoId}_${conductorId}`
        ) {
          continue;
        }

        if (datos.estado_envio === "no_elegible") {
          continue;
        }

        asignaciones.set(comunicadoId, datos);
      }

      const referencias = Array.from(
        asignaciones.keys(),
        (id) => db.collection("comunicados").doc(id)
      );

      const comunicados = [];

      // Consultar los comunicados asignados.

      const tamanoLote = 100;

      for (
        let inicio = 0;
        inicio < referencias.length;
        inicio += tamanoLote
      ) {
        const lote = referencias.slice(
          inicio,
          inicio + tamanoLote
        );

        const documentos = await db.getAll(
          ...lote,
          {
            fieldMask: [
              "titulo",
              "mensaje_corto",
              "creado_en",
              "tipo_envio",
              "conductor_id",
              "estado",
              "total_destinatarios",
              "total_asignados",
            ],
          }
        );

        for (const doc of documentos) {
          if (!doc.exists) continue;

          const comunicado = doc.data();
          const destinatario = asignaciones.get(doc.id);

          if (!destinatario) continue;

          // Verificar disponibilidad del comunicado.

          if (comunicado.tipo_envio === "individual") {
            if (
              comunicado.conductor_id !== conductorId
            ) {
              continue;
            }
          } else if (
            comunicado.tipo_envio === "masivo"
          ) {
            const disponible =
              ["pendiente", "procesando", "procesado"]
                .includes(comunicado.estado) &&
              Number.isSafeInteger(
                comunicado.total_destinatarios
              ) &&
              comunicado.total_destinatarios > 0 &&
              comunicado.total_asignados ===
                comunicado.total_destinatarios;

            if (!disponible) continue;
          } else {
            continue;
          }

          if (
            typeof comunicado.titulo !== "string" ||
            typeof comunicado.mensaje_corto !== "string"
          ) {
            continue;
          }

                    comunicados.push({
                      comunicado_id: doc.id,

                      titulo: comunicado.titulo,

                      mensaje_corto: comunicado.mensaje_corto,

                      creado_en:
                        comunicado.creado_en?.toMillis() ?? null,

                      recibido: destinatario.recibido === true,

                      leido: destinatario.leido === true,
                    });
        }
      }

      // Ordenar del más reciente al más antiguo.

      comunicados.sort(
        (a, b) =>
          (b.creado_en ?? 0) - (a.creado_en ?? 0)
      );

      const totalSinLeer = comunicados.filter(
        (comunicado) => !comunicado.leido
      ).length;

      console.info(
        "[COMUNICADOS][BANDEJA] Consulta completada",
        {
          total: comunicados.length,
          totalSinLeer,
        }
      );

      return {
        comunicados,
        total: comunicados.length,
        total_sin_leer: totalSinLeer,
      };

    } catch (error) {
      if (error instanceof HttpsError) {
        throw error;
      }

      console.error(
        "[COMUNICADOS][BANDEJA] Error de consulta",
        {
          codigo: error.code || "desconocido",
        }
      );

      throw new HttpsError(
        "internal",
        "No fue posible consultar los comunicados."
      );
    }
  }
);

// ======================================================
// CONFIRMAR RECEPCIÓN Y LECTURA DE COMUNICADOS
// ======================================================

exports.confirmarComunicadoConductor = onCall(
  {
    region: "us-central1",
  },

  async (request) => {
    if (!request.auth) {
      throw new HttpsError(
        "unauthenticated",
        "Debes iniciar sesión."
      );
    }

    const conductorId = request.auth.uid;
    const comunicadoId = request.data?.comunicado_id;
    const tipo = request.data?.tipo;

    if (
      typeof comunicadoId !== "string" ||
      !/^[a-f0-9]{64}$/.test(comunicadoId) ||
      !["recepcion", "lectura"].includes(tipo)
    ) {
      throw new HttpsError(
        "invalid-argument",
        "Confirmación no válida."
      );
    }

    const db = admin.firestore();

    const conductorRef = db
      .collection("Drivers")
      .doc(conductorId);

    const comunicadoRef = db
      .collection("comunicados")
      .doc(comunicadoId);

    const destinatarioRef = db
      .collection("comunicados_destinatarios")
      .doc(`${comunicadoId}_${conductorId}`);

    const fecha =
      admin.firestore.FieldValue.serverTimestamp();

    const incrementar =
      admin.firestore.FieldValue.increment;

    try {
      const resultado = await db.runTransaction(
        async (transaction) => {
          const conductorSnap =
            await transaction.get(conductorRef);

          const destinatarioSnap =
            await transaction.get(destinatarioRef);

          const comunicadoSnap =
            await transaction.get(comunicadoRef);

          if (
            !conductorSnap.exists ||
            conductorSnap.data().Verificacion_Status !== "activado" ||
            conductorSnap.data()["38_Esta_bloqueado"] === true
          ) {
            throw new HttpsError(
              "permission-denied",
              "Conductor no autorizado."
            );
          }

          if (
            !destinatarioSnap.exists ||
            !comunicadoSnap.exists
          ) {
            throw new HttpsError(
              "not-found",
              "El comunicado no está disponible."
            );
          }

          const destinatario = destinatarioSnap.data();
          const comunicado = comunicadoSnap.data();

          if (
            destinatario.conductor_id !== conductorId ||
            destinatario.comunicado_id !== comunicadoId ||
            destinatario.estado_envio === "no_elegible"
          ) {
            throw new HttpsError(
              "permission-denied",
              "Comunicado no autorizado."
            );
          }

          if (comunicado.tipo_envio === "individual") {
            if (comunicado.conductor_id !== conductorId) {
              throw new HttpsError(
                "permission-denied",
                "Comunicado no autorizado."
              );
            }
          } else if (comunicado.tipo_envio === "masivo") {
            if (
              !["pendiente", "procesando", "procesado"]
                .includes(comunicado.estado) ||
              !Number.isSafeInteger(
                comunicado.total_destinatarios
              ) ||
              comunicado.total_destinatarios <= 0 ||
              comunicado.total_asignados !==
                comunicado.total_destinatarios
            ) {
              throw new HttpsError(
                "failed-precondition",
                "El comunicado no está disponible."
              );
            }
          } else {
            throw new HttpsError(
              "failed-precondition",
              "Tipo de comunicado no válido."
            );
          }

          const nuevaRecepcion =
            destinatario.recibido !== true;

          const nuevaLectura =
            tipo === "lectura" &&
            destinatario.leido !== true;

          const cambiosDestinatario = {};
          const cambiosComunicado = {};

          // Una lectura también confirma la recepción.

          if (nuevaRecepcion) {
            cambiosDestinatario.recibido = true;
            cambiosDestinatario.recibido_en = fecha;

            cambiosComunicado.total_recibidos =
              incrementar(1);
          }

          if (nuevaLectura) {
            cambiosDestinatario.leido = true;
            cambiosDestinatario.leido_en = fecha;

            cambiosComunicado.total_leidos =
              incrementar(1);
          }

          if (nuevaRecepcion || nuevaLectura) {
            transaction.update(
              destinatarioRef,
              cambiosDestinatario
            );

            transaction.update(
              comunicadoRef,
              cambiosComunicado
            );
          }

          return {
            confirmado: true,
            recibido: true,
            leido:
              destinatario.leido === true ||
              nuevaLectura,
            nueva_recepcion: nuevaRecepcion,
            nueva_lectura: nuevaLectura,
          };
        }
      );

      console.info(
        "[COMUNICADOS][CONFIRMACION] Operación completada",
        {
          comunicadoId,
          tipo,
          nuevaRecepcion: resultado.nueva_recepcion,
          nuevaLectura: resultado.nueva_lectura,
        }
      );

      return resultado;

    } catch (error) {
      if (error instanceof HttpsError) {
        throw error;
      }

      console.error(
        "[COMUNICADOS][CONFIRMACION] Error",
        {
          codigo: error.code || "desconocido",
        }
      );

      throw new HttpsError(
        "internal",
        "No se pudo confirmar el comunicado."
      );
    }
  }
);

// ======================================================
// HISTORIAL DE COMUNICADOS PARA ADMINISTRADOR
// ======================================================

exports.listarHistorialComunicados = onCall(
  { region: "us-central1" },
  async (request) => {
    await verificarPermisoComunicados(request, "individual");

    try {
      const snapshot = await admin.firestore()
        .collection("comunicados")
        .orderBy("creado_en", "desc")
        .limit(50)
        .get();

      const comunicados = snapshot.docs.map((doc) => {
        const datos = doc.data();

        const total = datos.total_destinatarios ?? 0;
        const recibidos = datos.total_recibidos ?? 0;
        const leidos = datos.total_leidos ?? 0;

        return {
          comunicado_id: doc.id,
          titulo: datos.titulo,
          mensaje_corto: datos.mensaje_corto,
          tipo_envio: datos.tipo_envio,
          segmento: datos.segmento ?? null,
          estado: datos.estado,
          creado_por_nombre: datos.creado_por_nombre ?? "",
          creado_en: datos.creado_en?.toMillis() ?? null,

          total_destinatarios: total,
          total_recibidos: recibidos,
          total_sin_confirmar: Math.max(0, total - recibidos),
          total_leidos: leidos,

          total_enviados_fcm: datos.total_enviados_fcm ?? 0,
          total_fallidos: datos.total_fallidos ?? 0,
          total_sin_token: datos.total_sin_token ?? 0,
          total_inciertos: datos.total_inciertos ?? 0,
          total_no_elegibles: datos.total_no_elegibles ?? 0,
        };
      });

      console.info("[COMUNICADOS][HISTORIAL] Consulta completada", {
        total: comunicados.length,
      });

      return { comunicados };

    } catch (error) {
      console.error("[COMUNICADOS][HISTORIAL] Error", {
        codigo: error.code || "desconocido",
      });

      throw new HttpsError(
        "internal",
        "No fue posible consultar el historial."
      );
    }
  }
);

// ======================================================
// CONSULTAR DETALLE DE COMUNICADO PARA ADMINISTRADOR
// ======================================================

exports.obtenerDetalleComunicadoAdmin = onCall(
  { region: "us-central1" },
  async (request) => {
    await verificarPermisoComunicados(request, "individual");

    const comunicadoId = request.data?.comunicado_id;

    if (
      typeof comunicadoId !== "string" ||
      !/^[a-f0-9]{64}$/.test(comunicadoId)
    ) {
      throw new HttpsError(
        "invalid-argument",
        "Identificador de comunicado no válido."
      );
    }

    try {
      const db = admin.firestore();

      const documento = await db
        .collection("comunicados")
        .doc(comunicadoId)
        .get();

      if (!documento.exists) {
        throw new HttpsError(
          "not-found",
          "El comunicado no existe."
        );
      }

      const comunicado = documento.data();

      const snapshot = await db
        .collection("comunicados_destinatarios")
        .where("comunicado_id", "==", comunicadoId)
        .get();

      const ids = [...new Set(
        snapshot.docs
          .map((doc) => doc.data().conductor_id)
          .filter((id) =>
            typeof id === "string" &&
            id.length > 0 &&
            !id.includes("/")
          )
      )];

      const conductores = new Map();

      for (let i = 0; i < ids.length; i += 100) {
        const referencias = ids
          .slice(i, i + 100)
          .map((id) => db.collection("Drivers").doc(id));

        const documentos = await db.getAll(
          ...referencias,
          {
            fieldMask: [
              "01_Nombres",
              "02_Apellidos",
              "vehiculoActivoId",
            ],
          }
        );

        for (const doc of documentos) {
          if (doc.exists) {
            conductores.set(doc.id, doc.data());
          }
        }
      }

      const destinatarios = snapshot.docs.map((doc) => {
        const datos = doc.data();

        const conductor =
          conductores.get(datos.conductor_id) ?? {};

        const nombre = (
          `${conductor["01_Nombres"] || ""} ` +
          `${conductor["02_Apellidos"] || ""}`
        ).trim();

        const leido = datos.leido === true;
        const recibido = datos.recibido === true || leido;

        return {
          conductor_id: datos.conductor_id,
          nombre: nombre || "Conductor sin información",
          placa: conductor.vehiculoActivoId ?? "",
          estado_envio: datos.estado_envio ?? "pendiente",

          recibido,
          recibido_en: datos.recibido_en?.toMillis() ?? null,

          leido,
          leido_en: datos.leido_en?.toMillis() ?? null,
        };
      });

      destinatarios.sort((a, b) =>
        a.nombre.localeCompare(b.nombre, "es")
      );

      console.info("[COMUNICADOS][DETALLE_ADMIN] Consulta completada", {
        comunicadoId,
        total: destinatarios.length,
      });

      return {
        comunicado: {
          comunicado_id: documento.id,
          titulo: comunicado.titulo,
          mensaje_corto: comunicado.mensaje_corto,
          contenido: comunicado.contenido,
          tipo_envio: comunicado.tipo_envio,
          segmento: comunicado.segmento ?? null,
          estado: comunicado.estado,
          accion: comunicado.accion ?? "ninguna",
          creado_por_nombre: comunicado.creado_por_nombre ?? "",
          creado_en: comunicado.creado_en?.toMillis() ?? null,
          total_destinatarios: comunicado.total_destinatarios ?? 0,
          total_recibidos: comunicado.total_recibidos ?? 0,
          total_leidos: comunicado.total_leidos ?? 0,
        },
        destinatarios,
      };

    } catch (error) {
      if (error instanceof HttpsError) throw error;

      console.error("[COMUNICADOS][DETALLE_ADMIN] Error", {
        codigo: error.code || "desconocido",
      });

      throw new HttpsError(
        "internal",
        "No fue posible consultar el detalle del comunicado."
      );
    }
  }
);