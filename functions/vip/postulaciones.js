const admin = require("firebase-admin");

const {
  onCall,
  HttpsError,
} = require("firebase-functions/v2/https");

const { createHash, randomUUID } = require("node:crypto");

const REQUISITOS = [
  "aire_acondicionado",
  "tapiceria",
  "exterior",
  "interior",
  "baul",
  "presentacion_personal",
  "calidad_servicio",
];

const TIPOS_FOTOS = [
  "exterior_delantero",
  "exterior_trasero",
  "interior_trasero",
  "interior_delantero",
  "baul",
];

const MAX_FOTO_BYTES = 2 * 1024 * 1024;

function validarDatos(datos) {
  if (!datos || typeof datos !== "object") {
    throw new HttpsError(
      "invalid-argument",
      "Postulación inválida."
    );
  }

  const vehiculoId = datos.vehiculo_id;

  if (
    typeof vehiculoId !== "string" ||
    !vehiculoId.trim() ||
    vehiculoId !== vehiculoId.trim() ||
    vehiculoId.includes("/") ||
    vehiculoId === "." ||
    vehiculoId === ".." ||
    Buffer.byteLength(vehiculoId, "utf8") > 1500
  ) {
    throw new HttpsError(
      "invalid-argument",
      "Vehículo inválido."
    );
  }

  if (
    !datos.requisitos ||
    !REQUISITOS.every(
      (requisito) => datos.requisitos[requisito] === true
    )
  ) {
    throw new HttpsError(
      "invalid-argument",
      "Debes cumplir todos los requisitos VIP."
    );
  }

  if (typeof datos.vidrios_polarizados !== "boolean") {
    throw new HttpsError(
      "invalid-argument",
      "Información de vidrios polarizados inválida."
    );
  }

  if (datos.acepta_inspeccion !== true) {
    throw new HttpsError(
      "invalid-argument",
      "Debes aceptar la inspección presencial y la instalación de la cenefa."
    );
  }

  if (
    !datos.fotos ||
    typeof datos.fotos !== "object" ||
    Object.keys(datos.fotos).length !== TIPOS_FOTOS.length
  ) {
    throw new HttpsError(
      "invalid-argument",
      "Debes enviar las cinco fotografías."
    );
  }

  const fotos = {};

  for (const tipo of TIPOS_FOTOS) {
    const base64 = datos.fotos[tipo];

    if (
      typeof base64 !== "string" ||
      !base64 ||
      base64.length > Math.ceil(MAX_FOTO_BYTES / 3) * 4 ||
      !/^[A-Za-z0-9+/]+={0,2}$/.test(base64)
    ) {
      throw new HttpsError(
        "invalid-argument",
        `Fotografía inválida: ${tipo}.`
      );
    }

    const archivo = Buffer.from(base64, "base64");

    if (
      archivo.length < 4 ||
      archivo.length > MAX_FOTO_BYTES ||
      archivo.toString("base64") !== base64 ||
      archivo[0] !== 0xff ||
      archivo[1] !== 0xd8 ||
      archivo[2] !== 0xff ||
      archivo[archivo.length - 2] !== 0xff ||
      archivo[archivo.length - 1] !== 0xd9
    ) {
      throw new HttpsError(
        "invalid-argument",
        `Formato o tamaño inválido: ${tipo}.`
      );
    }

    fotos[tipo] = archivo;
  }

  return {
    vehiculoId,
    requisitos: Object.fromEntries(
      REQUISITOS.map((requisito) => [requisito, true])
    ),
    vidriosPolarizados: datos.vidrios_polarizados,
    fotos,
  };
}

function validarElegibilidad(
  conductorSnapshot,
  vehiculoSnapshot,
  vehiculoId
) {
  if (!conductorSnapshot.exists) {
    throw new HttpsError(
      "not-found",
      "El conductor no existe."
    );
  }

  const conductor = conductorSnapshot.data();

  if (
    conductor.Verificacion_Status !== "activado" ||
    conductor["38_Esta_bloqueado"] !== false
  ) {
    throw new HttpsError(
      "permission-denied",
      "El conductor no está habilitado para postularse."
    );
  }

  if (conductor.vehiculoActivoId !== vehiculoId) {
    throw new HttpsError(
      "failed-precondition",
      "El vehículo activo ha cambiado."
    );
  }

  if (!vehiculoSnapshot.exists) {
    throw new HttpsError(
      "not-found",
      "El vehículo activo no existe."
    );
  }

  const modelo = vehiculoSnapshot.data()["17_Modelo"];

  if (
    typeof modelo !== "string" ||
    !/^\d{4}$/.test(modelo.trim()) ||
    Number(modelo.trim()) < 2021
  ) {
    throw new HttpsError(
      "failed-precondition",
      "Meta X VIP está disponible para vehículos modelo 2021 en adelante."
    );
  }
}

exports.registrarPostulacionVip = onCall(
  {
    region: "us-central1",
    timeoutSeconds: 120,
    memory: "512MiB",
  },

  async (request) => {
    if (!request.auth) {
      throw new HttpsError(
        "unauthenticated",
        "Debes iniciar sesión."
      );
    }

    const conductorId = request.auth.uid;

    const {
      vehiculoId,
      requisitos,
      vidriosPolarizados,
      fotos,
    } = validarDatos(request.data);

    const db = admin.firestore();

    const conductorRef = db
      .collection("Drivers")
      .doc(conductorId);

    const vehiculoRef = conductorRef
      .collection("vehiculos")
      .doc(vehiculoId);

    const postulacionId = createHash("sha256")
      .update(JSON.stringify([conductorId, vehiculoId]))
      .digest("hex");

    const postulacionRef = db
      .collection("postulaciones_vip")
      .doc(postulacionId);

    const [
      conductorSnapshot,
      vehiculoSnapshot,
      postulacionSnapshot,
    ] = await db.getAll(
      conductorRef,
      vehiculoRef,
      postulacionRef
    );

    validarElegibilidad(
      conductorSnapshot,
      vehiculoSnapshot,
      vehiculoId
    );

    if (postulacionSnapshot.exists) {
      return {
        registrado: true,
        yaExiste: true,
        postulacion_id: postulacionId,
        estado: postulacionSnapshot.data().estado,
      };
    }

    const bucket = admin.storage().bucket(
      "apptaxi-e641d.firebasestorage.app"
    );

    const intentoId = randomUUID();

    const rutasFotos = {};

    const archivosIntentados = [];

    let registrando = false;

    async function limpiarFotos() {
      const resultados = await Promise.allSettled(
        archivosIntentados.map((archivo) =>
          archivo.delete({ ignoreNotFound: true })
        )
      );

      if (
        resultados.some(
          (resultado) => resultado.status === "rejected"
        )
      ) {
        console.error(
          "[VIP] Limpieza de fotografías incompleta",
          postulacionId,
          intentoId
        );
      }
    }

    try {
      for (const tipo of TIPOS_FOTOS) {
        const ruta =
          `postulaciones_vip/${postulacionId}/` +
          `${intentoId}/${tipo}.jpg`;

        const archivo = bucket.file(ruta);

        archivosIntentados.push(archivo);

        await archivo.save(fotos[tipo], {
          resumable: false,
          preconditionOpts: {
            ifGenerationMatch: 0,
          },
          metadata: {
            contentType: "image/jpeg",
            cacheControl: "private, no-store",
          },
        });

        rutasFotos[tipo] = ruta;
      }

      registrando = true;

      const resultado = await db.runTransaction(
        async (tx) => {
          const conductorActual = await tx.get(
            conductorRef
          );

          const vehiculoActual = await tx.get(
            vehiculoRef
          );

          const postulacionActual = await tx.get(
            postulacionRef
          );

          validarElegibilidad(
            conductorActual,
            vehiculoActual,
            vehiculoId
          );

          if (postulacionActual.exists) {
            return {
              registrado: true,
              yaExiste: true,
              postulacion_id: postulacionId,
              estado: postulacionActual.data().estado,
            };
          }

          tx.create(postulacionRef, {
            conductor_id: conductorId,
            vehiculo_id: vehiculoId,

            requisitos,

            vidrios_polarizados: vidriosPolarizados,

            fotos: rutasFotos,

            acepta_inspeccion: true,

            estado: "pendiente",

            inspeccion_aprobada: false,
            cenefa_instalada: false,

            creado_en:
              admin.firestore.FieldValue.serverTimestamp(),

            actualizado_en:
              admin.firestore.FieldValue.serverTimestamp(),
          });

          return {
            registrado: true,
            yaExiste: false,
            postulacion_id: postulacionId,
            estado: "pendiente",
          };
        }
      );

      if (resultado.yaExiste) {
        await limpiarFotos();
      }

      return resultado;

    } catch (error) {
      let puedeLimpiar = !registrando;

      if (registrando) {
        try {
          const actual = await postulacionRef.get();

          const fotosGuardadas = actual.exists
            ? actual.data().fotos || {}
            : {};

          const perteneceAlIntento = TIPOS_FOTOS.some(
            (tipo) =>
              rutasFotos[tipo] &&
              fotosGuardadas[tipo] === rutasFotos[tipo]
          );

          if (perteneceAlIntento) {
            return {
              registrado: true,
              yaExiste: false,
              postulacion_id: postulacionId,
              estado: actual.data().estado,
            };
          }

          puedeLimpiar = true;

        } catch (errorConsulta) {
          console.error(
            "[VIP] No fue posible verificar el registro",
            postulacionId,
            intentoId
          );
        }
      }

      if (puedeLimpiar) {
        await limpiarFotos();
      }

      if (error instanceof HttpsError) {
        throw error;
      }

      console.error(
        "[VIP] Error registrando postulación",
        postulacionId,
        error.message
      );

      throw new HttpsError(
        "internal",
        "No fue posible registrar la postulación."
      );
    }
  }
);

// ======================================================
// CONSULTAR POSTULACIÓN META X VIP
// ======================================================

exports.consultarPostulacionVip = onCall(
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
    const vehiculoId = request.data?.vehiculo_id;

    if (
      typeof vehiculoId !== "string" ||
      !vehiculoId.trim() ||
      vehiculoId !== vehiculoId.trim() ||
      vehiculoId.includes("/") ||
      vehiculoId === "." ||
      vehiculoId === ".." ||
      Buffer.byteLength(vehiculoId, "utf8") > 1500
    ) {
      throw new HttpsError(
        "invalid-argument",
        "Vehículo inválido."
      );
    }

    const db = admin.firestore();

    const conductorRef = db
      .collection("Drivers")
      .doc(conductorId);

    const vehiculoRef = conductorRef
      .collection("vehiculos")
      .doc(vehiculoId);

    const postulacionId = createHash("sha256")
      .update(JSON.stringify([conductorId, vehiculoId]))
      .digest("hex");

    const postulacionRef = db
      .collection("postulaciones_vip")
      .doc(postulacionId);

    const [
      conductorSnapshot,
      vehiculoSnapshot,
      postulacionSnapshot,
    ] = await db.getAll(
      conductorRef,
      vehiculoRef,
      postulacionRef
    );

    validarElegibilidad(
      conductorSnapshot,
      vehiculoSnapshot,
      vehiculoId
    );

    if (!postulacionSnapshot.exists) {
      return {
        existe: false,
        estado: null,
      };
    }

    const estado = postulacionSnapshot.data().estado;

    if (
      !["pendiente", "aprobada", "rechazada"].includes(estado)
    ) {
      throw new HttpsError(
        "failed-precondition",
        "No fue posible determinar el estado de tu postulación."
      );
    }

    return {
      existe: true,
      estado,
    };
  }
);

// ======================================================
// AUTORIZACIÓN ADMINISTRATIVA META X VIP
// ======================================================

async function verificarPermisoVip(request) {
  if (!request.auth) {
    throw new HttpsError(
      "unauthenticated",
      "Debes iniciar sesión."
    );
  }

  const uid = request.auth.uid;

  const documento = await admin.firestore()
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
  const rol = operador["20_Rol"];

  if (
    operador.activo !== true ||
    !["Master", "operadorFull"].includes(rol)
  ) {
    throw new HttpsError(
      "permission-denied",
      "No tienes permisos para gestionar Meta X VIP."
    );
  }

  const nombre = (
    `${operador["01_Nombres"] || ""} ` +
    `${operador["02_Apellidos"] || ""}`
  ).trim();

  return {
    uid,
    rol,
    nombre,
  };
}

// ======================================================
// LISTAR POSTULACIONES META X VIP - ADMINISTRADOR
// ======================================================

exports.listarPostulacionesVip = onCall(
  {
    region: "us-central1",
  },

  async (request) => {
    await verificarPermisoVip(request);

    const estado = request.data?.estado ?? "pendiente";

    if (!["pendiente", "aprobada", "rechazada"].includes(estado)) {
      throw new HttpsError(
        "invalid-argument",
        "Estado de postulación inválido."
      );
    }

    const db = admin.firestore();

    const snapshot = await db
      .collection("postulaciones_vip")
      .where("estado", "==", estado)
      .get();

    if (snapshot.empty) {
      return {
        postulaciones: [],
        total: 0,
      };
    }

    const referencias = new Map();

    for (const documento of snapshot.docs) {
      const datos = documento.data();

      const conductorRef = db
        .collection("Drivers")
        .doc(datos.conductor_id);

      const vehiculoRef = conductorRef
        .collection("vehiculos")
        .doc(datos.vehiculo_id);

      referencias.set(conductorRef.path, conductorRef);
      referencias.set(vehiculoRef.path, vehiculoRef);
    }

    const documentos = new Map();
    const listaReferencias = [...referencias.values()];

    for (let i = 0; i < listaReferencias.length; i += 100) {
      const resultados = await db.getAll(
        ...listaReferencias.slice(i, i + 100),
        {
          fieldMask: [
            "01_Nombres",
            "02_Apellidos",
            "07_Celular",
            "image",
            "vehiculoActivoId",
            "18_Placa",
            "15_Marca",
            "17_Modelo",
            "16_Color",
          ],
        }
      );

      for (const resultado of resultados) {
        documentos.set(
          resultado.ref.path,
          resultado.exists ? resultado.data() : {}
        );
      }
    }

    const postulaciones = snapshot.docs.map((documento) => {
      const datos = documento.data();

      const rutaConductor =
        `Drivers/${datos.conductor_id}`;

      const rutaVehiculo =
        `${rutaConductor}/vehiculos/${datos.vehiculo_id}`;

      const conductor =
        documentos.get(rutaConductor) || {};

      const vehiculo =
        documentos.get(rutaVehiculo) || {};

      const nombre = (
        `${conductor["01_Nombres"] || ""} ` +
        `${conductor["02_Apellidos"] || ""}`
      ).trim();

      return {
        postulacion_id: documento.id,
        conductor_id: datos.conductor_id,
        vehiculo_id: datos.vehiculo_id,

        nombre: nombre || "Conductor sin información",
        celular: String(conductor["07_Celular"] ?? ""),
        image: String(conductor["image"] ?? ""),

        placa: vehiculo["18_Placa"] ?? "",
        marca: vehiculo["15_Marca"] ?? "",
        modelo: vehiculo["17_Modelo"] ?? "",
        color: vehiculo["16_Color"] ?? "",

        vehiculo_activo:
          conductor.vehiculoActivoId === datos.vehiculo_id,

        estado: datos.estado,

        inspeccion_aprobada:
          datos.inspeccion_aprobada === true,

        cenefa_instalada:
          datos.cenefa_instalada === true,

        creado_en:
          datos.creado_en?.toMillis() ?? null,

        actualizado_en:
          datos.actualizado_en?.toMillis() ?? null,
      };
    });

    postulaciones.sort(
      (a, b) => (b.creado_en ?? 0) - (a.creado_en ?? 0)
    );

    return {
      postulaciones,
      total: postulaciones.length,
    };
  }
);

// ======================================================
// DETALLE DE POSTULACIÓN META X VIP - ADMINISTRADOR
// ======================================================

exports.obtenerDetallePostulacionVip = onCall(
  {
    region: "us-central1",
    timeoutSeconds: 60,
    memory: "512MiB",
  },

  async (request) => {
    await verificarPermisoVip(request);

    const postulacionId = request.data?.postulacion_id;

    if (
      typeof postulacionId !== "string" ||
      !/^[a-f0-9]{64}$/.test(postulacionId)
    ) {
      throw new HttpsError(
        "invalid-argument",
        "Postulación inválida."
      );
    }

    const db = admin.firestore();

    const documento = await db
      .collection("postulaciones_vip")
      .doc(postulacionId)
      .get();

    if (!documento.exists) {
      throw new HttpsError(
        "not-found",
        "La postulación no existe."
      );
    }

    const datos = documento.data();

    const bucket = admin.storage().bucket(
      "apptaxi-e641d.firebasestorage.app"
    );

    const fotos = {};

    try {
      for (const tipo of TIPOS_FOTOS) {
        const ruta = datos.fotos?.[tipo];

        if (
          typeof ruta !== "string" ||
          !ruta.startsWith(
            `postulaciones_vip/${postulacionId}/`
          ) ||
          ruta.split("/").length !== 4 ||
          !ruta.endsWith(`/${tipo}.jpg`)
        ) {
          throw new HttpsError(
            "failed-precondition",
            "La postulación tiene fotografías inválidas."
          );
        }

        const archivo = bucket.file(ruta);

        const [metadata] = await archivo.getMetadata();

        const tamano = Number(metadata.size);

        if (
          !Number.isSafeInteger(tamano) ||
          tamano <= 0 ||
          tamano > MAX_FOTO_BYTES ||
          metadata.contentType !== "image/jpeg"
        ) {
          throw new HttpsError(
            "failed-precondition",
            "Una fotografía tiene un formato o tamaño inválido."
          );
        }

        const [contenido] = await archivo.download();

        if (
          contenido.length !== tamano ||
          contenido.length > MAX_FOTO_BYTES
        ) {
          throw new HttpsError(
            "failed-precondition",
            "No fue posible verificar una fotografía."
          );
        }

        fotos[tipo] = contenido.toString("base64");
      }

      return {
        postulacion_id: documento.id,

        conductor_id: datos.conductor_id,
        vehiculo_id: datos.vehiculo_id,

        requisitos: datos.requisitos ?? {},

        vidrios_polarizados:
          datos.vidrios_polarizados === true,

        acepta_inspeccion:
          datos.acepta_inspeccion === true,

        inspeccion_aprobada:
          datos.inspeccion_aprobada === true,

        cenefa_instalada:
          datos.cenefa_instalada === true,

        estado: datos.estado,

        creado_en:
          datos.creado_en?.toMillis() ?? null,

        actualizado_en:
          datos.actualizado_en?.toMillis() ?? null,

        fotos,
      };

    } catch (error) {
      if (error instanceof HttpsError) {
        throw error;
      }

      console.error(
        "[VIP] Error consultando fotografías",
        postulacionId,
        error.message
      );

      throw new HttpsError(
        "internal",
        "No fue posible consultar las fotografías."
      );
    }
  }
);

// ======================================================
// RESOLVER POSTULACIÓN META X VIP - ADMINISTRADOR
// ======================================================

exports.resolverPostulacionVip = onCall(
  {
    region: "us-central1",
  },

  async (request) => {
    const operador = await verificarPermisoVip(request);

    const postulacionId = request.data?.postulacion_id;
    const decision = request.data?.decision;

    if (
      typeof postulacionId !== "string" ||
      !/^[a-f0-9]{64}$/.test(postulacionId)
    ) {
      throw new HttpsError(
        "invalid-argument",
        "Postulación inválida."
      );
    }

    if (!["aprobada", "rechazada"].includes(decision)) {
      throw new HttpsError(
        "invalid-argument",
        "Decisión inválida."
      );
    }

    const inspeccionAprobada =
      request.data?.inspeccion_aprobada === true;

    const cenefaInstalada =
      request.data?.cenefa_instalada === true;

    const motivo =
      typeof request.data?.motivo === "string"
        ? request.data.motivo.trim()
        : "";

    if (
      decision === "aprobada" &&
      (!inspeccionAprobada || !cenefaInstalada)
    ) {
      throw new HttpsError(
        "failed-precondition",
        "Debes confirmar la inspección y la instalación de la cenefa."
      );
    }

    if (
      decision === "rechazada" &&
      (!motivo || motivo.length > 1000)
    ) {
      throw new HttpsError(
        "invalid-argument",
        "Debes indicar un motivo de rechazo válido."
      );
    }

    const db = admin.firestore();

    const postulacionRef = db
      .collection("postulaciones_vip")
      .doc(postulacionId);

    return db.runTransaction(async (tx) => {
      const documento = await tx.get(postulacionRef);

      if (!documento.exists) {
        throw new HttpsError(
          "not-found",
          "La postulación no existe."
        );
      }

      const datos = documento.data();

      if (datos.estado !== "pendiente") {
        throw new HttpsError(
          "failed-precondition",
          "Esta postulación ya fue resuelta."
        );
      }

      if (decision === "aprobada") {
        const conductorRef = db
          .collection("Drivers")
          .doc(datos.conductor_id);

        const vehiculoRef = conductorRef
          .collection("vehiculos")
          .doc(datos.vehiculo_id);

        const conductorSnapshot =
          await tx.get(conductorRef);

        const vehiculoSnapshot =
          await tx.get(vehiculoRef);

        validarElegibilidad(
          conductorSnapshot,
          vehiculoSnapshot,
          datos.vehiculo_id
        );

        if (
          datos.acepta_inspeccion !== true ||
          !REQUISITOS.every(
            (requisito) =>
              datos.requisitos?.[requisito] === true
          )
        ) {
                    throw new HttpsError(
                      "failed-precondition",
                      "La postulación no cumple los requisitos."
                    );
                  }

                  tx.update(vehiculoRef, {
                    vip: true,
                  });
                }

                tx.update(postulacionRef, {
        estado: decision,

        inspeccion_aprobada: inspeccionAprobada,
        cenefa_instalada: cenefaInstalada,

        motivo_rechazo:
          decision === "rechazada" ? motivo : null,

        resuelto_por: {
          uid: operador.uid,
          nombre: operador.nombre,
          rol: operador.rol,
        },

        resuelto_en:
          admin.firestore.FieldValue.serverTimestamp(),

        actualizado_en:
          admin.firestore.FieldValue.serverTimestamp(),
      });

      return {
        resuelto: true,
        postulacion_id: postulacionId,
        estado: decision,
      };
    });
  }
);