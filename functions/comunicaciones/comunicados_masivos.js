
"use strict";

const admin = require("firebase-admin");
const crypto = require("node:crypto");
const { HttpsError } = require("firebase-functions/v2/https");

const {
  obtenerCategoriaGuardada,
  calcularDestinatariosCategoria,
} = require("./categorias");

// ============================================================
// CONFIGURACIÓN DE ENVÍOS MASIVOS
// ============================================================

const TAMANO_LOTE_ALMACENAMIENTO = 200;

const COLECCION_COMUNICADOS = "comunicados";

const COLECCION_DESTINATARIOS =
  "comunicados_destinatarios";

// ============================================================
// VALIDAR SEGMENTO DEL ENVÍO MASIVO
// ============================================================

function validarSegmentoMasivo(datos) {

  if (!datos || typeof datos !== "object" ||
      Array.isArray(datos)) {
    throw new HttpsError(
      "invalid-argument",
      "Solicitud de envío masivo no válida."
    );
  }

  const segmento = datos.segmento;

  if (segmento === "general") {

    if (datos.categoria_id != null) {
      throw new HttpsError(
        "invalid-argument",
        "El envío general no requiere una categoría."
      );
    }

    return {
      segmento: "general",
      categoria_id: null,
    };
  }

  if (segmento === "categoria") {

    const categoriaId = datos.categoria_id;

    if (
      typeof categoriaId !== "string" ||
      !/^[a-f0-9]{64}$/.test(categoriaId)
    ) {
      throw new HttpsError(
        "invalid-argument",
        "Identificador de categoría no válido."
      );
    }

    return {
      segmento: "categoria",
      categoria_id: categoriaId,
    };
  }

  throw new HttpsError(
    "invalid-argument",
    "Segmento de envío masivo no autorizado."
  );
}

// ============================================================
// GENERAR HUELLA DE LA OPERACIÓN
// ============================================================

function generarHuellaMasiva(contenido, segmento) {

  const datos = {
    tipo_envio: "masivo",
    titulo: contenido.titulo,
    mensaje_corto: contenido.mensaje_corto,
    contenido: contenido.contenido,
    accion: contenido.accion,
    imagen_url: contenido.imagen_url ?? null,
    segmento: segmento.segmento,
    categoria_id: segmento.categoria_id,
  };

  return crypto
    .createHash("sha256")
    .update(JSON.stringify(datos))
    .digest("hex");
}

// ============================================================
// GENERAR IDENTIFICADOR DEL COMUNICADO
// ============================================================

function generarIdMasivo(operadorId, operacionId) {

  return crypto
    .createHash("sha256")
    .update(`${operadorId}:${operacionId}`)
    .digest("hex");
}

// ============================================================
// VERIFICAR OPERACIÓN EXISTENTE
// ============================================================

function verificarOperacionMasivaExistente(
  documento,
  operador,
  operacionId,
  huella
) {

  const datos = documento.data();

  if (
    datos.tipo_envio !== "masivo" ||
    datos.creado_por !== operador.uid ||
    datos.operacion_id !== operacionId ||
    datos.huella_operacion !== huella
  ) {
    throw new HttpsError(
      "already-exists",
      "El identificador pertenece a otra operación."
    );
  }

  return {
    guardado: true,
    yaExistia: true,
    comunicadoId: documento.id,
    estado: datos.estado,
    total_destinatarios:
      datos.total_destinatarios ?? 0,
    total_asignados:
      datos.total_asignados ?? 0,
    total_enviados_fcm:
      datos.total_enviados_fcm ?? 0,
    total_fallidos:
      datos.total_fallidos ?? 0,
    total_sin_token:
      datos.total_sin_token ?? 0,
    total_inciertos:
      datos.total_inciertos ?? 0,

    total_no_elegibles:
      datos.total_no_elegibles ?? 0,
  };
}

// ============================================================
// RESOLVER DESTINATARIOS DESDE EL BACKEND
// ============================================================

async function resolverDestinatariosMasivos(segmento) {

  let categoria;

  if (segmento.segmento === "general") {

    categoria = {
      nombre: "Todos los conductores",
      tipo: "general",
    };

  } else {

    categoria = await obtenerCategoriaGuardada(
      segmento.categoria_id
    );
  }

  const resultado =
    await calcularDestinatariosCategoria(categoria);

  if (
    !Array.isArray(resultado.destinatarios) ||
    resultado.destinatarios.length === 0
  ) {
    throw new HttpsError(
      "failed-precondition",
      "No existen conductores elegibles para este comunicado."
    );
  }

  // Protección adicional contra destinatarios duplicados.

  const unicos = new Map();

  for (const destinatario of resultado.destinatarios) {

    const id = destinatario.conductor_id;

    if (
      typeof id !== "string" ||
      !id ||
      id.length > 128 ||
      id !== id.trim() ||
      id.includes("/") ||
      id === "." ||
      id === ".."
    ) {
      throw new HttpsError(
        "internal",
        "Se encontró un destinatario no válido."
      );
    }

    unicos.set(id, destinatario);
  }

  const destinatarios = [...unicos.values()];

  const totalSinToken = destinatarios.filter(
    destinatario => !destinatario.token
  ).length;

  const resumen = {
    ...resultado.resumen,
    total_destinatarios: destinatarios.length,
    total_con_token:
      destinatarios.length - totalSinToken,
    total_sin_token: totalSinToken,
  };

  console.info(
    "[COMUNICADOS][MASIVO] Destinatarios calculados",
    {
      segmento: segmento.segmento,
      ...resumen,
    }
  );

  return {
    categoria,
    destinatarios,
    resumen,
  };
}

// ============================================================
// REGISTRAR COMUNICADO PRINCIPAL
// ============================================================

async function registrarComunicadoMasivo({
  contenido,
  operador,
  operacionId,
  comunicadoId,
  segmento,
  huella,
   categoria,
   resumen,
   destinatarios,
 }) {

  const db = admin.firestore();

  const referencia = db
    .collection(COLECCION_COMUNICADOS)
    .doc(comunicadoId);

  return db.runTransaction(async transaction => {

    const existente =
      await transaction.get(referencia);

    if (existente.exists) {

      return verificarOperacionMasivaExistente(
        existente,
        operador,
        operacionId,
        huella
      );
    }

    const fecha =
      admin.firestore.FieldValue.serverTimestamp();

    transaction.create(referencia, {

      operacion_id: operacionId,
      huella_operacion: huella,

      titulo: contenido.titulo,
      mensaje_corto: contenido.mensaje_corto,
      contenido: contenido.contenido,
      accion: contenido.accion,
      imagen_url: contenido.imagen_url ?? null,

      tipo_envio: "masivo",

      segmento: segmento.segmento,
      categoria_id: segmento.categoria_id,

      categoria_nombre: categoria.nombre,
      categoria_tipo: categoria.tipo,

      categoria_configuracion: categoria,

      creado_por: operador.uid,
      creado_por_nombre: operador.nombre,
      creado_por_rol: operador.rol,
      creado_en: fecha,

      estado: "preparando",

      resumen_seleccion: resumen,

            destinatarios_originales: destinatarios.map(
              destinatario => ({
                conductor_id: destinatario.conductor_id,
                tenia_token: Boolean(destinatario.token),
              })
            ),

      total_destinatarios:
        resumen.total_destinatarios,

      total_asignados: 0,
      total_enviados_fcm: 0,
      total_fallidos: 0,
      total_sin_token: 0,
        total_inciertos: 0,
        total_no_elegibles: 0,
        total_leidos: 0,

      actualizado_en: fecha,
    });

    return {
      guardado: true,
      yaExistia: false,
      comunicadoId,
      estado: "preparando",
    };
  });
}

// ============================================================
// ALMACENAR DESTINATARIOS POR LOTES
// ============================================================


async function almacenarDestinatariosMasivos(
  comunicadoId
) {

  const db = admin.firestore();

  const comunicadoRef = db
    .collection(COLECCION_COMUNICADOS)
    .doc(comunicadoId);

  while (true) {

    const avance = await db.runTransaction(
      async transaction => {

        const documento =
          await transaction.get(comunicadoRef);

        if (!documento.exists) {
          throw new HttpsError(
            "internal",
            "No se encontró el comunicado masivo."
          );
        }

                const datos = documento.data();

                if (datos.tipo_envio !== "masivo") {
                  throw new HttpsError(
                    "failed-precondition",
                    "El comunicado no corresponde a un envío masivo."
                  );
                }

                const preparacionRecuperable =
          datos.estado === "preparando" ||
          (
            datos.estado === "interrumpido" &&
            datos.fase_interrumpida === "preparacion"
          );

        // Otra ejecución pudo completar la preparación.

        if (!preparacionRecuperable) {

          return {
            finalizado: true,
            totalAsignados: datos.total_asignados,
            totalSinToken: datos.total_sin_token,
            estado: datos.estado,
          };
        }

        const destinatarios =
          datos.destinatarios_originales;

        const totalAsignados =
          datos.total_asignados;

        const totalSinToken =
          datos.total_sin_token;

        if (
          !Array.isArray(destinatarios) ||
          destinatarios.length === 0 ||
          destinatarios.length !==
            datos.total_destinatarios ||
          !Number.isSafeInteger(totalAsignados) ||
          totalAsignados < 0 ||
          totalAsignados > destinatarios.length ||
          !Number.isSafeInteger(totalSinToken) ||
          totalSinToken < 0 ||
          totalSinToken > totalAsignados
        ) {
          throw new HttpsError(
            "internal",
            "La preparación almacenada no es válida."
          );
        }

        const ids = new Set();

        for (const destinatario of destinatarios) {

          const id = destinatario?.conductor_id;

          if (
            typeof id !== "string" ||
            !id ||
            id.length > 128 ||
            id !== id.trim() ||
            id.includes("/") ||
            id === "." ||
            id === ".." ||
            ids.has(id) ||
            typeof destinatario.tenia_token !== "boolean"
          ) {
            throw new HttpsError(
              "internal",
              "La selección original contiene datos inválidos."
            );
          }

          ids.add(id);
        }

        const sinTokenConfirmados = destinatarios
          .slice(0, totalAsignados)
          .filter(d => !d.tenia_token)
          .length;

        if (sinTokenConfirmados !== totalSinToken) {
          throw new HttpsError(
            "internal",
            "Los contadores de preparación no coinciden."
          );
        }

        const fecha =
          admin.firestore.FieldValue.serverTimestamp();

        // Todas las asignaciones fueron almacenadas.

        if (totalAsignados === destinatarios.length) {

          transaction.update(comunicadoRef, {

                        estado: "pendiente",

                        total_sin_token: 0,

                        fase_interrumpida:
              admin.firestore.FieldValue.delete(),

            preparacion_finalizada_en: fecha,

            actualizado_en: fecha,
          });

          return {
            finalizado: true,
            totalAsignados,
            totalSinToken,
            estado: "pendiente",
          };
        }

        // Recuperar exactamente el siguiente lote.

        const lote = destinatarios.slice(
          totalAsignados,
          totalAsignados +
            TAMANO_LOTE_ALMACENAMIENTO
        );

        let sinTokenLote = 0;

        for (const destinatario of lote) {

          const referencia = db
            .collection(COLECCION_DESTINATARIOS)
            .doc(
              `${comunicadoId}_${destinatario.conductor_id}`
            );

          if (!destinatario.tenia_token) {
            sinTokenLote++;
          }

          transaction.create(referencia, {

            comunicado_id: comunicadoId,

            conductor_id:
              destinatario.conductor_id,

            asignado_en: fecha,

            estado_envio: "pendiente",

            fcm_mensaje_id: null,
            codigo_error: null,

            procesado_en: null,

            leido: false,
            leido_en: null,
          });
        }

        const nuevoTotal =
          totalAsignados + lote.length;

        const nuevoTotalSinToken =
          totalSinToken + sinTokenLote;

        // Asignaciones y contadores se confirman
        // dentro de la misma transacción.

        transaction.update(comunicadoRef, {

          estado: "preparando",

          fase_interrumpida:
            admin.firestore.FieldValue.delete(),

          total_asignados: nuevoTotal,

          total_sin_token: nuevoTotalSinToken,

          actualizado_en: fecha,
        });

        return {
          finalizado: false,
          cantidadLote: lote.length,
          totalAsignados: nuevoTotal,
          totalSinToken: nuevoTotalSinToken,
          totalEsperado: destinatarios.length,
        };
      }
    );

    if (avance.finalizado) {

      console.info(
        "[COMUNICADOS][MASIVO] Preparación confirmada",
        {
          comunicadoId,
          estado: avance.estado,
          totalAsignados: avance.totalAsignados,
          totalSinToken: avance.totalSinToken,
        }
      );

      return avance;
    }

    console.info(
      "[COMUNICADOS][MASIVO] Lote confirmado",
      {
        comunicadoId,
        cantidadLote: avance.cantidadLote,
        totalAsignados: avance.totalAsignados,
        totalSinToken: avance.totalSinToken,
        totalEsperado: avance.totalEsperado,
      }
    );
  }
}


// ============================================================
// MARCAR PREPARACIÓN INTERRUMPIDA
// ============================================================

async function marcarPreparacionInterrumpida(
  comunicadoId
) {

  const db = admin.firestore();

  const referencia = db
    .collection(COLECCION_COMUNICADOS)
    .doc(comunicadoId);

  await db.runTransaction(async transaction => {

    const documento =
      await transaction.get(referencia);

    if (!documento.exists) {
      return;
    }

    const datos = documento.data();

    if (datos.estado !== "preparando") {
      return;
    }

    transaction.update(referencia, {

      estado: "interrumpido",

      fase_interrumpida: "preparacion",

      actualizado_en:
        admin.firestore.FieldValue.serverTimestamp(),
    });
  });
}

// ============================================================
// PREPARAR OPERACIÓN MASIVA
// ============================================================


async function prepararComunicadoMasivo(
  contenido,
  operador,
  operacionId,
  datos
) {

  if (
    !operador ||
    typeof operador.uid !== "string" ||
    !operador.uid ||
    !["Master", "operadorFull"].includes(operador.rol)
  ) {
    throw new HttpsError(
      "permission-denied",
      "No tienes permiso para realizar envíos masivos."
    );
  }

  if (
    !contenido ||
    contenido.tipo_envio !== "masivo" ||
    typeof operacionId !== "string" ||
    !/^[a-zA-Z0-9]{20}$/.test(operacionId)
  ) {
    throw new HttpsError(
      "invalid-argument",
      "Operación masiva no válida."
    );
  }

  const segmento = validarSegmentoMasivo(datos);

  const huella = generarHuellaMasiva(
    contenido,
    segmento
  );

  const comunicadoId = generarIdMasivo(
    operador.uid,
    operacionId
  );

  const db = admin.firestore();

  const referencia = db
    .collection(COLECCION_COMUNICADOS)
    .doc(comunicadoId);

  let registro;

  const existente = await referencia.get();

  if (existente.exists) {

    // Recuperar la operación original.
    // No consultar nuevamente la categoría.

    registro = verificarOperacionMasivaExistente(
      existente,
      operador,
      operacionId,
      huella
    );

  } else {

    const {
      categoria,
      destinatarios,
      resumen,
    } = await resolverDestinatariosMasivos(segmento);

    // Límite preventivo para conservar la selección
    // original dentro del documento de Firestore.

    const TAMANO_MAXIMO_SELECCION = 400000;

    const seleccionOriginal = destinatarios.map(
      destinatario => ({
        conductor_id: destinatario.conductor_id,
        tenia_token: Boolean(destinatario.token),
      })
    );

    const tamanoSeleccion = Buffer.byteLength(
      JSON.stringify({
        destinatarios_originales: seleccionOriginal,
        categoria_configuracion: categoria,
      }),
      "utf8"
    );

    if (tamanoSeleccion > TAMANO_MAXIMO_SELECCION) {
      throw new HttpsError(
        "resource-exhausted",
        "La selección supera la capacidad del envío masivo."
      );
    }

    registro = await registrarComunicadoMasivo({

      contenido,
      operador,
      operacionId,
      comunicadoId,
      segmento,
      huella,
      categoria,
      resumen,
      destinatarios,
    });
  }

  const yaExistia = registro.yaExistia;

  // Consultar el estado real después del registro,
  // incluyendo posibles operaciones simultáneas.

  const actual = await referencia.get();

  if (!actual.exists) {
    throw new HttpsError(
      "internal",
      "No se pudo recuperar el comunicado."
    );
  }

  const estadoActual =
    verificarOperacionMasivaExistente(
      actual,
      operador,
      operacionId,
      huella
    );

  const datosActuales = actual.data();

  const requierePreparacion =
    datosActuales.estado === "preparando" ||
    (
      datosActuales.estado === "interrumpido" &&
      datosActuales.fase_interrumpida === "preparacion"
    );

  if (!requierePreparacion) {

    return {
      ...estadoActual,
      yaExistia,
    };
  }

  try {

    console.info(
      "[COMUNICADOS][MASIVO] Preparación iniciada",
      {
        comunicadoId,
        recuperacion: yaExistia,
        totalAsignados:
          datosActuales.total_asignados,
        totalEsperado:
          datosActuales.total_destinatarios,
      }
    );

    await almacenarDestinatariosMasivos(
      comunicadoId
    );

    const final = await referencia.get();

    if (!final.exists) {
      throw new HttpsError(
        "internal",
        "No se pudo confirmar el comunicado."
      );
    }

    const resultado =
      verificarOperacionMasivaExistente(
        final,
        operador,
        operacionId,
        huella
      );

    return {
      ...resultado,
      yaExistia,
    };

  } catch (error) {

    console.error(
      "[COMUNICADOS][MASIVO] Preparación interrumpida",
      {
        comunicadoId,
        codigo: error.code || "desconocido",
      }
    );

    try {

      await marcarPreparacionInterrumpida(
        comunicadoId
      );

    } catch (errorRegistro) {

      console.error(
        "[COMUNICADOS][MASIVO] Error registrando interrupción",
        {
          comunicadoId,
          codigo:
            errorRegistro.code || "desconocido",
        }
      );
    }

    throw new HttpsError(
      "internal",
      "No se pudo confirmar la preparación del comunicado."
    );
  }
}


 // ============================================================
 // PROCESAMIENTO DE NOTIFICACIONES MASIVAS
 // ============================================================

const TAMANO_LOTE_FCM = 100;

// La integración de la Cloud Function deberá utilizar
// un tiempo máximo de ejecución inferior a este plazo.

const VIGENCIA_RESERVA_MS = 15 * 60 * 1000;

// ============================================================
// RESERVAR SIGUIENTE LOTE
// ============================================================

async function reservarLoteMasivo(comunicadoId) {

  const db = admin.firestore();

  const comunicadoRef = db
    .collection(COLECCION_COMUNICADOS)
    .doc(comunicadoId);

  const destinatariosRef =
    db.collection(COLECCION_DESTINATARIOS);

  const intentoId = crypto.randomUUID();

  return db.runTransaction(async tx => {

    const documento = await tx.get(comunicadoRef);

    if (!documento.exists) {
      throw new HttpsError(
        "not-found",
        "El comunicado no existe."
      );
    }

    const datos = documento.data();

    if (
      datos.tipo_envio !== "masivo" ||
      datos.total_asignados !== datos.total_destinatarios
    ) {
      throw new HttpsError(
        "failed-precondition",
        "El comunicado no está completamente preparado."
      );
    }

    if (datos.estado === "procesado") {
      return { estado: "procesado" };
    }

    if (
      !["pendiente", "procesando"].includes(datos.estado)
    ) {
      throw new HttpsError(
        "failed-precondition",
        "El comunicado no está disponible para procesamiento."
      );
    }

    const ahora = Date.now();

    const fecha =
      admin.firestore.FieldValue.serverTimestamp();

    // Recuperar un lote cuyo procesamiento fue interrumpido.

    if (datos.intento_activo) {

      const vencimiento =
        datos.reserva_hasta?.toMillis?.();

      if (!Number.isFinite(vencimiento)) {
        throw new HttpsError(
          "internal",
          "La reserva de procesamiento no es válida."
        );
      }

      if (vencimiento > ahora) {

        return {
          estado: "ocupado",
        };
      }

      const consultaInterrumpidos = await tx.get(
        destinatariosRef
          .where("comunicado_id", "==", comunicadoId)
          .where("estado_envio", "==", "procesando")
          .limit(TAMANO_LOTE_FCM + 1)
      );

      if (
        consultaInterrumpidos.docs.length === 0 ||
        consultaInterrumpidos.docs.length > TAMANO_LOTE_FCM ||
        consultaInterrumpidos.docs.some(
          doc => doc.data().intento_id !== datos.intento_activo
        )
      ) {
        throw new HttpsError(
          "internal",
          "El lote interrumpido no coincide con su reserva."
        );
      }

      for (const doc of consultaInterrumpidos.docs) {

        tx.update(doc.ref, {

          estado_envio: "incierto",

          codigo_error:
            "procesamiento_interrumpido",

          procesado_en: fecha,
        });
      }

      tx.update(comunicadoRef, {

        total_inciertos:
          admin.firestore.FieldValue.increment(
            consultaInterrumpidos.docs.length
          ),

        intento_activo:
          admin.firestore.FieldValue.delete(),

        reserva_hasta:
          admin.firestore.FieldValue.delete(),

        actualizado_en: fecha,
      });

      return {
        estado: "recuperado",
        cantidad: consultaInterrumpidos.docs.length,
      };
    }

    // Consultar exclusivamente destinatarios pendientes.

    const consulta = await tx.get(
      destinatariosRef
        .where("comunicado_id", "==", comunicadoId)
        .where("estado_envio", "==", "pendiente")
        .limit(TAMANO_LOTE_FCM)
    );

    // No quedan destinatarios pendientes.

    if (consulta.empty) {

      const contadores = [
        datos.total_enviados_fcm,
        datos.total_fallidos,
        datos.total_sin_token,
        datos.total_inciertos,
        datos.total_no_elegibles ?? 0,
      ];

      if (
        contadores.some(
          valor =>
            !Number.isSafeInteger(valor) ||
            valor < 0
        ) ||
        contadores.reduce((a, b) => a + b, 0) !==
          datos.total_destinatarios
      ) {
        throw new HttpsError(
          "internal",
          "Los resultados del comunicado no están completos."
        );
      }

      tx.update(comunicadoRef, {

        estado: "procesado",

        procesado_en: fecha,

        actualizado_en: fecha,
      });

      return {
        estado: "procesado",
      };
    }

    const destinatarios = consulta.docs.map(doc => ({

      destinatarioId: doc.id,

      conductor_id: doc.data().conductor_id,
    }));

    // Reservar el lote dentro de la misma transacción.

    for (const doc of consulta.docs) {

      tx.update(doc.ref, {

        estado_envio: "procesando",

        intento_id: intentoId,

        intento_iniciado_en: fecha,
      });
    }

    tx.update(comunicadoRef, {

      estado: "procesando",

      intento_activo: intentoId,

      reserva_hasta:
        admin.firestore.Timestamp.fromMillis(
          ahora + VIGENCIA_RESERVA_MS
        ),

      actualizado_en: fecha,
    });

    return {

      estado: "reservado",

      intentoId,

      destinatarios,

      contenido: {

        titulo: datos.titulo,

        mensaje_corto: datos.mensaje_corto,
      },
    };
  });
}

// ============================================================
// CONSULTAR CONDUCTORES Y ENVIAR NOTIFICACIONES
// ============================================================

async function enviarLoteMasivo(
  comunicadoId,
  lote
) {

  const db = admin.firestore();

  const referencias = lote.destinatarios.map(
    destinatario =>
      db.collection("Drivers")
        .doc(destinatario.conductor_id)
  );

  const documentos = await db.getAll(
    ...referencias,
    {
      fieldMask: [
        "Verificacion_Status",
        "38_Esta_bloqueado",
        "token",
      ],
    }
  );

  const conductores = new Map(
    documentos.map(doc => [doc.id, doc])
  );

  const resultados = [];

  const mensajes = [];

  const pendientesFCM = [];

  for (const destinatario of lote.destinatarios) {

    const documento = conductores.get(
      destinatario.conductor_id
    );

    const conductor = documento?.exists
      ? documento.data()
      : null;

    // Verificar elegibilidad actual.

    if (
      !conductor ||
      conductor.Verificacion_Status !== "activado" ||
      conductor["38_Esta_bloqueado"] !== false
    ) {

      resultados.push({

        destinatarioId:
          destinatario.destinatarioId,

        estado: "no_elegible",

        mensajeId: null,

        codigoError: "conductor_no_elegible",
      });

      continue;
    }

    const token =
      typeof conductor.token === "string" &&
      conductor.token.trim()
        ? conductor.token.trim()
        : null;

    if (!token) {

      resultados.push({

        destinatarioId:
          destinatario.destinatarioId,

        estado: "sin_token",

        mensajeId: null,

        codigoError: null,
      });

      continue;
    }

    mensajes.push({

      token,

      notification: {

        title: lote.contenido.titulo,

        body: lote.contenido.mensaje_corto,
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

          clickAction:
            "FLUTTER_NOTIFICATION_CLICK",
        },
      },
    });

    pendientesFCM.push(destinatario);
  }

  if (mensajes.length === 0) {
    return resultados;
  }

  try {

    const respuesta = await admin
      .messaging()
      .sendEach(mensajes);

    if (
      !Array.isArray(respuesta.responses) ||
      respuesta.responses.length !== mensajes.length
    ) {
      throw new Error(
        "Respuesta FCM incompleta."
      );
    }

    // Construir primero los resultados del lote completo.

    const resultadosFCM = respuesta.responses.map(
      (resultado, indice) => {

        const codigoError =
          resultado.error?.code ||
          "error_desconocido";

        const rechazoConfirmado = [
          "messaging/invalid-registration-token",
          "messaging/registration-token-not-registered",
          "messaging/invalid-argument",
          "messaging/mismatched-credential",
        ].includes(codigoError);

        return {

          destinatarioId:
            pendientesFCM[indice].destinatarioId,

          estado: resultado.success
            ? "enviado_fcm"
            : rechazoConfirmado
              ? "fallido"
              : "incierto",

          mensajeId: resultado.success
            ? resultado.messageId ?? null
            : null,

          codigoError: resultado.success
            ? null
            : codigoError,
        };
      }
    );

    resultados.push(...resultadosFCM);

  } catch (error) {

    // No reenviar automáticamente cuando no es posible
    // determinar qué notificaciones fueron aceptadas.

    for (const destinatario of pendientesFCM) {

      resultados.push({

        destinatarioId:
          destinatario.destinatarioId,

        estado: "incierto",

        mensajeId: null,

        codigoError:
          error.code || "resultado_fcm_incierto",
      });
    }

    console.warn(
      "[COMUNICADOS][MASIVO] Resultado FCM incierto",
      {
        comunicadoId,
        cantidad: pendientesFCM.length,
        codigo: error.code || "desconocido",
      }
    );
  }

  return resultados;
}

// ============================================================
// REGISTRAR RESULTADOS DEL LOTE
// ============================================================

async function registrarResultadosLoteMasivo(
  comunicadoId,
  lote,
  resultados
) {

  const db = admin.firestore();

  const comunicadoRef = db
    .collection(COLECCION_COMUNICADOS)
    .doc(comunicadoId);

  const estadosValidos = [
    "enviado_fcm",
    "fallido",
    "sin_token",
    "incierto",
    "no_elegible",
  ];

  const idsEsperados = new Set(
    lote.destinatarios.map(
      d => d.destinatarioId
    )
  );

  const idsRecibidos = new Set(
    resultados.map(
      r => r.destinatarioId
    )
  );

  if (
    resultados.length !== lote.destinatarios.length ||
    idsRecibidos.size !== idsEsperados.size ||
    resultados.some(
      r =>
        !idsEsperados.has(r.destinatarioId) ||
        !estadosValidos.includes(r.estado)
    )
  ) {
    throw new HttpsError(
      "internal",
      "Los resultados del lote no son válidos."
    );
  }

  return db.runTransaction(async tx => {

    const comunicadoSnap =
      await tx.get(comunicadoRef);

    if (!comunicadoSnap.exists) {
      throw new HttpsError(
        "internal",
        "El comunicado no existe."
      );
    }

    const comunicado = comunicadoSnap.data();

    if (
      comunicado.estado !== "procesando" ||
      comunicado.intento_activo !== lote.intentoId
    ) {

      // La reserva ya no pertenece a esta ejecución.

      return {
        aplicado: false,
      };
    }

    const referencias = resultados.map(
      resultado =>
        db.collection(COLECCION_DESTINATARIOS)
          .doc(resultado.destinatarioId)
    );

    const documentos =
      await tx.getAll(...referencias);

    const resultadosPorId = new Map(
      resultados.map(
        resultado => [
          resultado.destinatarioId,
          resultado,
        ]
      )
    );

    const contadores = {

      enviado_fcm: 0,

      fallido: 0,

      sin_token: 0,

      incierto: 0,

      no_elegible: 0,
    };

    const fecha =
      admin.firestore.FieldValue.serverTimestamp();

    for (const documento of documentos) {

      if (!documento.exists) {
        throw new HttpsError(
          "internal",
          "No se encontró un destinatario reservado."
        );
      }

      const datos = documento.data();

      if (
        datos.comunicado_id !== comunicadoId ||
        datos.estado_envio !== "procesando" ||
        datos.intento_id !== lote.intentoId
      ) {
        throw new HttpsError(
          "internal",
          "La reserva del destinatario no coincide."
        );
      }

      const resultado =
        resultadosPorId.get(documento.id);

      contadores[resultado.estado]++;

      tx.update(documento.ref, {

        estado_envio: resultado.estado,

        fcm_mensaje_id:
          resultado.mensajeId ?? null,

        codigo_error:
          resultado.codigoError ?? null,

        procesado_en: fecha,
      });
    }

    const incrementar =
      admin.firestore.FieldValue.increment;

    tx.update(comunicadoRef, {

      total_enviados_fcm:
        incrementar(contadores.enviado_fcm),

      total_fallidos:
        incrementar(contadores.fallido),

      total_sin_token:
        incrementar(contadores.sin_token),

      total_inciertos:
        incrementar(contadores.incierto),

      total_no_elegibles:
        incrementar(contadores.no_elegible),

      intento_activo:
        admin.firestore.FieldValue.delete(),

      reserva_hasta:
        admin.firestore.FieldValue.delete(),

      actualizado_en: fecha,
    });

    return {

      aplicado: true,

      contadores,
    };
  });
}

// ============================================================
// PROCESAR COMUNICADO MASIVO
// ============================================================

async function procesarComunicadoMasivo(
  comunicadoId
) {

  if (
    typeof comunicadoId !== "string" ||
    !/^[a-f0-9]{64}$/.test(comunicadoId)
  ) {
    throw new HttpsError(
      "invalid-argument",
      "Identificador de comunicado no válido."
    );
  }

  const db = admin.firestore();

  const referencia = db
    .collection(COLECCION_COMUNICADOS)
    .doc(comunicadoId);

  // Limitar el trabajo de una sola ejecución.
  // Las asignaciones restantes podrán recuperarse.

  const LIMITE_EJECUCION_MS = 240000;

  const inicio = Date.now();

  while (
    Date.now() - inicio < LIMITE_EJECUCION_MS
  ) {

    const lote =
      await reservarLoteMasivo(comunicadoId);

    if (lote.estado === "procesado") {
      break;
    }

    if (lote.estado === "ocupado") {
      break;
    }

    if (lote.estado === "recuperado") {

      console.warn(
        "[COMUNICADOS][MASIVO] Lote interrumpido recuperado",
        {
          comunicadoId,
          cantidad: lote.cantidad,
        }
      );

      continue;
    }

    console.info(
      "[COMUNICADOS][MASIVO] Lote reservado",
      {
        comunicadoId,
        cantidad: lote.destinatarios.length,
      }
    );

    const resultados = await enviarLoteMasivo(
      comunicadoId,
      lote
    );

    const registro =
      await registrarResultadosLoteMasivo(
        comunicadoId,
        lote,
        resultados
      );

    if (!registro.aplicado) {
      break;
    }

    console.info(
      "[COMUNICADOS][MASIVO] Lote procesado",
      {
        comunicadoId,
        ...registro.contadores,
      }
    );
  }

  const documento = await referencia.get();

  if (!documento.exists) {
    throw new HttpsError(
      "internal",
      "No se pudo confirmar el comunicado."
    );
  }

  const datos = documento.data();

  return {

    guardado: true,

    comunicadoId,

    estado: datos.estado,

    total_destinatarios:
      datos.total_destinatarios ?? 0,

    total_asignados:
      datos.total_asignados ?? 0,

    total_enviados_fcm:
      datos.total_enviados_fcm ?? 0,

    total_fallidos:
      datos.total_fallidos ?? 0,

    total_sin_token:
      datos.total_sin_token ?? 0,

    total_inciertos:
      datos.total_inciertos ?? 0,

    total_no_elegibles:
      datos.total_no_elegibles ?? 0,
  };
}


// ============================================================
// RECUPERACIÓN AUTOMÁTICA DE COMUNICADOS MASIVOS
// ============================================================

async function recuperarComunicadosMasivos() {

  const db = admin.firestore();

  const LIMITE_COMUNICADOS = 10;

  const LIMITE_RECUPERACION_MS = 240000;

  const inicio = Date.now();

  const consulta = await db
    .collection(COLECCION_COMUNICADOS)
    .where("tipo_envio", "==", "masivo")
    .where("estado", "in", [
      "preparando",
      "pendiente",
      "procesando",
      "interrumpido",
    ])
    .orderBy("actualizado_en", "asc")
    .limit(LIMITE_COMUNICADOS)
    .get();

  const resumen = {

    consultados: consulta.size,

    recuperados: 0,

    finalizados: 0,

    ocupados: 0,

    pendientes: 0,

    errores: 0,
  };

  if (consulta.empty) {
    return resumen;
  }

  console.info(
    "[COMUNICADOS][RECUPERACION] Recuperación iniciada",
    {
      total: consulta.size,
    }
  );

  for (const documento of consulta.docs) {

    // Limitar el trabajo de cada ejecución.

    if (
      Date.now() - inicio >= LIMITE_RECUPERACION_MS
    ) {
      break;
    }

    const comunicadoId = documento.id;

    try {

      // Consultar nuevamente el estado actual.
      // Otra ejecución pudo avanzar desde la consulta inicial.

      const actual = await documento.ref.get();

      if (!actual.exists) {
        continue;
      }

      const datos = actual.data();

      if (datos.tipo_envio !== "masivo") {
        continue;
      }

      if (datos.estado === "procesado") {
        resumen.finalizados++;
        continue;
      }

      // No intervenir en una reserva vigente.

      if (datos.intento_activo) {

        const vencimiento =
          datos.reserva_hasta?.toMillis?.();

        if (!Number.isFinite(vencimiento)) {
          throw new Error(
            "Reserva de procesamiento inválida."
          );
        }

        if (vencimiento > Date.now()) {

          resumen.ocupados++;

          continue;
        }
      }

      const requierePreparacion =
        datos.estado === "preparando" ||
        (
          datos.estado === "interrumpido" &&
          datos.fase_interrumpida === "preparacion"
        );

      if (requierePreparacion) {

        console.info(
          "[COMUNICADOS][RECUPERACION] Recuperando asignaciones",
          {
            comunicadoId,
            totalAsignados: datos.total_asignados,
            totalEsperado: datos.total_destinatarios,
          }
        );

        try {

          await almacenarDestinatariosMasivos(
            comunicadoId
          );

        } catch (error) {

          await marcarPreparacionInterrumpida(
            comunicadoId
          );

          throw error;
        }
      }

      // Verificar nuevamente después de la preparación.

      const preparado = await documento.ref.get();

      if (!preparado.exists) {
        continue;
      }

      const datosPreparados = preparado.data();

      if (datosPreparados.estado === "procesado") {

        resumen.finalizados++;

        continue;
      }

      if (
        datosPreparados.tipo_envio !== "masivo" ||
        !["pendiente", "procesando"].includes(
          datosPreparados.estado
        ) ||
        datosPreparados.total_asignados !==
          datosPreparados.total_destinatarios
      ) {

        resumen.pendientes++;

        continue;
      }

      if (
        Date.now() - inicio >= LIMITE_RECUPERACION_MS
      ) {

        resumen.pendientes++;

        break;
      }

      console.info(
        "[COMUNICADOS][RECUPERACION] Continuando procesamiento",
        {
          comunicadoId,
          estado: datosPreparados.estado,
        }
      );

      const resultado =
        await procesarComunicadoMasivo(
          comunicadoId
        );

      resumen.recuperados++;

      if (resultado.estado === "procesado") {

        resumen.finalizados++;

      } else {

        resumen.pendientes++;
      }

      console.info(
        "[COMUNICADOS][RECUPERACION] Resultado",
        {
          comunicadoId,
          estado: resultado.estado,
          enviados: resultado.total_enviados_fcm,
          fallidos: resultado.total_fallidos,
          sinToken: resultado.total_sin_token,
          inciertos: resultado.total_inciertos,
          noElegibles: resultado.total_no_elegibles,
        }
      );

    } catch (error) {

      resumen.errores++;

      console.error(
        "[COMUNICADOS][RECUPERACION] Error recuperando comunicado",
        {
          comunicadoId,
          codigo: error.code || "desconocido",
        }
      );

      // Un comunicado con error no debe impedir
      // la recuperación de los demás.
    }
  }

  console.info(
    "[COMUNICADOS][RECUPERACION] Recuperación finalizada",
    resumen
  );

  return resumen;
}

// ============================================================
// EXPORTACIONES INTERNAS
// ============================================================

exports.prepararComunicadoMasivo =
  prepararComunicadoMasivo;

exports.procesarComunicadoMasivo =
  procesarComunicadoMasivo;

exports.recuperarComunicadosMasivos =
  recuperarComunicadosMasivos;