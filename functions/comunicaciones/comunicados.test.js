"use strict";

const test = require("node:test");
const assert = require("node:assert/strict");
const admin = require("firebase-admin");
const { Timestamp } = require("firebase-admin/firestore");

// ======================================================
// SIMULACIÓN DE FIRESTORE Y FCM
// ======================================================

const documentos = new Map();

let enviosFCM = 0;
let errorFCM = null;

function crearReferencia(ruta) {
  return {
    path: ruta,
    id: ruta.split("/").pop(),

    doc(id) {
      return crearReferencia(`${ruta}/${id}`);
    },

        where(campo, operador, valor) {
          assert.equal(operador, "==");

          return {
            async get() {
              const docs = [...documentos.entries()]
                .filter(([path, datos]) =>
                  path.startsWith(`${ruta}/`) &&
                  path.split("/").length ===
                    ruta.split("/").length + 1 &&
                  datos[campo] === valor
                )
                .map(([path]) =>
                  obtenerDocumento(crearReferencia(path))
                );

              return {
                docs,
                empty: docs.length === 0,
                size: docs.length,
              };
            },
          };
        },

    async get() {
      return obtenerDocumento(this);
    },
  };
}

function obtenerDocumento(ref) {
  return {
    id: ref.id,
    exists: documentos.has(ref.path),

    data() {
      return documentos.get(ref.path);
    },
  };
}

const dbSimulada = {
  collection(nombre) {
    return crearReferencia(nombre);
  },

    async getAll(...argumentos) {
      const referencias = argumentos.filter(
        (argumento) =>
          typeof argumento.path === "string"
      );

      return referencias.map(
        (ref) => obtenerDocumento(ref)
      );
    },

  async runTransaction(callback) {
    const escrituras = [];

    const transaction = {
      async get(ref) {
        return obtenerDocumento(ref);
      },

      create(ref, datos) {
        escrituras.push({
          tipo: "create",
          ruta: ref.path,
          datos,
        });
      },

      update(ref, datos) {
        escrituras.push({
          tipo: "update",
          ruta: ref.path,
          datos,
        });
      },
    };

    const resultado = await callback(transaction);

    const copia = new Map(documentos);

    for (const escritura of escrituras) {
      const { tipo, ruta, datos } = escritura;

      if (tipo === "create") {
        if (copia.has(ruta)) {
          throw new Error("Documento duplicado");
        }

        copia.set(ruta, { ...datos });
      }

      if (tipo === "update") {
        if (!copia.has(ruta)) {
          throw new Error("Documento inexistente");
        }

        copia.set(ruta, {
          ...copia.get(ruta),
          ...datos,
        });
      }
    }

    documentos.clear();

    for (const [ruta, datos] of copia) {
      documentos.set(ruta, datos);
    }

    return resultado;
  },
};

function firestoreSimulado() {
  return dbSimulada;
}

firestoreSimulado.FieldValue = {
  serverTimestamp() {
    return Timestamp.now();
  },
};

function messagingSimulado() {
  return {
    async send(mensaje) {
      enviosFCM++;

      assert.equal(
        mensaje.data.tipo,
        "comunicado"
      );

      assert.equal(
        mensaje.notification.title,
        "Comunicado de prueba"
      );

      assert.equal(
        mensaje.notification.body,
        "Información importante"
      );

      assert.equal(
        mensaje.android.priority,
        "high"
      );

      assert.equal(
        mensaje.android.notification.channelId,
        "metax_comunicados_v2"
      );

      assert.deepEqual(
        Object.keys(mensaje.data).sort(),
        ["comunicado_id", "tipo"]
      );

      if (errorFCM) {
        throw errorFCM;
      }

      return "fcm-mensaje-prueba";
    },
  };
}

// Sustituir Firebase antes de cargar el módulo.

Object.defineProperty(admin, "firestore", {
  configurable: true,
  value: firestoreSimulado,
});

Object.defineProperty(admin, "messaging", {
  configurable: true,
  value: messagingSimulado,
});

const {
  enviarComunicado,
  obtenerComunicadoConductor,
  listarComunicadosConductor,
} = require("./comunicados");

// ======================================================
// DATOS DE PRUEBA
// ======================================================

function prepararEntorno(
  rol = "Master",
  activo = true,
  token = "token-prueba"
) {
  documentos.clear();

  enviosFCM = 0;
  errorFCM = null;

  documentos.set("Operadores/operador-prueba", {
    activo,
    "20_Rol": rol,
    "01_Nombres": "Operador",
    "02_Apellidos": "Prueba",
  });

  documentos.set("Drivers/conductor-prueba", {
    Verificacion_Status: "activado",
    token,
  });
}

function crearSolicitud(cambios = {}) {
  return {
    auth: {
      uid: "operador-prueba",
    },

    data: {
      titulo: "Comunicado de prueba",
      mensaje_corto: "Información importante",
      contenido: "Contenido completo de prueba.",
      tipo_envio: "individual",
      accion: "ninguna",
      conductor_id: "conductor-prueba",
      operacion_id: "12345678901234567890",

      ...cambios,
    },
  };
}

async function ejecutar(cambios = {}) {
  return enviarComunicado.run(
    crearSolicitud(cambios)
  );
}

function contarComunicados() {
  return [...documentos.keys()].filter(
    (ruta) => ruta.startsWith("comunicados/")
  ).length;
}

// ======================================================
// PRUEBAS DE AUTORIZACIÓN
// ======================================================

test("01 - Rechazar solicitud sin autenticación", async () => {
  prepararEntorno();

  const solicitud = crearSolicitud();

  delete solicitud.auth;

  await assert.rejects(
    enviarComunicado.run(solicitud),
    { code: "unauthenticated" }
  );

  assert.equal(contarComunicados(), 0);
  assert.equal(enviosFCM, 0);
});

test("02 - Rechazar operador inexistente", async () => {
  prepararEntorno();

  documentos.delete("Operadores/operador-prueba");

  await assert.rejects(
    ejecutar(),
    { code: "permission-denied" }
  );

  assert.equal(contarComunicados(), 0);
});

test("03 - Rechazar operador inactivo", async () => {
  prepararEntorno("Master", false);

  await assert.rejects(
    ejecutar(),
    { code: "permission-denied" }
  );

  assert.equal(contarComunicados(), 0);
});

test("04 - Master puede enviar individual", async () => {
  prepararEntorno("Master");

  const resultado = await ejecutar();

  assert.equal(resultado.guardado, true);
  assert.equal(resultado.estado_envio, "enviado_fcm");
  assert.equal(enviosFCM, 1);
});

test("05 - operadorFull puede enviar individual", async () => {
  prepararEntorno("operadorFull");

  const resultado = await ejecutar();

  assert.equal(resultado.guardado, true);
  assert.equal(enviosFCM, 1);
});

test("06 - operador1 puede enviar individual", async () => {
  prepararEntorno("operador1");

  const resultado = await ejecutar();

  assert.equal(resultado.guardado, true);
});

test("07 - operador2 puede enviar individual", async () => {
  prepararEntorno("operador2");

  const resultado = await ejecutar();

  assert.equal(resultado.guardado, true);
});

test("08 - Rechazar roles no autorizados", async () => {
  const roles = [
    "contador",
    "adminRecargas",
    "operadorSeguimientoMap",
    "operador_bases",
    "desconocido",
  ];

  for (const rol of roles) {
    prepararEntorno(rol);

    await assert.rejects(
      ejecutar(),
      { code: "permission-denied" }
    );

    assert.equal(contarComunicados(), 0);
    assert.equal(enviosFCM, 0);
  }
});

test("09 - Operadores normales no pueden enviar masivos", async () => {
  for (const rol of ["operador1", "operador2"]) {
    prepararEntorno(rol);

    await assert.rejects(
      ejecutar({ tipo_envio: "masivo" }),
      { code: "permission-denied" }
    );

    assert.equal(contarComunicados(), 0);
  }
});

test("10 - Rechazar envío masivo con destinatario individual", async () => {
  for (const rol of ["Master", "operadorFull"]) {

    prepararEntorno(rol);

    await assert.rejects(
      ejecutar({
        tipo_envio: "masivo",
        segmento: "general",
        conductor_id: "conductor-prueba",
      }),
      { code: "invalid-argument" }
    );

    assert.equal(contarComunicados(), 0);
    assert.equal(enviosFCM, 0);
  }
});

// ======================================================
// PRUEBAS DE VALIDACIÓN
// ======================================================

test("11 - Rechazar título vacío", async () => {
  prepararEntorno();

  await assert.rejects(
    ejecutar({ titulo: "   " }),
    { code: "invalid-argument" }
  );
});

test("12 - Rechazar contenido demasiado largo", async () => {
  prepararEntorno();

  await assert.rejects(
    ejecutar({ contenido: "A".repeat(10001) }),
    { code: "invalid-argument" }
  );
});

test("13 - Rechazar acción desconocida", async () => {
  prepararEntorno();

  await assert.rejects(
    ejecutar({ accion: "accion_desconocida" }),
    { code: "invalid-argument" }
  );
});

test("14 - Rechazar identificador de operación inválido", async () => {
  prepararEntorno();

  await assert.rejects(
    ejecutar({ operacion_id: "incorrecto" }),
    { code: "invalid-argument" }
  );
});

test("15 - Rechazar conductor inexistente", async () => {
  prepararEntorno();

  await assert.rejects(
    ejecutar({ conductor_id: "no-existe" }),
    { code: "not-found" }
  );
});

test("16 - Rechazar conductor no activado", async () => {
  prepararEntorno();

  documentos.set("Drivers/conductor-prueba", {
    Verificacion_Status: "registrado",
    token: "token-prueba",
  });

  await assert.rejects(
    ejecutar(),
    { code: "failed-precondition" }
  );
});

// ======================================================
// PRUEBAS DE ALMACENAMIENTO Y ENVÍO
// ======================================================

test("17 - Guardar comunicado y destinatario correctamente", async () => {
  prepararEntorno();

  const resultado = await ejecutar();

  const comunicado = documentos.get(
    `comunicados/${resultado.comunicadoId}`
  );

  const destinatario = documentos.get(
    `comunicados_destinatarios/${resultado.comunicadoId}_conductor-prueba`
  );

  assert.ok(comunicado);
  assert.ok(destinatario);

  assert.equal(comunicado.estado, "procesado");
  assert.equal(comunicado.total_destinatarios, 1);
  assert.equal(comunicado.total_enviados_fcm, 1);
  assert.equal(comunicado.total_fallidos, 0);
  assert.equal(comunicado.total_leidos, 0);

  assert.equal(destinatario.leido, false);
  assert.equal(destinatario.leido_en, null);

  assert.equal(
    destinatario.estado_envio,
    "enviado_fcm"
  );
});

test("18 - Guardar comunicado sin token FCM", async () => {
  prepararEntorno("Master", true, null);

  const resultado = await ejecutar();

  assert.equal(resultado.guardado, true);
  assert.equal(resultado.estado_envio, "sin_token");
  assert.equal(enviosFCM, 0);

  const comunicado = documentos.get(
    `comunicados/${resultado.comunicadoId}`
  );

  assert.equal(comunicado.total_sin_token, 1);
  assert.equal(comunicado.total_fallidos, 0);
});

test("19 - Conservar comunicado si FCM falla", async () => {
  prepararEntorno();

  errorFCM = new Error("Token inválido");

  errorFCM.code =
    "messaging/registration-token-not-registered";

  const resultado = await ejecutar();

  assert.equal(resultado.guardado, true);
  assert.equal(resultado.estado_envio, "fallido");

  const comunicado = documentos.get(
    `comunicados/${resultado.comunicadoId}`
  );

  assert.equal(comunicado.total_fallidos, 1);
  assert.equal(comunicado.total_enviados_fcm, 0);
  assert.equal(contarComunicados(), 1);

  assert.equal(
    documentos.get("Drivers/conductor-prueba").token,
    "token-prueba"
  );
});

test("20 - Evitar comunicado y notificación duplicados", async () => {
  prepararEntorno();

  const primero = await ejecutar();
  const segundo = await ejecutar();

  assert.equal(primero.yaExistia, false);
  assert.equal(segundo.yaExistia, true);

  assert.equal(
    primero.comunicadoId,
    segundo.comunicadoId
  );

  assert.equal(contarComunicados(), 1);
  assert.equal(enviosFCM, 1);
});

test("21 - Rechazar misma operación con contenido diferente", async () => {
  prepararEntorno();

  await ejecutar();

  await assert.rejects(
    ejecutar({ titulo: "Otro comunicado" }),
    { code: "already-exists" }
  );

  assert.equal(contarComunicados(), 1);
  assert.equal(enviosFCM, 1);
});

test("22 - Permitir comunicado sin suscripción ni saldo", async () => {
  prepararEntorno();

  documentos.set("Drivers/conductor-prueba", {
    Verificacion_Status: "activado",
    token: "token-prueba",
  });

  const resultado = await ejecutar({
    accion: "adquirir_suscripcion",
  });

  assert.equal(resultado.guardado, true);
  assert.equal(resultado.estado_envio, "enviado_fcm");
});

test("23 - Permitir operaciones diferentes", async () => {
  prepararEntorno();

  const primero = await ejecutar();

  const segundo = await ejecutar({
    operacion_id: "09876543210987654321",
  });

  assert.notEqual(
    primero.comunicadoId,
    segundo.comunicadoId
  );

  assert.equal(contarComunicados(), 2);
  assert.equal(enviosFCM, 2);
});

test("24 - No reenviar comunicado con resultado pendiente", async () => {
  prepararEntorno();

  const primero = await ejecutar();

  const ruta =
    `comunicados/${primero.comunicadoId}`;

  documentos.set(ruta, {
    ...documentos.get(ruta),
    estado: "pendiente",
  });

  const segundo = await ejecutar();

  assert.equal(segundo.yaExistia, true);
  assert.equal(segundo.estado, "pendiente");
  assert.equal(contarComunicados(), 1);
  assert.equal(enviosFCM, 1);
});

// ======================================================
// PRUEBAS DE CONSULTA DE COMUNICADOS DEL CONDUCTOR
// ======================================================

function crearSolicitudConsulta(
  comunicadoId,
  conductorId = "conductor-prueba"
) {
  return {
    auth: {
      uid: conductorId,
    },
    data: {
      comunicado_id: comunicadoId,
    },
  };
}

async function prepararComunicadoConsulta(
  cambiosConductor = {}
) {
  prepararEntorno();

  documentos.set("Drivers/conductor-prueba", {
    ...documentos.get("Drivers/conductor-prueba"),
    ...cambiosConductor,
  });

  const resultado = await ejecutar();

  return resultado.comunicadoId;
}

async function consultarComunicado(
  comunicadoId,
  conductorId = "conductor-prueba"
) {
  return obtenerComunicadoConductor.run(
    crearSolicitudConsulta(
      comunicadoId,
      conductorId
    )
  );
}

// 25 - Autenticación obligatoria.

test("25 - Rechazar consulta sin autenticación", async () => {
  const id = await prepararComunicadoConsulta();

  await assert.rejects(
    obtenerComunicadoConductor.run({
      data: {
        comunicado_id: id,
      },
    }),
    { code: "unauthenticated" }
  );
});

// 26 - Identificadores inválidos.

test("26 - Rechazar identificadores inválidos", async () => {
  prepararEntorno();

  const identificadores = [
    null,
    undefined,
    "",
    "incorrecto",
    "../comunicado",
    123,
    "a".repeat(63),
    "a".repeat(65),
    "z".repeat(64),
  ];

  for (const id of identificadores) {
    await assert.rejects(
      consultarComunicado(id),
      { code: "invalid-argument" }
    );
  }
});

// 27 - Conductor inexistente.

test("27 - Rechazar consulta de conductor inexistente", async () => {
  const id = await prepararComunicadoConsulta();

  await assert.rejects(
    consultarComunicado(id, "no-existe"),
    { code: "permission-denied" }
  );
});

// 28 - Conductor no activado.

test("28 - Rechazar conductor no activado", async () => {
  const id = await prepararComunicadoConsulta();

  documentos.set("Drivers/conductor-prueba", {
    Verificacion_Status: "registrado",
  });

  await assert.rejects(
    consultarComunicado(id),
    { code: "permission-denied" }
  );
});

// 29 - Conductor bloqueado.

test("29 - Rechazar conductor bloqueado", async () => {
  const id = await prepararComunicadoConsulta();

  documentos.set("Drivers/conductor-prueba", {
    Verificacion_Status: "activado",
    "38_Esta_bloqueado": true,
  });

  await assert.rejects(
    consultarComunicado(id),
    { code: "permission-denied" }
  );
});

// 30 - Comunicado sin asignación.

test("30 - Rechazar comunicado sin asignación", async () => {
  const id = await prepararComunicadoConsulta();

  documentos.delete(
    `comunicados_destinatarios/${id}_conductor-prueba`
  );

  await assert.rejects(
    consultarComunicado(id),
    { code: "not-found" }
  );
});

// 31 - Comunicado de otro conductor.

test("31 - Impedir acceso al comunicado de otro conductor", async () => {
  const id = await prepararComunicadoConsulta();

  documentos.set("Drivers/otro-conductor", {
    Verificacion_Status: "activado",
  });

  await assert.rejects(
    obtenerComunicadoConductor.run({
      auth: {
        uid: "otro-conductor",
      },
      data: {
        comunicado_id: id,

        // Intento de suplantar al destinatario.
        conductor_id: "conductor-prueba",
      },
    }),
    { code: "not-found" }
  );
});

// 32 - Comunicado inexistente.

test("32 - Rechazar comunicado inexistente", async () => {
  const id = await prepararComunicadoConsulta();

  documentos.delete(`comunicados/${id}`);

  await assert.rejects(
    consultarComunicado(id),
    { code: "not-found" }
  );
});

// 33 - Asignaciones inconsistentes.

test("33 - Rechazar asignaciones inconsistentes", async () => {
  const id = await prepararComunicadoConsulta();

  const ruta =
    `comunicados_destinatarios/${id}_conductor-prueba`;

  const original = {
    ...documentos.get(ruta),
  };

  // Destinatario incorrecto.
  documentos.set(ruta, {
    ...original,
    conductor_id: "otro-conductor",
  });

  await assert.rejects(
    consultarComunicado(id),
    { code: "not-found" }
  );

  // Identificador incorrecto.
  documentos.set(ruta, {
    ...original,
    comunicado_id: "b".repeat(64),
  });

  await assert.rejects(
    consultarComunicado(id),
    { code: "not-found" }
  );

  // Restaurar destinatario.
  documentos.set(ruta, original);

  // Comunicado individual inconsistente.
  const rutaComunicado = `comunicados/${id}`;

  documentos.set(rutaComunicado, {
    ...documentos.get(rutaComunicado),
    conductor_id: "otro-conductor",
  });

  await assert.rejects(
    consultarComunicado(id),
    { code: "not-found" }
  );
});

// 34 - Consulta autorizada.

test("34 - Permitir consulta del comunicado propio", async () => {
  const id = await prepararComunicadoConsulta();

  const resultado = await consultarComunicado(id);

  assert.equal(resultado.comunicado_id, id);

  assert.equal(
    resultado.titulo,
    "Comunicado de prueba"
  );

  assert.equal(
    resultado.mensaje_corto,
    "Información importante"
  );

  assert.equal(
    resultado.contenido,
    "Contenido completo de prueba."
  );

  assert.equal(resultado.accion, "ninguna");
  assert.equal(resultado.imagen_url, null);
  assert.equal(resultado.leido, false);
  assert.equal(resultado.leido_en, null);

  assert.equal(
    typeof resultado.creado_en,
    "number"
  );
});

// 35 - Suscripción vencida.

test("35 - Permitir consulta con suscripción vencida", async () => {
  const id = await prepararComunicadoConsulta({
    suscripcion: {
      vigente_hasta: Timestamp.fromMillis(1000),
    },
  });

  const resultado = await consultarComunicado(id);

  assert.equal(resultado.comunicado_id, id);
});

// 36 - Sin saldo.

test("36 - Permitir consulta sin información de saldo", async () => {
  const id = await prepararComunicadoConsulta();

  documentos.set("Drivers/conductor-prueba", {
    Verificacion_Status: "activado",
  });

  const resultado = await consultarComunicado(id);

  assert.equal(resultado.comunicado_id, id);
});

// 37 - Conductor desconectado.

test("37 - Permitir consulta de conductor desconectado", async () => {
  const id = await prepararComunicadoConsulta({
    "39_Esta_conectado": false,
    "00_is_active": false,
  });

  const resultado = await consultarComunicado(id);

  assert.equal(resultado.comunicado_id, id);
});

// 38 - Sin token FCM.

test("38 - Permitir consulta sin token FCM", async () => {
  const id = await prepararComunicadoConsulta({
    token: null,
  });

  assert.equal(enviosFCM, 0);

  const resultado = await consultarComunicado(id);

  assert.equal(resultado.comunicado_id, id);
});

// 39 - Consulta sin escrituras.

test("39 - Consultar sin modificar documentos ni lectura", async () => {
  const id = await prepararComunicadoConsulta();

  const estadoAnterior = JSON.stringify(
    [...documentos.entries()]
  );

  const enviosAnteriores = enviosFCM;

  const primero = await consultarComunicado(id);
  const segundo = await consultarComunicado(id);

  assert.equal(primero.leido, false);
  assert.equal(segundo.leido, false);

  assert.equal(
    JSON.stringify([...documentos.entries()]),
    estadoAnterior
  );

  assert.equal(enviosFCM, enviosAnteriores);
});

// 40 - Protección de información administrativa.

test("40 - Entregar únicamente campos autorizados", async () => {
  const id = await prepararComunicadoConsulta();

  const resultado = await consultarComunicado(id);

  const camposPermitidos = [
    "comunicado_id",
    "titulo",
    "mensaje_corto",
    "contenido",
    "imagen_url",
    "accion",
    "creado_en",
    "leido",
    "leido_en",
  ];

  assert.deepEqual(
    Object.keys(resultado).sort(),
    camposPermitidos.sort()
  );
});

// ======================================================
// PRUEBAS DE BANDEJA DE COMUNICADOS
// ======================================================

async function consultarBandeja(
  conductorId = "conductor-prueba",
  datos = {}
) {
  return listarComunicadosConductor.run({
    auth: {
      uid: conductorId,
    },
    data: datos,
  });
}

test("41 - Rechazar bandeja sin autenticación", async () => {
  prepararEntorno();

  await assert.rejects(
    listarComunicadosConductor.run({
      data: {},
    }),
    { code: "unauthenticated" }
  );
});

test("42 - Rechazar conductores no autorizados", async () => {
  prepararEntorno();

  await assert.rejects(
    consultarBandeja("no-existe"),
    { code: "permission-denied" }
  );

  documentos.set("Drivers/conductor-prueba", {
    Verificacion_Status: "registrado",
  });

  await assert.rejects(
    consultarBandeja(),
    { code: "permission-denied" }
  );

  documentos.set("Drivers/conductor-prueba", {
    Verificacion_Status: "activado",
    "38_Esta_bloqueado": true,
  });

  await assert.rejects(
    consultarBandeja(),
    { code: "permission-denied" }
  );
});

test("43 - Devolver bandeja vacía correctamente", async () => {
  prepararEntorno();

  const resultado = await consultarBandeja();

  assert.deepEqual(resultado, {
    comunicados: [],
    total: 0,
    total_sin_leer: 0,
  });
});

test("44 - Consultar exclusivamente comunicados propios", async () => {
  const id = await prepararComunicadoConsulta();

  documentos.set("Drivers/otro-conductor", {
    Verificacion_Status: "activado",
    token: "otro-token",
  });

  const otro = await ejecutar({
    conductor_id: "otro-conductor",
    operacion_id: "09876543210987654321",
  });

  const resultado = await consultarBandeja();

  assert.equal(resultado.total, 1);
  assert.equal(resultado.total_sin_leer, 1);

  assert.equal(
    resultado.comunicados[0].comunicado_id,
    id
  );

  const resultadoOtro = await consultarBandeja(
    "otro-conductor",
    {
      conductor_id: "conductor-prueba",
    }
  );

  assert.equal(resultadoOtro.total, 1);

  assert.equal(
    resultadoOtro.comunicados[0].comunicado_id,
    otro.comunicadoId
  );
});

test("45 - Ordenar comunicados y contar pendientes", async () => {
  prepararEntorno();

  const primero = await ejecutar();

  const segundo = await ejecutar({
    operacion_id: "09876543210987654321",
  });

  const rutaPrimero =
    `comunicados/${primero.comunicadoId}`;

  const rutaSegundo =
    `comunicados/${segundo.comunicadoId}`;

  documentos.set(rutaPrimero, {
    ...documentos.get(rutaPrimero),
    creado_en: Timestamp.fromMillis(1000),
  });

  documentos.set(rutaSegundo, {
    ...documentos.get(rutaSegundo),
    creado_en: Timestamp.fromMillis(2000),
  });

  const rutaDestinatario =
    `comunicados_destinatarios/${primero.comunicadoId}_conductor-prueba`;

  documentos.set(rutaDestinatario, {
    ...documentos.get(rutaDestinatario),
    leido: true,
    leido_en: Timestamp.fromMillis(3000),
  });

  const resultado = await consultarBandeja();

  assert.equal(resultado.total, 2);
  assert.equal(resultado.total_sin_leer, 1);

  assert.equal(
    resultado.comunicados[0].comunicado_id,
    segundo.comunicadoId
  );

  assert.equal(
    resultado.comunicados[0].leido,
    false
  );

  assert.equal(
    resultado.comunicados[1].comunicado_id,
    primero.comunicadoId
  );

  assert.equal(
    resultado.comunicados[1].leido,
    true
  );
});

test("46 - Mostrar comunicados sin token o con envío fallido", async () => {
  prepararEntorno("Master", true, null);

  const primero = await ejecutar();

  assert.equal(primero.estado_envio, "sin_token");

  documentos.set("Drivers/conductor-prueba", {
    Verificacion_Status: "activado",
    token: "token-prueba",
  });

  errorFCM = new Error("Token inválido");

  errorFCM.code =
    "messaging/registration-token-not-registered";

  const segundo = await ejecutar({
    operacion_id: "09876543210987654321",
  });

  assert.equal(segundo.estado_envio, "fallido");

  const resultado = await consultarBandeja();

  assert.equal(resultado.total, 2);
  assert.equal(resultado.total_sin_leer, 2);

  assert.deepEqual(
    resultado.comunicados
      .map((comunicado) => comunicado.comunicado_id)
      .sort(),
    [
      primero.comunicadoId,
      segundo.comunicadoId,
    ].sort()
  );
});

test("47 - Consultar bandeja sin escrituras ni datos administrativos", async () => {
  await prepararComunicadoConsulta();

  const estadoAnterior = JSON.stringify(
    [...documentos.entries()]
  );

  const enviosAnteriores = enviosFCM;

  const resultado = await consultarBandeja();

  assert.equal(resultado.total, 1);

  assert.deepEqual(
    Object.keys(resultado.comunicados[0]).sort(),
    [
      "comunicado_id",
      "titulo",
      "mensaje_corto",
      "creado_en",
      "leido",
    ].sort()
  );

  assert.equal(
    JSON.stringify([...documentos.entries()]),
    estadoAnterior
  );

  assert.equal(enviosFCM, enviosAnteriores);
});

test("48 - Mostrar únicamente comunicados masivos disponibles", async () => {
  prepararEntorno();

  const id = "a".repeat(64);

  const rutaComunicado = `comunicados/${id}`;

  const rutaDestinatario =
    `comunicados_destinatarios/${id}_conductor-prueba`;

  documentos.set(rutaComunicado, {
    titulo: "Comunicado masivo",
    mensaje_corto: "Información importante",
    creado_en: Timestamp.fromMillis(1000),
    tipo_envio: "masivo",
    estado: "preparando",
    total_destinatarios: 2,
    total_asignados: 1,
  });

  documentos.set(rutaDestinatario, {
    comunicado_id: id,
    conductor_id: "conductor-prueba",
    estado_envio: "pendiente",
    leido: false,
  });

  const incompleto = await consultarBandeja();

  assert.equal(incompleto.total, 0);

  documentos.set(rutaComunicado, {
    ...documentos.get(rutaComunicado),
    estado: "procesado",
    total_asignados: 2,
  });

  const disponible = await consultarBandeja();

  assert.equal(disponible.total, 1);
  assert.equal(disponible.total_sin_leer, 1);

  assert.equal(
    disponible.comunicados[0].comunicado_id,
    id
  );

  documentos.set(rutaDestinatario, {
    ...documentos.get(rutaDestinatario),
    estado_envio: "no_elegible",
  });

  const excluido = await consultarBandeja();

  assert.equal(excluido.total, 0);
});