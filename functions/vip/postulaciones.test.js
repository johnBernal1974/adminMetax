"use strict";

const test = require("node:test");
const assert = require("node:assert/strict");
const admin = require("firebase-admin");
const { Timestamp } = require("firebase-admin/firestore");

const documentos = new Map();
const archivos = new Map();

let intentosGuardado = 0;
let falloGuardado = 0;
let antesTransaccion = null;

const RUTA_CONDUCTOR = "Drivers/conductor-prueba";
const RUTA_VEHICULO = `${RUTA_CONDUCTOR}/vehiculos/ABC123`;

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

// ======================================================
// SIMULACIÓN DE FIRESTORE
// ======================================================

function crearReferencia(ruta) {
  return {
    path: ruta,
    id: ruta.split("/").pop(),

    doc(id) {
      return crearReferencia(`${ruta}/${id}`);
    },

    collection(nombre) {
      return crearReferencia(`${ruta}/${nombre}`);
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

  async getAll(...referencias) {
    return referencias.map(obtenerDocumento);
  },

  async runTransaction(callback) {
    if (antesTransaccion) {
      await antesTransaccion();
    }

    const escrituras = [];

    const resultado = await callback({
      async get(ref) {
        return obtenerDocumento(ref);
      },

      create(ref, datos) {
        escrituras.push({
          ruta: ref.path,
          datos,
        });
      },
    });

    for (const escritura of escrituras) {
      if (documentos.has(escritura.ruta)) {
        throw new Error("Documento duplicado");
      }
    }

    for (const escritura of escrituras) {
      documentos.set(
        escritura.ruta,
        escritura.datos
      );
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

// ======================================================
// SIMULACIÓN DE STORAGE
// ======================================================

function storageSimulado() {
  return {
    bucket(nombre) {
      assert.equal(
        nombre,
        "apptaxi-e641d.firebasestorage.app"
      );

      return {
        file(ruta) {
          return {
            async save(contenido, opciones) {
              intentosGuardado++;

              if (intentosGuardado === falloGuardado) {
                throw new Error("Fallo simulado de Storage");
              }

              assert.equal(
                opciones.metadata.contentType,
                "image/jpeg"
              );

              assert.equal(
                opciones.metadata.cacheControl,
                "private, no-store"
              );

              assert.equal(
                opciones.preconditionOpts.ifGenerationMatch,
                0
              );

              if (archivos.has(ruta)) {
                throw new Error("Archivo duplicado");
              }

              archivos.set(ruta, contenido);
            },

            async delete() {
              archivos.delete(ruta);
            },
          };
        },
      };
    },
  };
}

Object.defineProperty(admin, "firestore", {
  configurable: true,
  value: firestoreSimulado,
});

Object.defineProperty(admin, "storage", {
  configurable: true,
  value: storageSimulado,
});

const {
  registrarPostulacionVip,
  consultarPostulacionVip,
} = require("./postulaciones");
// ======================================================
// DATOS DE PRUEBA
// ======================================================

function prepararEntorno() {
  documentos.clear();
  archivos.clear();

  intentosGuardado = 0;
  falloGuardado = 0;
  antesTransaccion = null;

  documentos.set(RUTA_CONDUCTOR, {
    Verificacion_Status: "activado",
    "38_Esta_bloqueado": false,
    vehiculoActivoId: "ABC123",
  });

  documentos.set(RUTA_VEHICULO, {
    "17_Modelo": "2021",
  });
}

function crearSolicitud(cambios = {}) {
  const foto = Buffer.from([
    0xff, 0xd8, 0xff, 0xe0,
    0x00, 0x10, 0xff, 0xd9,
  ]).toString("base64");

  return {
    auth: {
      uid: "conductor-prueba",
    },

    data: {
      vehiculo_id: "ABC123",

      requisitos: Object.fromEntries(
        REQUISITOS.map((tipo) => [tipo, true])
      ),

      vidrios_polarizados: false,

      acepta_inspeccion: true,

      fotos: Object.fromEntries(
        TIPOS_FOTOS.map((tipo) => [tipo, foto])
      ),

      ...cambios,
    },
  };
}

async function ejecutar(cambios = {}) {
  return registrarPostulacionVip.run(
    crearSolicitud(cambios)
  );
}

function contarPostulaciones() {
  return [...documentos.keys()].filter(
    (ruta) => ruta.startsWith("postulaciones_vip/")
  ).length;
}

function verificarSinRegistro() {
  assert.equal(contarPostulaciones(), 0);
  assert.equal(archivos.size, 0);
}

// ======================================================
// PRUEBAS VIP
// ======================================================

test("01 - Rechazar solicitud sin autenticación", async () => {
  prepararEntorno();

  const solicitud = crearSolicitud();

  delete solicitud.auth;

  await assert.rejects(
    registrarPostulacionVip.run(solicitud),
    { code: "unauthenticated" }
  );

  verificarSinRegistro();
});

test("02 - Registrar postulación válida modelo 2021", async () => {
  prepararEntorno();

  const resultado = await ejecutar();

  assert.equal(resultado.registrado, true);
  assert.equal(resultado.yaExiste, false);
  assert.equal(resultado.estado, "pendiente");

  const postulacion = documentos.get(
    `postulaciones_vip/${resultado.postulacion_id}`
  );

  assert.equal(
    postulacion.conductor_id,
    "conductor-prueba"
  );

  assert.equal(postulacion.vehiculo_id, "ABC123");
  assert.equal(postulacion.estado, "pendiente");
  assert.equal(postulacion.inspeccion_aprobada, false);
  assert.equal(postulacion.cenefa_instalada, false);
  assert.equal(postulacion.acepta_inspeccion, true);
  assert.equal(postulacion.vidrios_polarizados, false);

  assert.equal(
    Object.keys(postulacion.requisitos).length,
    7
  );

  assert.ok(postulacion.creado_en);
  assert.ok(postulacion.actualizado_en);

  assert.equal(contarPostulaciones(), 1);
  assert.equal(archivos.size, 5);

  for (const tipo of TIPOS_FOTOS) {
    assert.ok(
      archivos.has(postulacion.fotos[tipo])
    );
  }
});

test("03 - Permitir vidrios polarizados", async () => {
  prepararEntorno();

  const resultado = await ejecutar({
    vidrios_polarizados: true,
  });

  const postulacion = documentos.get(
    `postulaciones_vip/${resultado.postulacion_id}`
  );

  assert.equal(postulacion.vidrios_polarizados, true);
});

test("04 - Rechazar conductor inexistente", async () => {
  prepararEntorno();

  documentos.delete(RUTA_CONDUCTOR);

  await assert.rejects(
    ejecutar(),
    { code: "not-found" }
  );

  verificarSinRegistro();
});

test("05 - Rechazar conductor bloqueado", async () => {
  prepararEntorno();

  documentos.get(RUTA_CONDUCTOR)[
    "38_Esta_bloqueado"
  ] = true;

  await assert.rejects(
    ejecutar(),
    { code: "permission-denied" }
  );

  verificarSinRegistro();
});

test("06 - Rechazar conductor no activado", async () => {
  prepararEntorno();

  documentos.get(RUTA_CONDUCTOR)
    .Verificacion_Status = "registrado";

  await assert.rejects(
    ejecutar(),
    { code: "permission-denied" }
  );

  verificarSinRegistro();
});

test("07 - Rechazar vehículo diferente al activo", async () => {
  prepararEntorno();

  await assert.rejects(
    ejecutar({ vehiculo_id: "XYZ999" }),
    { code: "failed-precondition" }
  );

  verificarSinRegistro();
});

test("08 - Rechazar vehículo inexistente", async () => {
  prepararEntorno();

  documentos.delete(RUTA_VEHICULO);

  await assert.rejects(
    ejecutar(),
    { code: "not-found" }
  );

  verificarSinRegistro();
});

test("09 - Rechazar modelos anteriores a 2021 o inválidos", async () => {
  for (const modelo of ["2020", "", null, "incorrecto"]) {
    prepararEntorno();

    documentos.get(RUTA_VEHICULO)["17_Modelo"] =
      modelo;

    await assert.rejects(
      ejecutar(),
      { code: "failed-precondition" }
    );

    verificarSinRegistro();
  }
});

test("10 - Rechazar requisitos incompletos", async () => {
  prepararEntorno();

  const solicitud = crearSolicitud();

  solicitud.data.requisitos.aire_acondicionado = false;

  await assert.rejects(
    registrarPostulacionVip.run(solicitud),
    { code: "invalid-argument" }
  );

  verificarSinRegistro();
});

test("11 - Rechazar inspección no aceptada", async () => {
  prepararEntorno();

  await assert.rejects(
    ejecutar({ acepta_inspeccion: false }),
    { code: "invalid-argument" }
  );

  verificarSinRegistro();
});

test("12 - Rechazar fotografías incompletas", async () => {
  prepararEntorno();

  const solicitud = crearSolicitud();

  delete solicitud.data.fotos.baul;

  await assert.rejects(
    registrarPostulacionVip.run(solicitud),
    { code: "invalid-argument" }
  );

  verificarSinRegistro();
});

test("13 - Rechazar fotografía con formato inválido", async () => {
  prepararEntorno();

  const solicitud = crearSolicitud();

  solicitud.data.fotos.baul =
    Buffer.from("archivo incorrecto").toString("base64");

  await assert.rejects(
    registrarPostulacionVip.run(solicitud),
    { code: "invalid-argument" }
  );

  verificarSinRegistro();
});

test("14 - Rechazar fotografía superior a 2 MB", async () => {
  prepararEntorno();

  const solicitud = crearSolicitud();

  solicitud.data.fotos.baul = Buffer.alloc(
    2 * 1024 * 1024 + 1
  ).toString("base64");

  await assert.rejects(
    registrarPostulacionVip.run(solicitud),
    { code: "invalid-argument" }
  );

  verificarSinRegistro();
});

test("15 - Evitar postulaciones duplicadas", async () => {
  prepararEntorno();

  const primero = await ejecutar();
  const segundo = await ejecutar();

  assert.equal(segundo.yaExiste, true);

  assert.equal(
    primero.postulacion_id,
    segundo.postulacion_id
  );

  assert.equal(contarPostulaciones(), 1);
  assert.equal(archivos.size, 5);
  assert.equal(intentosGuardado, 5);
});

test("16 - Limpiar fotografías si falla Storage", async () => {
  prepararEntorno();

  falloGuardado = 3;

  await assert.rejects(
    ejecutar(),
    { code: "internal" }
  );

  verificarSinRegistro();
});

test("17 - Revalidar vehículo antes del registro", async () => {
  prepararEntorno();

  antesTransaccion = () => {
    documentos.get(RUTA_CONDUCTOR)
      .vehiculoActivoId = "XYZ999";
  };

  await assert.rejects(
    ejecutar(),
    { code: "failed-precondition" }
  );

  verificarSinRegistro();
});

test("18 - Impedir aprobación enviada desde el celular", async () => {
  prepararEntorno();

  const resultado = await ejecutar({
    estado: "aprobado",
    inspeccion_aprobada: true,
    cenefa_instalada: true,
    conductor_id: "otro-conductor",
  });

  const postulacion = documentos.get(
    `postulaciones_vip/${resultado.postulacion_id}`
  );

  assert.equal(postulacion.estado, "pendiente");
  assert.equal(postulacion.inspeccion_aprobada, false);
  assert.equal(postulacion.cenefa_instalada, false);

  assert.equal(
    postulacion.conductor_id,
    "conductor-prueba"
  );
});

// ======================================================
// PRUEBAS DE CONSULTA PREVIA VIP
// ======================================================

async function consultarVip(vehiculoId = "ABC123") {
  return consultarPostulacionVip.run({
    auth: {
      uid: "conductor-prueba",
    },
    data: {
      vehiculo_id: vehiculoId,
    },
  });
}

test("19 - Consultar vehículo sin postulación", async () => {
  prepararEntorno();

  const resultado = await consultarVip();

  assert.deepEqual(resultado, {
    existe: false,
    estado: null,
  });

  verificarSinRegistro();
  assert.equal(intentosGuardado, 0);
});

test("20 - Consultar postulación pendiente", async () => {
  prepararEntorno();

  await ejecutar();

  const resultado = await consultarVip();

  assert.deepEqual(resultado, {
    existe: true,
    estado: "pendiente",
  });

  assert.equal(contarPostulaciones(), 1);
  assert.equal(archivos.size, 5);
  assert.equal(intentosGuardado, 5);
});

test("21 - Consultar postulación aprobada", async () => {
  prepararEntorno();

  const registro = await ejecutar();

  const postulacion = documentos.get(
    `postulaciones_vip/${registro.postulacion_id}`
  );

  postulacion.estado = "aprobada";
  postulacion.inspeccion_aprobada = true;
  postulacion.cenefa_instalada = true;

  const resultado = await consultarVip();

  assert.deepEqual(resultado, {
    existe: true,
    estado: "aprobada",
  });

  assert.equal(contarPostulaciones(), 1);
  assert.equal(archivos.size, 5);
  assert.equal(intentosGuardado, 5);
});

test("22 - Consultar postulación rechazada", async () => {
  prepararEntorno();

  const registro = await ejecutar();

  documentos.get(
    `postulaciones_vip/${registro.postulacion_id}`
  ).estado = "rechazada";

  const resultado = await consultarVip();

  assert.deepEqual(resultado, {
    existe: true,
    estado: "rechazada",
  });

  assert.equal(contarPostulaciones(), 1);
  assert.equal(archivos.size, 5);
  assert.equal(intentosGuardado, 5);
});

test("23 - Rechazar consulta sin autenticación", async () => {
  prepararEntorno();

  await assert.rejects(
    consultarPostulacionVip.run({
      data: {
        vehiculo_id: "ABC123",
      },
    }),
    { code: "unauthenticated" }
  );

  verificarSinRegistro();
});

test("24 - Rechazar consulta de vehículo diferente al activo", async () => {
  prepararEntorno();

  await assert.rejects(
    consultarVip("XYZ999"),
    { code: "failed-precondition" }
  );

  verificarSinRegistro();
});

test("25 - Rechazar consulta de conductor bloqueado", async () => {
  prepararEntorno();

  documentos.get(RUTA_CONDUCTOR)[
    "38_Esta_bloqueado"
  ] = true;

  await assert.rejects(
    consultarVip(),
    { code: "permission-denied" }
  );

  verificarSinRegistro();
});

test("26 - Rechazar consulta con estado desconocido", async () => {
  prepararEntorno();

  const registro = await ejecutar();

  documentos.get(
    `postulaciones_vip/${registro.postulacion_id}`
  ).estado = "desconocido";

  await assert.rejects(
    consultarVip(),
    { code: "failed-precondition" }
  );

  assert.equal(contarPostulaciones(), 1);
  assert.equal(archivos.size, 5);
  assert.equal(intentosGuardado, 5);
});