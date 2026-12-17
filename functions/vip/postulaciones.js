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