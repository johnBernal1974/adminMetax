
"use strict";

const test = require("node:test");
const assert = require("node:assert/strict");
const admin = require("firebase-admin");
const { Timestamp } = require("firebase-admin/firestore");

// ======================================================
// SIMULACIÓN DE FIRESTORE Y FCM
// ======================================================

const documentos = new Map();

let lotesFCM = [];
let lotesAlmacenados = [];
let respuestaFCM;
let interrumpirPreparacion = false;
let colaTransacciones = Promise.resolve();

function obtenerDocumento(ref) {
  return {
    id: ref.id,
    ref,
    exists: documentos.has(ref.path),

    data() {
      return documentos.get(ref.path);
    },
  };
}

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

function crearConsulta(
  ruta,
  filtros = [],
  maximo = Infinity,
  orden = null
) {
  return {
    ...crearReferencia(ruta),

    where(campo, operador, valor) {
      return crearConsulta(
        ruta,
        [...filtros, { campo, operador, valor }],
        maximo,
        orden
      );
    },

    select() {
      return this;
    },

    limit(cantidad) {
      return crearConsulta(
        ruta,
        filtros,
        cantidad,
        orden
      );
    },

    orderBy(campo, direccion = "asc") {
      return crearConsulta(
        ruta,
        filtros,
        maximo,
        { campo, direccion }
      );
    },

    async get() {
      let docs = [...documentos.keys()]
        .filter(path =>
          path.startsWith(`${ruta}/`) &&
          path.split("/").length ===
            ruta.split("/").length + 1
        )
        .map(path =>
          obtenerDocumento(crearReferencia(path))
        )
        .filter(doc =>
          filtros.every(filtro => {
            const valor = doc.data()[filtro.campo];

            if (filtro.operador === "==") {
              return valor === filtro.valor;
            }

            if (filtro.operador === "in") {
              return filtro.valor.includes(valor);
            }

            throw new Error(
              `Operador no simulado: ${filtro.operador}`
            );
          })
        );

      if (orden) {
        docs = docs
          .filter(doc =>
            doc.data()[orden.campo] !== undefined
          )
          .sort((a, b) => {
            const valorA = a.data()[orden.campo];
            const valorB = b.data()[orden.campo];

            const x = valorA?.toMillis?.() ?? valorA;
            const y = valorB?.toMillis?.() ?? valorB;

            return orden.direccion === "desc"
              ? y - x
              : x - y;
          });
      }

      docs = docs.slice(0, maximo);

      return {
        docs,
        size: docs.length,
        empty: docs.length === 0,
      };
    },
  };
}

function aplicarCampos(original, cambios) {
  const resultado = { ...original };

  for (const [campo, valor] of Object.entries(cambios)) {

    if (valor?.__simulado === "delete") {
      delete resultado[campo];

    } else if (valor?.__simulado === "increment") {
      resultado[campo] =
        (resultado[campo] ?? 0) + valor.cantidad;

    } else {
      resultado[campo] = valor;
    }
  }

  return resultado;
}

async function obtenerVarios(...refs) {
  return refs
    .filter(ref => typeof ref?.path === "string")
    .map(ref => obtenerDocumento(ref));
}

const dbSimulada = {

  collection(nombre) {
    return crearConsulta(nombre);
  },

  getAll: obtenerVarios,

  runTransaction(callback) {

    const ejecutar = async () => {

      const escrituras = [];

      const tx = {

        async get(ref) {
          return ref.get();
        },

        getAll: obtenerVarios,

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

      const resultado = await callback(tx);

      const cantidadAsignaciones =
        escrituras.filter(e =>
          e.tipo === "create" &&
          e.ruta.startsWith(
            "comunicados_destinatarios/"
          )
        ).length;

      // Simular interrupción después del primer lote.

      if (
        interrumpirPreparacion &&
        cantidadAsignaciones > 0 &&
        lotesAlmacenados.length === 1
      ) {
        interrumpirPreparacion = false;

        throw new Error(
          "Interrupción simulada de preparación"
        );
      }

      const copia = new Map(documentos);

      for (const escritura of escrituras) {

        const { tipo, ruta, datos } = escritura;

        if (tipo === "create") {

          assert.equal(
            copia.has(ruta),
            false,
            "Documento duplicado"
          );

          copia.set(
            ruta,
            aplicarCampos({}, datos)
          );

        } else {

          assert.ok(
            copia.has(ruta),
            "Documento inexistente"
          );

          copia.set(
            ruta,
            aplicarCampos(copia.get(ruta), datos)
          );
        }
      }

      documentos.clear();

      for (const [ruta, datos] of copia) {
        documentos.set(ruta, datos);
      }

      if (cantidadAsignaciones > 0) {
        lotesAlmacenados.push(
          cantidadAsignaciones
        );
      }

      return resultado;
    };

    // Serializar transacciones para simular exclusión
    // entre operaciones simultáneas.

    const operacion =
      colaTransacciones.then(ejecutar);

    colaTransacciones =
      operacion.catch(() => {});

    return operacion;
  },
};

function firestoreSimulado() {
  return dbSimulada;
}

firestoreSimulado.Timestamp = Timestamp;

firestoreSimulado.FieldValue = {

  serverTimestamp() {
    return Timestamp.now();
  },

  increment(cantidad) {
    return {
      __simulado: "increment",
      cantidad,
    };
  },

  delete() {
    return {
      __simulado: "delete",
    };
  },
};

function messagingSimulado() {
  return {

    async sendEach(mensajes) {

      assert.ok(mensajes.length <= 100);

      lotesFCM.push(mensajes);

      if (respuestaFCM) {
        return respuestaFCM(mensajes);
      }

      return {
        responses: mensajes.map(mensaje => ({
          success: true,
          messageId: `fcm-${mensaje.token}`,
        })),
      };
    },
  };
}

// Sustituir Firebase antes de importar el backend.

Object.defineProperty(admin, "firestore", {
  configurable: true,
  value: firestoreSimulado,
});

Object.defineProperty(admin, "messaging", {
  configurable: true,
  value: messagingSimulado,
});

const {
  prepararComunicadoMasivo,
  procesarComunicadoMasivo,
  recuperarComunicadosMasivos,
} = require("./comunicados_masivos");

const {
  enviarComunicado,
  obtenerComunicadoConductor,
} = require("./comunicados");

// ======================================================
// DATOS Y FUNCIONES AUXILIARES
// ======================================================

const operador = {
  uid: "operador-prueba",
  nombre: "Operador Prueba",
  rol: "Master",
};

const contenido = {
  tipo_envio: "masivo",
  titulo: "Comunicado de prueba",
  mensaje_corto: "Información importante",
  contenido: "Contenido completo de prueba.",
  accion: "ninguna",
  imagen_url: null,
};

const operacionId = "12345678901234567890";

function prepararEntorno(cantidad = 530) {

  documentos.clear();

  lotesFCM = [];
  lotesAlmacenados = [];
  respuestaFCM = null;
  interrumpirPreparacion = false;
  colaTransacciones = Promise.resolve();

  documentos.set("Operadores/operador-prueba", {
    activo: true,
    "20_Rol": "Master",
    "01_Nombres": "Operador",
    "02_Apellidos": "Prueba",
  });

  for (let i = 0; i < cantidad; i++) {

    documentos.set(`Drivers/conductor-${i}`, {
      Verificacion_Status: "activado",
      "38_Esta_bloqueado": false,
      token: `token-${i}`,
    });
  }
}

function preparar(
  cambios = {},
  operadorActual = operador,
  segmento = { segmento: "general" }
) {
  return prepararComunicadoMasivo(
    { ...contenido, ...cambios },
    operadorActual,
    operacionId,
    segmento
  );
}

function obtenerComunicado(id) {
  return documentos.get(`comunicados/${id}`);
}

function obtenerDestinatarios(id) {
  return [...documentos.entries()]
    .filter(([ruta, datos]) =>
      ruta.startsWith(
        "comunicados_destinatarios/"
      ) &&
      datos.comunicado_id === id
    )
    .map(([, datos]) => datos);
}

function totalFCM() {
  return lotesFCM.reduce(
    (total, lote) => total + lote.length,
    0
  );
}

function verificarContadores(id) {

  const comunicado = obtenerComunicado(id);

  const destinatarios =
    obtenerDestinatarios(id);

  const campos = {
    enviado_fcm: "total_enviados_fcm",
    fallido: "total_fallidos",
    sin_token: "total_sin_token",
    incierto: "total_inciertos",
    no_elegible: "total_no_elegibles",
  };

  let total = 0;

  for (const [estado, campo] of Object.entries(campos)) {

    const cantidad = destinatarios.filter(
      d => d.estado_envio === estado
    ).length;

    assert.equal(
      comunicado[campo],
      cantidad,
      `Contador incorrecto: ${campo}`
    );

    total += cantidad;
  }

  assert.equal(
    total,
    comunicado.total_destinatarios
  );

  assert.equal(
    destinatarios.length,
    comunicado.total_destinatarios
  );
}

// ======================================================
// PRUEBAS DE ENVÍOS MASIVOS
// ======================================================

test("01 - Preparar 530 destinatarios en tres lotes", async () => {

  prepararEntorno();

  const resultado = await preparar();

  assert.equal(resultado.estado, "pendiente");
  assert.equal(resultado.total_destinatarios, 530);
  assert.equal(resultado.total_asignados, 530);

  assert.deepEqual(
    lotesAlmacenados,
    [200, 200, 130]
  );

  assert.equal(
    obtenerDestinatarios(
      resultado.comunicadoId
    ).length,
    530
  );

  assert.equal(totalFCM(), 0);
});

test("02 - Procesar 530 destinatarios en seis lotes FCM", async () => {

  prepararEntorno();

  const preparado = await preparar();

  const resultado =
    await procesarComunicadoMasivo(
      preparado.comunicadoId
    );

  assert.equal(resultado.estado, "procesado");

  assert.equal(
    resultado.total_enviados_fcm,
    530
  );

  assert.deepEqual(
    lotesFCM.map(lote => lote.length),
    [100, 100, 100, 100, 100, 30]
  );

  assert.equal(
    new Set(
      lotesFCM.flat().map(m => m.token)
    ).size,
    530
  );

  verificarContadores(
    preparado.comunicadoId
  );
});

test("03 - Repetir operación sin duplicar documentos", async () => {

  prepararEntorno();

  const primero = await preparar();
  const segundo = await preparar();

  assert.equal(
    primero.comunicadoId,
    segundo.comunicadoId
  );

  assert.equal(segundo.yaExistia, true);

  assert.deepEqual(
    lotesAlmacenados,
    [200, 200, 130]
  );

  assert.equal(totalFCM(), 0);
});

test("04 - Rechazar operación con contenido diferente", async () => {

  prepararEntorno(5);

  await preparar();

  await assert.rejects(
    preparar({ titulo: "Otro título" }),
    { code: "already-exists" }
  );

  assert.equal(totalFCM(), 0);
});

test("05 - Rechazar roles sin permiso masivo", async () => {

  prepararEntorno(5);

  for (const rol of [
    "operador1",
    "operador2",
    "contador",
  ]) {

    await assert.rejects(
      preparar({}, { ...operador, rol }),
      { code: "permission-denied" }
    );
  }

  assert.equal(totalFCM(), 0);
  assert.equal(lotesAlmacenados.length, 0);
});

test("06 - Excluir conductores bloqueados y no activados", async () => {

  prepararEntorno(5);

  documentos.get(
    "Drivers/conductor-0"
  )["38_Esta_bloqueado"] = true;

  documentos.get(
    "Drivers/conductor-1"
  ).Verificacion_Status = "registrado";

  const resultado = await preparar();

  assert.equal(
    resultado.total_destinatarios,
    3
  );
});

test("07 - Conservar destinatarios sin token", async () => {

  prepararEntorno(5);

  documentos.get(
    "Drivers/conductor-0"
  ).token = null;

  const preparado = await preparar();

  const resultado =
    await procesarComunicadoMasivo(
      preparado.comunicadoId
    );

  assert.equal(resultado.estado, "procesado");
  assert.equal(resultado.total_sin_token, 1);
  assert.equal(resultado.total_enviados_fcm, 4);
  assert.equal(totalFCM(), 4);

  verificarContadores(
    preparado.comunicadoId
  );
});

test("08 - Utilizar token obtenido después de la preparación", async () => {

  prepararEntorno(5);

  documentos.get(
    "Drivers/conductor-0"
  ).token = null;

  const preparado = await preparar();

  documentos.get(
    "Drivers/conductor-0"
  ).token = "token-nuevo";

  const resultado =
    await procesarComunicadoMasivo(
      preparado.comunicadoId
    );

  assert.equal(resultado.total_sin_token, 0);
  assert.equal(resultado.total_enviados_fcm, 5);

  verificarContadores(
    preparado.comunicadoId
  );
});

test("09 - Verificar nuevamente elegibilidad antes de FCM", async () => {

  prepararEntorno(5);

  const preparado = await preparar();

  documentos.get(
    "Drivers/conductor-0"
  )["38_Esta_bloqueado"] = true;

  documentos.delete(
    "Drivers/conductor-1"
  );

  const resultado =
    await procesarComunicadoMasivo(
      preparado.comunicadoId
    );

  assert.equal(resultado.total_no_elegibles, 2);
  assert.equal(resultado.total_enviados_fcm, 3);

  verificarContadores(
    preparado.comunicadoId
  );
});

test("10 - Consolidar resultados FCM diferentes", async () => {

  prepararEntorno(3);

  respuestaFCM = () => ({
    responses: [
      {
        success: true,
        messageId: "fcm-exitoso",
      },
      {
        success: false,
        error: {
          code:
            "messaging/registration-token-not-registered",
        },
      },
      {
        success: false,
        error: {
          code: "messaging/internal-error",
        },
      },
    ],
  });

  const preparado = await preparar();

  const resultado =
    await procesarComunicadoMasivo(
      preparado.comunicadoId
    );

  assert.equal(resultado.estado, "procesado");
  assert.equal(resultado.total_enviados_fcm, 1);
  assert.equal(resultado.total_fallidos, 1);
  assert.equal(resultado.total_inciertos, 1);

  verificarContadores(
    preparado.comunicadoId
  );
});

test("11 - No reenviar resultados inciertos", async () => {

  prepararEntorno(5);

  respuestaFCM = () => {
    throw new Error("Conexión interrumpida");
  };

  const preparado = await preparar();

  const primero =
    await procesarComunicadoMasivo(
      preparado.comunicadoId
    );

  assert.equal(primero.total_inciertos, 5);

  respuestaFCM = null;

  const segundo =
    await procesarComunicadoMasivo(
      preparado.comunicadoId
    );

  assert.equal(segundo.total_inciertos, 5);
  assert.equal(totalFCM(), 5);

  verificarContadores(
    preparado.comunicadoId
  );
});

test("12 - Recuperar preparación interrumpida", async () => {

  prepararEntorno();

  interrumpirPreparacion = true;

  await assert.rejects(
    preparar(),
    { code: "internal" }
  );

  const [ruta, comunicado] =
    [...documentos.entries()].find(
      ([path]) =>
        path.startsWith("comunicados/")
    );

  const id = ruta.split("/").pop();

  assert.equal(comunicado.estado, "interrumpido");
  assert.equal(comunicado.total_asignados, 200);
  assert.equal(totalFCM(), 0);

  // La recuperación conserva la selección original.

  documentos.set("Drivers/conductor-nuevo", {
    Verificacion_Status: "activado",
    "38_Esta_bloqueado": false,
    token: "token-nuevo",
  });

  await recuperarComunicadosMasivos();

  assert.equal(
    obtenerComunicado(id).estado,
    "procesado"
  );

  assert.deepEqual(
    lotesAlmacenados,
    [200, 200, 130]
  );

  assert.equal(totalFCM(), 530);

  verificarContadores(id);
});

test("13 - Preparaciones simultáneas sin duplicados", async () => {

  prepararEntorno();

  const resultados = await Promise.all([
    preparar(),
    preparar(),
  ]);

  assert.equal(
    resultados[0].comunicadoId,
    resultados[1].comunicadoId
  );

  assert.deepEqual(
    lotesAlmacenados,
    [200, 200, 130]
  );

  assert.equal(
    obtenerDestinatarios(
      resultados[0].comunicadoId
    ).length,
    530
  );
});

test("14 - Procesamientos simultáneos sin repetir FCM", async () => {

  prepararEntorno();

  const preparado = await preparar();

  await Promise.all([
    procesarComunicadoMasivo(
      preparado.comunicadoId
    ),
    procesarComunicadoMasivo(
      preparado.comunicadoId
    ),
  ]);

  assert.equal(totalFCM(), 530);

  assert.equal(
    obtenerComunicado(
      preparado.comunicadoId
    ).estado,
    "procesado"
  );

  verificarContadores(
    preparado.comunicadoId
  );
});

test("15 - Respetar reserva de procesamiento vigente", async () => {

  prepararEntorno(5);

  const preparado = await preparar();

  const comunicado = obtenerComunicado(
    preparado.comunicadoId
  );

  comunicado.estado = "procesando";
  comunicado.intento_activo = "intento-prueba";

  comunicado.reserva_hasta =
    Timestamp.fromMillis(
      Date.now() + 600000
    );

  const resultado =
    await recuperarComunicadosMasivos();

  assert.equal(resultado.ocupados, 1);
  assert.equal(totalFCM(), 0);
  assert.equal(comunicado.estado, "procesando");
});

test("16 - Recuperar reserva vencida sin repetir lote incierto", async () => {

  prepararEntorno(105);

  const preparado = await preparar();

  const id = preparado.comunicadoId;

  const comunicado = obtenerComunicado(id);

  comunicado.estado = "procesando";
  comunicado.intento_activo = "intento-vencido";

  comunicado.reserva_hasta =
    Timestamp.fromMillis(
      Date.now() - 1000
    );

  const destinatarios =
    obtenerDestinatarios(id);

  for (const destinatario of destinatarios.slice(0, 100)) {

    destinatario.estado_envio = "procesando";
    destinatario.intento_id = "intento-vencido";
  }

  await recuperarComunicadosMasivos();

  const final = obtenerComunicado(id);

  assert.equal(final.estado, "procesado");
  assert.equal(final.total_inciertos, 100);
  assert.equal(final.total_enviados_fcm, 5);
  assert.equal(totalFCM(), 5);

  verificarContadores(id);
});

test("17 - Recuperación no modifica comunicados individuales", async () => {

  prepararEntorno(5);

  documentos.set("comunicados/individual-prueba", {
    tipo_envio: "individual",
    estado: "pendiente",
    actualizado_en: Timestamp.now(),
  });

  const anterior = JSON.stringify(
    [...documentos.entries()]
  );

  await recuperarComunicadosMasivos();

  assert.equal(
    JSON.stringify([...documentos.entries()]),
    anterior
  );

  assert.equal(totalFCM(), 0);
});

test("18 - Ejecutar envío masivo desde función principal", async () => {

  prepararEntorno(5);

  const resultado = await enviarComunicado.run({
    auth: {
      uid: operador.uid,
    },

    data: {
      ...contenido,
      segmento: "general",
      operacion_id: operacionId,
    },
  });

  assert.equal(resultado.guardado, true);
  assert.equal(resultado.estado, "procesado");
  assert.equal(resultado.total_enviados_fcm, 5);

  verificarContadores(
    resultado.comunicadoId
  );
});

test("19 - Consultar comunicado masivo asignado", async () => {

  prepararEntorno(5);

  const preparado = await preparar();

  const resultado =
    await obtenerComunicadoConductor.run({
      auth: {
        uid: "conductor-0",
      },

      data: {
        comunicado_id:
          preparado.comunicadoId,
      },
    });

  assert.equal(
    resultado.titulo,
    contenido.titulo
  );

  assert.equal(resultado.leido, false);
});

test("20 - Impedir consulta masiva sin asignación", async () => {

  prepararEntorno(5);

  const preparado = await preparar();

  documentos.set("Drivers/otro-conductor", {
    Verificacion_Status: "activado",
    "38_Esta_bloqueado": false,
  });

  await assert.rejects(
    obtenerComunicadoConductor.run({
      auth: {
        uid: "otro-conductor",
      },

      data: {
        comunicado_id:
          preparado.comunicadoId,
      },
    }),
    { code: "not-found" }
  );
});

test("21 - Impedir consulta durante preparación incompleta", async () => {

  prepararEntorno();

  interrumpirPreparacion = true;

  await assert.rejects(
    preparar(),
    { code: "internal" }
  );

  const ruta = [...documentos.keys()].find(
    path => path.startsWith("comunicados/")
  );

  await assert.rejects(
    obtenerComunicadoConductor.run({
      auth: {
        uid: "conductor-0",
      },

      data: {
        comunicado_id:
          ruta.split("/").pop(),
      },
    }),
    { code: "not-found" }
  );
});
