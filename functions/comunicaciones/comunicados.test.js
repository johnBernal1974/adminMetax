"use strict";

const test = require("node:test");
const assert = require("node:assert/strict");
const admin = require("firebase-admin");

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
    return new Date();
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
        mensaje.notification.body,
        "Tienes un nuevo comunicado."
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

test("10 - Envíos masivos todavía deshabilitados", async () => {
  for (const rol of ["Master", "operadorFull"]) {
    prepararEntorno(rol);

    await assert.rejects(
      ejecutar({ tipo_envio: "masivo" }),
      { code: "failed-precondition" }
    );

    assert.equal(contarComunicados(), 0);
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