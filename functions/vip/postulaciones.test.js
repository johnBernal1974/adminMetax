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
    ref,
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
      return referencias
        .filter((ref) => typeof ref.path === "string")
        .map(obtenerDocumento);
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

            update(ref, datos) {
              escrituras.push({
                ruta: ref.path,
                datos,
                actualizar: true,
              });
            },
    });

        for (const escritura of escrituras) {
          const existe = documentos.has(escritura.ruta);

          if (escritura.actualizar && !existe) {
            throw new Error("Documento inexistente");
          }

          if (!escritura.actualizar && existe) {
            throw new Error("Documento duplicado");
          }
        }

        for (const escritura of escrituras) {
          documentos.set(
            escritura.ruta,
            escritura.actualizar
              ? {
                  ...documentos.get(escritura.ruta),
                  ...escritura.datos,
                }
              : escritura.datos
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

                        async getMetadata() {
                          if (!archivos.has(ruta)) {
                            throw new Error("Archivo inexistente");
                          }

                          return [{
                            size: String(archivos.get(ruta).length),
                            contentType: "image/jpeg",
                          }];
                        },

                        async download() {
                          if (!archivos.has(ruta)) {
                            throw new Error("Archivo inexistente");
                          }

                          return [archivos.get(ruta)];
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
  listarPostulacionesVip,
  obtenerDetallePostulacionVip,
  resolverPostulacionVip,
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

// ======================================================
// PRUEBAS ADMINISTRATIVAS META X VIP
// ======================================================

function prepararOperadorVip(
  rol = "Master",
  activo = true
) {
  documentos.set("Operadores/operador-prueba", {
    "01_Nombres": "Operador",
    "02_Apellidos": "Prueba",
    "20_Rol": rol,
    activo,
  });
}

async function listarVip(estado = "pendiente") {
  return listarPostulacionesVip.run({
    auth: {
      uid: "operador-prueba",
    },
    data: {
      estado,
    },
  });
}

test("27 - Master consulta postulaciones pendientes", async () => {
  prepararEntorno();
  prepararOperadorVip();

  Object.assign(documentos.get(RUTA_CONDUCTOR), {
    "01_Nombres": "Juan",
    "02_Apellidos": "Perez",
    "07_Celular": "3001234567",
  });

  Object.assign(documentos.get(RUTA_VEHICULO), {
    "18_Placa": "ABC123",
    "15_Marca": "Kia",
    "16_Color": "Amarillo",
  });

  const registro = await ejecutar();
  const resultado = await listarVip();

  assert.equal(resultado.total, 1);

  const postulacion = resultado.postulaciones[0];

  assert.equal(
    postulacion.postulacion_id,
    registro.postulacion_id
  );

  assert.equal(postulacion.nombre, "Juan Perez");
  assert.equal(postulacion.celular, "3001234567");
  assert.equal(postulacion.placa, "ABC123");
  assert.equal(postulacion.marca, "Kia");
  assert.equal(postulacion.modelo, "2021");
  assert.equal(postulacion.color, "Amarillo");
  assert.equal(postulacion.estado, "pendiente");
  assert.equal(postulacion.vehiculo_activo, true);
  assert.equal(postulacion.inspeccion_aprobada, false);
  assert.equal(postulacion.cenefa_instalada, false);
  assert.equal(typeof postulacion.creado_en, "number");
  assert.equal("fotos" in postulacion, false);
  assert.equal(intentosGuardado, 5);
});

test("28 - Operador Full autorizado", async () => {
  prepararEntorno();
  prepararOperadorVip("operadorFull");

  await ejecutar();

  const resultado = await listarVip();

  assert.equal(resultado.total, 1);
});

test("29 - Rechazar roles no autorizados", async () => {
  prepararEntorno();

  for (const rol of [
    "operador1",
    "operador2",
    "contador",
    "adminRecargas",
    "operador_bases",
    "operadorSeguimientoMap",
  ]) {
    prepararOperadorVip(rol);

    await assert.rejects(
      listarVip(),
      { code: "permission-denied" }
    );
  }
});

test("30 - Rechazar operador inactivo", async () => {
  prepararEntorno();
  prepararOperadorVip("Master", false);

  await assert.rejects(
    listarVip(),
    { code: "permission-denied" }
  );
});

test("31 - Rechazar consulta sin autenticacion", async () => {
  prepararEntorno();

  await assert.rejects(
    listarPostulacionesVip.run({
      data: {
        estado: "pendiente",
      },
    }),
    { code: "unauthenticated" }
  );
});

test("32 - Rechazar operador inexistente", async () => {
  prepararEntorno();

  await assert.rejects(
    listarVip(),
    { code: "permission-denied" }
  );
});

test("33 - Consultar postulaciones aprobadas", async () => {
  prepararEntorno();
  prepararOperadorVip();

  const registro = await ejecutar();

  const postulacion = documentos.get(
    `postulaciones_vip/${registro.postulacion_id}`
  );

  postulacion.estado = "aprobada";
  postulacion.inspeccion_aprobada = true;
  postulacion.cenefa_instalada = true;

  const resultado = await listarVip("aprobada");

  assert.equal(resultado.total, 1);
  assert.equal(resultado.postulaciones[0].estado, "aprobada");

  assert.equal(
    resultado.postulaciones[0].inspeccion_aprobada,
    true
  );

  assert.equal(
    resultado.postulaciones[0].cenefa_instalada,
    true
  );

  assert.equal((await listarVip("pendiente")).total, 0);
});

test("34 - Consultar postulaciones rechazadas", async () => {
  prepararEntorno();
  prepararOperadorVip();

  const registro = await ejecutar();

  documentos.get(
    `postulaciones_vip/${registro.postulacion_id}`
  ).estado = "rechazada";

  const resultado = await listarVip("rechazada");

  assert.equal(resultado.total, 1);

  assert.equal(
    resultado.postulaciones[0].estado,
    "rechazada"
  );

  assert.equal((await listarVip("pendiente")).total, 0);
});

test("35 - Conservar vehiculo originalmente postulado", async () => {
  prepararEntorno();
  prepararOperadorVip();

  documentos.get(RUTA_VEHICULO)["18_Placa"] = "ABC123";

  await ejecutar();

  documentos.get(RUTA_CONDUCTOR).vehiculoActivoId =
    "XYZ999";

  documentos.set(
    `${RUTA_CONDUCTOR}/vehiculos/XYZ999`,
    {
      "18_Placa": "XYZ999",
      "17_Modelo": "2026",
    }
  );

  const resultado = await listarVip();
  const postulacion = resultado.postulaciones[0];

  assert.equal(postulacion.vehiculo_id, "ABC123");
  assert.equal(postulacion.placa, "ABC123");
  assert.equal(postulacion.modelo, "2021");
  assert.equal(postulacion.vehiculo_activo, false);
});

test("36 - Listado sin postulaciones", async () => {
  prepararEntorno();
  prepararOperadorVip();

  const resultado = await listarVip();

  assert.deepEqual(resultado, {
    postulaciones: [],
    total: 0,
  });
});

test("37 - Rechazar estado de consulta invalido", async () => {
  prepararEntorno();
  prepararOperadorVip();

  await assert.rejects(
    listarVip("desconocido"),
    { code: "invalid-argument" }
  );
});

// ======================================================
// PRUEBAS DEL DETALLE ADMINISTRATIVO VIP
// ======================================================

async function detalleVip(postulacionId) {
  return obtenerDetallePostulacionVip.run({
    auth: {
      uid: "operador-prueba",
    },
    data: {
      postulacion_id: postulacionId,
    },
  });
}

test("38 - Consultar detalle con cinco fotografias", async () => {
  prepararEntorno();
  prepararOperadorVip();

  const registro = await ejecutar({
    vidrios_polarizados: true,
  });

  const resultado = await detalleVip(
    registro.postulacion_id
  );

  assert.equal(
    resultado.postulacion_id,
    registro.postulacion_id
  );

  assert.equal(resultado.estado, "pendiente");
  assert.equal(resultado.vehiculo_id, "ABC123");
  assert.equal(resultado.vidrios_polarizados, true);
  assert.equal(resultado.acepta_inspeccion, true);
  assert.equal(resultado.inspeccion_aprobada, false);
  assert.equal(resultado.cenefa_instalada, false);

  for (const requisito of REQUISITOS) {
    assert.equal(resultado.requisitos[requisito], true);
  }

  assert.equal(Object.keys(resultado.fotos).length, 5);

  const guardada = documentos.get(
    `postulaciones_vip/${registro.postulacion_id}`
  );

  for (const tipo of TIPOS_FOTOS) {
    assert.equal(
      resultado.fotos[tipo],
      archivos.get(guardada.fotos[tipo]).toString("base64")
    );
  }

  assert.equal(archivos.size, 5);
  assert.equal(intentosGuardado, 5);
  assert.equal(contarPostulaciones(), 1);
});

test("39 - Operador Full consulta detalle", async () => {
  prepararEntorno();
  prepararOperadorVip("operadorFull");

  const registro = await ejecutar();

  const resultado = await detalleVip(
    registro.postulacion_id
  );

  assert.equal(Object.keys(resultado.fotos).length, 5);
});

test("40 - Rechazar detalle a operador no autorizado", async () => {
  prepararEntorno();
  prepararOperadorVip("operador2");

  const registro = await ejecutar();

  await assert.rejects(
    detalleVip(registro.postulacion_id),
    { code: "permission-denied" }
  );
});

test("41 - Rechazar detalle sin autenticacion", async () => {
  prepararEntorno();

  await assert.rejects(
    obtenerDetallePostulacionVip.run({
      data: {
        postulacion_id: "a".repeat(64),
      },
    }),
    { code: "unauthenticated" }
  );
});

test("42 - Rechazar identificador invalido", async () => {
  prepararEntorno();
  prepararOperadorVip();

  await assert.rejects(
    detalleVip("invalido"),
    { code: "invalid-argument" }
  );
});

test("43 - Rechazar postulacion inexistente", async () => {
  prepararEntorno();
  prepararOperadorVip();

  await assert.rejects(
    detalleVip("a".repeat(64)),
    { code: "not-found" }
  );
});

test("44 - Rechazar fotografia con ruta ajena", async () => {
  prepararEntorno();
  prepararOperadorVip();

  const registro = await ejecutar();

  const postulacion = documentos.get(
    `postulaciones_vip/${registro.postulacion_id}`
  );

  postulacion.fotos.baul =
    "gastos/otro-documento/soporte.jpg";

  await assert.rejects(
    detalleVip(registro.postulacion_id),
    { code: "failed-precondition" }
  );
});

test("45 - Controlar fotografia inexistente", async () => {
  prepararEntorno();
  prepararOperadorVip();

  const registro = await ejecutar();

  const postulacion = documentos.get(
    `postulaciones_vip/${registro.postulacion_id}`
  );

  archivos.delete(postulacion.fotos.baul);

  await assert.rejects(
    detalleVip(registro.postulacion_id),
    { code: "internal" }
  );
});

test("46 - Rechazar fotografia superior al limite", async () => {
  prepararEntorno();
  prepararOperadorVip();

  const registro = await ejecutar();

  const postulacion = documentos.get(
    `postulaciones_vip/${registro.postulacion_id}`
  );

  archivos.set(
    postulacion.fotos.baul,
    Buffer.alloc(2 * 1024 * 1024 + 1)
  );

  await assert.rejects(
    detalleVip(registro.postulacion_id),
    { code: "failed-precondition" }
  );
});

// ======================================================
// PRUEBAS DE APROBACIÓN Y RECHAZO VIP
// ======================================================

async function resolverVip(postulacionId, cambios = {}) {
  return resolverPostulacionVip.run({
    auth: {
      uid: "operador-prueba",
    },
    data: {
      postulacion_id: postulacionId,
      decision: "aprobada",
      inspeccion_aprobada: true,
      cenefa_instalada: true,
      ...cambios,
    },
  });
}

test("47 - Aprobar postulacion correctamente", async () => {
  prepararEntorno();
  prepararOperadorVip();

  const registro = await ejecutar();

  const resultado = await resolverVip(
    registro.postulacion_id
  );

  assert.equal(resultado.resuelto, true);
  assert.equal(resultado.estado, "aprobada");

  const datos = documentos.get(
    `postulaciones_vip/${registro.postulacion_id}`
  );

  assert.equal(datos.estado, "aprobada");

  const vehiculo = documentos.get(
    `Drivers/${datos.conductor_id}/vehiculos/${datos.vehiculo_id}`
  );

  assert.equal(vehiculo.vip, true);
  assert.equal(datos.inspeccion_aprobada, true);
  assert.equal(datos.cenefa_instalada, true);
  assert.equal(datos.motivo_rechazo, null);
  assert.equal(datos.resuelto_por.rol, "Master");
  assert.equal(datos.resuelto_por.uid, "operador-prueba");
  assert.equal(typeof datos.resuelto_en.toMillis(), "number");

  assert.equal((await consultarVip()).estado, "aprobada");
  assert.equal(archivos.size, 5);
});

test("48 - Operador Full puede aprobar", async () => {
  prepararEntorno();
  prepararOperadorVip("operadorFull");

  const registro = await ejecutar();

  const resultado = await resolverVip(
    registro.postulacion_id
  );

  assert.equal(resultado.estado, "aprobada");
});

test("49 - Impedir aprobacion sin inspeccion o cenefa", async () => {
  prepararEntorno();
  prepararOperadorVip();

  const registro = await ejecutar();

  for (const cambios of [
    { inspeccion_aprobada: false },
    { cenefa_instalada: false },
  ]) {
    await assert.rejects(
      resolverVip(registro.postulacion_id, cambios),
      { code: "failed-precondition" }
    );
  }

  assert.equal((await consultarVip()).estado, "pendiente");
});

test("50 - Rechazar postulacion con motivo", async () => {
  prepararEntorno();
  prepararOperadorVip();

  const registro = await ejecutar();

  const resultado = await resolverVip(
    registro.postulacion_id,
    {
      decision: "rechazada",
      inspeccion_aprobada: false,
      cenefa_instalada: false,
      motivo: "Tapiceria en mal estado",
    }
  );

  assert.equal(resultado.estado, "rechazada");

  const datos = documentos.get(
    `postulaciones_vip/${registro.postulacion_id}`
  );

  assert.equal(
    datos.motivo_rechazo,
    "Tapiceria en mal estado"
  );

const vehiculo = documentos.get(
  `Drivers/${datos.conductor_id}/vehiculos/${datos.vehiculo_id}`
);

assert.notEqual(vehiculo.vip, true);
  assert.equal(datos.resuelto_por.rol, "Master");
  assert.equal((await consultarVip()).estado, "rechazada");
  assert.equal(archivos.size, 5);
});

test("51 - Impedir rechazo sin motivo valido", async () => {
  prepararEntorno();
  prepararOperadorVip();

  const registro = await ejecutar();

  for (const motivo of ["", "   ", "a".repeat(1001)]) {
    await assert.rejects(
      resolverVip(registro.postulacion_id, {
        decision: "rechazada",
        motivo,
      }),
      { code: "invalid-argument" }
    );
  }

  assert.equal((await consultarVip()).estado, "pendiente");
});

test("52 - Impedir resolver a operadores no autorizados", async () => {
  prepararEntorno();

  const registro = await ejecutar();

  for (const rol of ["operador1", "operador2", "contador"]) {
    prepararOperadorVip(rol);

    await assert.rejects(
      resolverVip(registro.postulacion_id),
      { code: "permission-denied" }
    );
  }

  prepararOperadorVip("Master", false);

  await assert.rejects(
    resolverVip(registro.postulacion_id),
    { code: "permission-denied" }
  );

  assert.equal((await consultarVip()).estado, "pendiente");
});

test("53 - Impedir aprobacion si cambio el vehiculo activo", async () => {
  prepararEntorno();
  prepararOperadorVip();

  const registro = await ejecutar();

  documentos.get(RUTA_CONDUCTOR).vehiculoActivoId =
    "XYZ999";

  await assert.rejects(
    resolverVip(registro.postulacion_id),
    { code: "failed-precondition" }
  );

  assert.equal(
    documentos.get(
      `postulaciones_vip/${registro.postulacion_id}`
    ).estado,
    "pendiente"
  );
});

test("54 - Impedir aprobacion de conductor bloqueado", async () => {
  prepararEntorno();
  prepararOperadorVip();

  const registro = await ejecutar();

  documentos.get(RUTA_CONDUCTOR)[
    "38_Esta_bloqueado"
  ] = true;

  await assert.rejects(
    resolverVip(registro.postulacion_id),
    { code: "permission-denied" }
  );
});

test("55 - Impedir resolver dos veces", async () => {
  prepararEntorno();
  prepararOperadorVip();

  const registro = await ejecutar();

  await resolverVip(registro.postulacion_id);

  await assert.rejects(
    resolverVip(registro.postulacion_id),
    { code: "failed-precondition" }
  );

  assert.equal((await consultarVip()).estado, "aprobada");
});

test("56 - Impedir nueva postulacion despues del rechazo", async () => {
  prepararEntorno();
  prepararOperadorVip();

  const registro = await ejecutar();

  await resolverVip(registro.postulacion_id, {
    decision: "rechazada",
    inspeccion_aprobada: false,
    cenefa_instalada: false,
    motivo: "No cumple requisitos",
  });

  const resultado = await ejecutar();

  assert.equal(resultado.yaExiste, true);
  assert.equal(resultado.estado, "rechazada");
  assert.equal(contarPostulaciones(), 1);
  assert.equal(archivos.size, 5);
  assert.equal(intentosGuardado, 5);
});