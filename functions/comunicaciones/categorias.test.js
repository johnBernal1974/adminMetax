"use strict";

const test = require("node:test");
const assert = require("node:assert/strict");
const admin = require("firebase-admin");
const { Timestamp } = require("firebase-admin/firestore");

// ======================================================
// SIMULACIÓN DE FIRESTORE
// ======================================================

const documentos = new Map();
const ELIMINAR_CAMPO = Symbol("eliminar");

let consultasDrivers = 0;
let lecturasDrivers = 0;
let camposConsultados = [];

function proyectarCampos(datos, campos) {

  if (!datos || !campos) return datos;

  const resultado = {};

  for (const ruta of campos) {

    const partes = ruta.split(".");

    let valor = datos;

    for (const parte of partes) {
      valor = valor?.[parte];
    }

    if (valor === undefined) continue;

    let destino = resultado;

    for (let i = 0; i < partes.length - 1; i++) {

      destino[partes[i]] ??= {};
      destino = destino[partes[i]];
    }

    destino[partes[partes.length - 1]] = valor;
  }

  return resultado;
}

function obtenerDocumento(ref, campos) {

  return {
    id: ref.id,
    ref,
    exists: documentos.has(ref.path),

    data() {
      return proyectarCampos(
        documentos.get(ref.path),
        campos
      );
    },
  };
}

function crearReferencia(ruta) {

  return {
    path: ruta,
    id: ruta.split("/").pop(),

    get parent() {
      const partes = ruta.split("/");

      return {
        parent: partes.length > 2
          ? crearReferencia(partes.slice(0, -2).join("/"))
          : null,
      };
    },

    collection(nombre) {
      return crearConsulta(`${ruta}/${nombre}`);
    },

    doc(id) {
      return crearReferencia(`${ruta}/${id}`);
    },

    async get() {
      return obtenerDocumento(this);
    },
  };
}

function crearConsulta(
  coleccion,
  filtros = [],
  campos = null
) {

  return {

    doc(id) {
      return crearReferencia(`${coleccion}/${id}`);
    },

    where(campo, operador, valor) {

      assert.equal(operador, "==");

      return crearConsulta(
        coleccion,
        [...filtros, { campo, valor }],
        campos
      );
    },

    select(...seleccion) {

      return crearConsulta(
        coleccion,
        filtros,
        seleccion
      );
    },

    async get() {

      const docs = [];

      for (const [ruta, datos] of documentos) {

        if (!ruta.startsWith(`${coleccion}/`)) {
          continue;
        }

        if (ruta.split("/").length !== 2) {
          continue;
        }

        const cumple = filtros.every(filtro =>
          datos[filtro.campo] === filtro.valor
        );

        if (!cumple) continue;

        docs.push(
          obtenerDocumento(
            crearReferencia(ruta),
            campos
          )
        );
      }

      if (coleccion === "Drivers") {

        consultasDrivers++;
        lecturasDrivers += docs.length;
        camposConsultados = campos ?? [];
      }

      return {
        docs,
        size: docs.length,
        empty: docs.length === 0,
      };
    },
  };
}

const dbSimulada = {

  collection(nombre) {
    return crearConsulta(nombre);
  },

  async getAll(...argumentos) {

    let campos = null;

    const ultimo = argumentos[argumentos.length - 1];

    if (ultimo?.fieldMask) {
      campos = argumentos.pop().fieldMask;
    }

    for (const referencia of argumentos) {

      if (referencia.path.startsWith("Drivers/")) {
        lecturasDrivers++;
      }
    }

    camposConsultados = campos ?? [];

    return argumentos.map(ref =>
      obtenerDocumento(ref, campos)
    );
  },

  async runTransaction(callback) {

    const escrituras = [];

    const tx = {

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

    const resultado = await callback(tx);

    const copia = new Map(documentos);

    for (const escritura of escrituras) {

      const { tipo, ruta, datos } = escritura;

      if (tipo === "create") {

        assert.equal(copia.has(ruta), false);

        copia.set(ruta, { ...datos });

      } else {

        assert.equal(copia.has(ruta), true);

        const actualizado = {
          ...copia.get(ruta),
        };

        for (const [campo, valor] of Object.entries(datos)) {

          if (valor === ELIMINAR_CAMPO) {

            delete actualizado[campo];

          } else {

            actualizado[campo] = valor;
          }
        }

        copia.set(ruta, actualizado);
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

firestoreSimulado.Timestamp = Timestamp;

firestoreSimulado.FieldValue = {

  serverTimestamp() {
    return Timestamp.now();
  },

  delete() {
    return ELIMINAR_CAMPO;
  },
};

Object.defineProperty(admin, "firestore", {
  configurable: true,
  value: firestoreSimulado,
});

// Impedir cualquier envío accidental de notificaciones.
Object.defineProperty(admin, "messaging", {
  configurable: true,

  value() {
    throw new Error(
      "Las pruebas de categorías no deben utilizar FCM."
    );
  },
});

const {
  crearCategoriaComunicados,
  editarCategoriaComunicados,
  listarCategoriasComunicados,
  cambiarEstadoCategoriaComunicados,
  previsualizarDestinatariosComunicados,
  obtenerCategoriaGuardada,
  calcularDestinatariosCategoria,
} = require("./categorias");

// ======================================================
// DATOS Y FUNCIONES DE PRUEBA
// ======================================================

const COLECCION = "comunicados_categorias";

function prepararEntorno(
  rol = "Master",
  activo = true
) {

  documentos.clear();

  consultasDrivers = 0;
  lecturasDrivers = 0;
  camposConsultados = [];

  documentos.set("Operadores/operador-prueba", {
    activo,
    "20_Rol": rol,
    "01_Nombres": "Operador",
    "02_Apellidos": "Prueba",
  });

  documentos.set("Prices/suscripciones", {
    dias_anticipacion_renovacion: 5,
  });

  agregarConductor("a", {
    "32_Saldo_Recarga": 10000,
    "30_Numero_viajes": 20,
  });

  agregarConductor("b", {
    "32_Saldo_Recarga": 0,
    "30_Numero_viajes": 10,
    token: null,
  });

  agregarConductor("c", {
    "32_Saldo_Recarga": 50000,
    "38_Esta_bloqueado": true,
  });

  agregarConductor("d", {
    Verificacion_Status: "registrado",
    "32_Saldo_Recarga": 50000,
  });

  agregarConductor("e", {
    "32_Saldo_Recarga": 5000,
    "30_Numero_viajes": 2,
  });

  agregarConductor("f", {
    "38_Esta_bloqueado": undefined,
    "32_Saldo_Recarga": 50000,
  });
}

function agregarConductor(id, cambios = {}) {

  documentos.set(`Drivers/${id}`, {
    Verificacion_Status: "activado",
    "38_Esta_bloqueado": false,
    token: `token-prueba-${id}`,
    ...cambios,
  });
}

function solicitud(data = {}) {

  return {
    auth: {
      uid: "operador-prueba",
    },
    data,
  };
}

function condicion(campo, operador, valor) {
  return { campo, operador, valor };
}

function categoriaDinamica(cambios = {}) {

  return {
    nombre: "Categoría de prueba",
    tipo: "dinamica",
    modo_condiciones: "todas",
    condiciones: [
      condicion("saldo_recarga", "mayor", 0),
    ],
    operacionId: "12345678901234567890",
    ...cambios,
  };
}

function categoriaManual(ids = ["a", "b"]) {

  return {
    nombre: "Selección manual",
    tipo: "manual",
    conductores_ids: ids,
    operacionId: "12345678901234567890",
  };
}

function crear(datos = categoriaDinamica()) {

  return crearCategoriaComunicados.run(
    solicitud(datos)
  );
}

function listar() {

  return listarCategoriasComunicados.run(
    solicitud()
  );
}

function previsualizar(datos) {

  return previsualizarDestinatariosComunicados.run(
    solicitud(datos)
  );
}

function contarCategorias() {

  return [...documentos.keys()].filter(
    ruta => ruta.startsWith(`${COLECCION}/`)
  ).length;
}

async function evaluar(categoria) {

  return calcularDestinatariosCategoria({
    ...categoria,
    habilitada: true,
  });
}

function idsResultado(resultado) {

  return resultado.destinatarios
    .map(destinatario => destinatario.conductor_id)
    .sort();
}

// ======================================================
// PRUEBAS DE PERMISOS
// ======================================================

test("01 - Autenticación obligatoria", async () => {

  prepararEntorno();

  const funciones = [
    crearCategoriaComunicados,
    editarCategoriaComunicados,
    listarCategoriasComunicados,
    cambiarEstadoCategoriaComunicados,
    previsualizarDestinatariosComunicados,
  ];

  for (const funcion of funciones) {

    await assert.rejects(
      funcion.run({ data: {} }),
      { code: "unauthenticated" }
    );
  }

  assert.equal(contarCategorias(), 0);
});

test("02 - Rechazar operador inexistente", async () => {

  prepararEntorno();

  documentos.delete("Operadores/operador-prueba");

  await assert.rejects(
    crear(),
    { code: "permission-denied" }
  );
});

test("03 - Rechazar operador inactivo", async () => {

  prepararEntorno("Master", false);

  await assert.rejects(
    crear(),
    { code: "permission-denied" }
  );
});

test("04 - Master y operadorFull autorizados", async () => {

  for (const rol of ["Master", "operadorFull"]) {

    prepararEntorno(rol);

    const resultado = await crear();

    assert.equal(resultado.creado, true);
    assert.equal(contarCategorias(), 1);
  }
});

test("05 - Rechazar roles no autorizados", async () => {

  const funciones = [
    crearCategoriaComunicados,
    editarCategoriaComunicados,
    listarCategoriasComunicados,
    cambiarEstadoCategoriaComunicados,
    previsualizarDestinatariosComunicados,
  ];

  for (const rol of [
    "operador1",
    "operador2",
    "contador",
    "desconocido",
  ]) {

    prepararEntorno(rol);

    for (const funcion of funciones) {

      await assert.rejects(
        funcion.run(solicitud()),
        { code: "permission-denied" }
      );
    }

    assert.equal(contarCategorias(), 0);
  }
});

// ======================================================
// PRUEBAS DE VALIDACIÓN
// ======================================================

test("06 - Rechazar categorías incorrectas", async () => {

  prepararEntorno();

  const casos = [
    { nombre: "" },
    { nombre: " ".repeat(10) },
    { nombre: "A".repeat(101) },
    { tipo: "desconocido" },
    { modo_condiciones: "incorrecto" },
    { condiciones: [] },
    {
      condiciones: Array.from(
        { length: 21 },
        () => condicion("saldo_recarga", "mayor", 0)
      ),
    },
    { operacionId: "incorrecto" },
  ];

  for (const cambios of casos) {

    await assert.rejects(
      crear(categoriaDinamica(cambios)),
      { code: "invalid-argument" }
    );
  }

  assert.equal(contarCategorias(), 0);
});

test("07 - Rechazar filtros y operadores incorrectos", async () => {

  prepararEntorno();

  const casos = [
    condicion("campo_inventado", "igual", true),
    condicion("__proto__", "igual", true),
    condicion("saldo_recarga", "incorrecto", 0),
    condicion("saldo_recarga", "mayor", "100"),
    condicion("saldo_recarga", "igual", NaN),
    condicion("saldo_recarga", "igual", Infinity),
    condicion("numero_viajes", "igual", -1),
    condicion("numero_viajes", "igual", 1.5),
    condicion("conectado", "igual", "true"),
    condicion("vehiculo_asignado", "igual", 1),
    condicion("app_version", "igual", ""),
    condicion("estado_suscripcion", "igual", "otro"),
    condicion("fecha_registro", "antes", "2026-02-30"),
    condicion("fecha_registro", "antes", "11/12/2026"),
    condicion("fecha_registro", "entre", [
      "2026-12-20",
      "2026-12-01",
    ]),
  ];

  for (const filtro of casos) {

    await assert.rejects(
      crear(categoriaDinamica({
        condiciones: [filtro],
      })),
      { code: "invalid-argument" }
    );
  }
});

test("08 - Rechazar selección manual inválida", async () => {

  prepararEntorno();

  for (const ids of [
    [],
    ["../conductor"],
    [""],
    [123],
    [" a"],
    Array.from({ length: 2001 }, (_, i) => `id${i}`),
  ]) {

    await assert.rejects(
      crear(categoriaManual(ids)),
      { code: "invalid-argument" }
    );
  }
});

test("09 - Rechazar integrantes no elegibles", async () => {

  prepararEntorno();

  for (const id of ["c", "d", "f", "no-existe"]) {

    await assert.rejects(
      crear(categoriaManual([id])),
      { code: "failed-precondition" }
    );
  }

  assert.equal(contarCategorias(), 0);
});

// ======================================================
// PRUEBAS DE CREACIÓN Y DUPLICADOS
// ======================================================

test("10 - Crear categoría con auditoría", async () => {

  prepararEntorno();

  const resultado = await crear();

  assert.equal(resultado.creado, true);
  assert.equal(resultado.yaExistia, false);
  assert.match(resultado.categoriaId, /^[a-f0-9]{64}$/);

  const datos = documentos.get(
    `${COLECCION}/${resultado.categoriaId}`
  );

  assert.equal(datos.habilitada, true);
  assert.equal(datos.creado_por, "operador-prueba");
  assert.equal(datos.creado_por_nombre, "Operador Prueba");
  assert.ok(datos.creado_en instanceof Timestamp);
  assert.ok(datos.actualizado_en instanceof Timestamp);
  assert.match(datos.huella_creacion, /^[a-f0-9]{64}$/);
});

test("11 - Evitar categorías duplicadas", async () => {

  prepararEntorno();

  const primero = await crear();
  const segundo = await crear();

  assert.equal(segundo.yaExistia, true);
  assert.equal(primero.categoriaId, segundo.categoriaId);
  assert.equal(contarCategorias(), 1);
});

test("12 - Rechazar operación con datos diferentes", async () => {

  prepararEntorno();

  await crear();

  await assert.rejects(
    crear(categoriaDinamica({
      nombre: "Otro nombre",
    })),
    { code: "already-exists" }
  );

  assert.equal(contarCategorias(), 1);
});

test("13 - Permitir operaciones diferentes", async () => {

  prepararEntorno();

  const primero = await crear();

  const segundo = await crear(
    categoriaDinamica({
      operacionId: "09876543210987654321",
    })
  );

  assert.notEqual(primero.categoriaId, segundo.categoriaId);
  assert.equal(contarCategorias(), 2);
});

test("14 - Eliminar integrantes manuales duplicados", async () => {

  prepararEntorno();

  const resultado = await crear(
    categoriaManual(["a", "a", "b"])
  );

  const datos = documentos.get(
    `${COLECCION}/${resultado.categoriaId}`
  );

  assert.deepEqual(datos.conductores_ids, ["a", "b"]);
});

// ======================================================
// PRUEBAS DE EDICIÓN Y ESTADO
// ======================================================

test("15 - Editar conservando auditoría de creación", async () => {

  prepararEntorno();

  const { categoriaId } = await crear();

  const ruta = `${COLECCION}/${categoriaId}`;

  const anterior = documentos.get(ruta);

  await editarCategoriaComunicados.run(
    solicitud(categoriaDinamica({
      categoriaId,
      nombre: "Nombre actualizado",
    }))
  );

  const actual = documentos.get(ruta);

  assert.equal(actual.nombre, "Nombre actualizado");
  assert.equal(actual.creado_en, anterior.creado_en);
  assert.equal(actual.creado_por, anterior.creado_por);
  assert.equal(actual.huella_creacion, anterior.huella_creacion);

  const recuperacion = await crear();

  assert.equal(recuperacion.yaExistia, true);
  assert.equal(contarCategorias(), 1);
});

test("16 - Cambiar tipo sin conservar campos obsoletos", async () => {

  prepararEntorno();

  const { categoriaId } = await crear();

  const ruta = `${COLECCION}/${categoriaId}`;

  await editarCategoriaComunicados.run(
    solicitud({
      ...categoriaManual(),
      categoriaId,
    })
  );

  let datos = documentos.get(ruta);

  assert.equal(datos.tipo, "manual");
  assert.equal("condiciones" in datos, false);
  assert.equal("modo_condiciones" in datos, false);

  await editarCategoriaComunicados.run(
    solicitud(categoriaDinamica({ categoriaId }))
  );

  datos = documentos.get(ruta);

  assert.equal(datos.tipo, "dinamica");
  assert.equal("conductores_ids" in datos, false);
});

test("17 - Deshabilitar y habilitar categoría", async () => {

  prepararEntorno();

  const { categoriaId } = await crear();

  await cambiarEstadoCategoriaComunicados.run(
    solicitud({
      categoriaId,
      habilitada: false,
    })
  );

  await assert.rejects(
    obtenerCategoriaGuardada(categoriaId),
    { code: "failed-precondition" }
  );

  const listado = await listar();

  assert.equal(listado.categorias[0].habilitada, false);

  await cambiarEstadoCategoriaComunicados.run(
    solicitud({
      categoriaId,
      habilitada: true,
    })
  );

  const categoria = await obtenerCategoriaGuardada(categoriaId);

  assert.equal(categoria.habilitada, true);
  assert.equal(contarCategorias(), 1);
});

test("18 - Rechazar identificadores y estados inválidos", async () => {

  prepararEntorno();

  await assert.rejects(
    obtenerCategoriaGuardada("incorrecto"),
    { code: "invalid-argument" }
  );

  await assert.rejects(
    obtenerCategoriaGuardada("a".repeat(64)),
    { code: "not-found" }
  );

  const { categoriaId } = await crear();

  await assert.rejects(
    cambiarEstadoCategoriaComunicados.run(
      solicitud({
        categoriaId,
        habilitada: "false",
      })
    ),
    { code: "invalid-argument" }
  );
});

// ======================================================
// PRUEBAS DE LISTADO
// ======================================================

test("19 - Listar categorías ordenadas", async () => {

  prepararEntorno();

  await crear(categoriaDinamica({
    nombre: "Zeta",
  }));

  await crear(categoriaDinamica({
    nombre: "Alfa",
    operacionId: "09876543210987654321",
  }));

  const resultado = await listar();

  assert.equal(resultado.total, 2);

  assert.deepEqual(
    resultado.categorias.map(categoria => categoria.nombre),
    ["Alfa", "Zeta"]
  );
});

test("20 - Una categoría inválida no afecta a las demás", async () => {

  prepararEntorno();

  await crear();

  documentos.set(`${COLECCION}/${"a".repeat(64)}`, {
    nombre: "",
    tipo: "incorrecto",
  });

  const resultado = await listar();

  assert.equal(resultado.total, 1);
  assert.equal(resultado.total_invalidas, 1);
  assert.equal(contarCategorias(), 2);
});

// ======================================================
// PRUEBAS DEL MOTOR DE DESTINATARIOS
// ======================================================

test("21 - General excluye bloqueados y no activados", async () => {

  prepararEntorno();

  const resultado = await calcularDestinatariosCategoria({
    tipo: "general",
  });

  assert.deepEqual(idsResultado(resultado), ["a", "b", "e"]);

  assert.equal(resultado.resumen.total_destinatarios, 3);
  assert.equal(resultado.resumen.total_con_token, 2);
  assert.equal(resultado.resumen.total_sin_token, 1);
  assert.equal(resultado.resumen.excluidos_no_elegibles, 2);
});

test("22 - Categoría dinámica con todas las condiciones", async () => {

  prepararEntorno();

  const resultado = await evaluar(
    categoriaDinamica({
      condiciones: [
        condicion("saldo_recarga", "mayor", 0),
        condicion("numero_viajes", "mayor_igual", 10),
      ],
    })
  );

  assert.deepEqual(idsResultado(resultado), ["a"]);
});

test("23 - Categoría dinámica con alguna condición", async () => {

  prepararEntorno();

  const resultado = await evaluar(
    categoriaDinamica({
      modo_condiciones: "alguna",
      condiciones: [
        condicion("saldo_recarga", "mayor", 0),
        condicion("numero_viajes", "mayor_igual", 10),
      ],
    })
  );

  assert.deepEqual(idsResultado(resultado), ["a", "b", "e"]);
});

test("24 - Categoría manual consulta solo seleccionados", async () => {

  prepararEntorno();

  const resultado = await evaluar(
    categoriaManual(["a", "b"])
  );

  assert.deepEqual(idsResultado(resultado), ["a", "b"]);
  assert.equal(consultasDrivers, 0);
  assert.equal(lecturasDrivers, 2);
  assert.equal(resultado.resumen.total_consultados, 2);
});

test("25 - Excluir integrantes manuales que dejaron de ser elegibles", async () => {

  prepararEntorno();

  const { categoriaId } = await crear(
    categoriaManual(["a", "b", "e"])
  );

  documentos.get("Drivers/a")["38_Esta_bloqueado"] = true;

  documentos.delete("Drivers/b");

  const categoria = await obtenerCategoriaGuardada(categoriaId);

  const resultado = await calcularDestinatariosCategoria(categoria);

  assert.deepEqual(idsResultado(resultado), ["e"]);
  assert.equal(resultado.resumen.excluidos_no_elegibles, 2);
});

test("26 - Consultar únicamente los campos necesarios", async () => {

  prepararEntorno();

  await evaluar(categoriaDinamica());

  assert.equal(consultasDrivers, 1);

  assert.deepEqual(
    camposConsultados.sort(),
    [
      "Verificacion_Status",
      "38_Esta_bloqueado",
      "token",
      "32_Saldo_Recarga",
    ].sort()
  );
});

test("27 - No interpretar campos ausentes como cero", async () => {

  prepararEntorno();

  agregarConductor("sin-saldo");

  const resultado = await evaluar(
    categoriaDinamica({
      condiciones: [
        condicion("saldo_recarga", "igual", 0),
      ],
    })
  );

  assert.deepEqual(idsResultado(resultado), ["b"]);
});

test("28 - Evaluar booleanos y campos de texto", async () => {

  prepararEntorno();

  agregarConductor("a", {
    "39_Esta_conectado": true,
    app_version: "1.11.0",
  });

  agregarConductor("b", {
    "39_Esta_conectado": false,
    app_version: "1.11.0",
  });

  const resultado = await evaluar(
    categoriaDinamica({
      condiciones: [
        condicion("conectado", "igual", true),
        condicion("app_version", "igual", "1.11.0"),
      ],
    })
  );

  assert.deepEqual(idsResultado(resultado), ["a"]);
});

test("29 - Evaluar vehículo asignado", async () => {

  prepararEntorno();

  documentos.get("Drivers/a").vehiculoActivoId = "PLACA-PRUEBA";

  const resultado = await evaluar(
    categoriaDinamica({
      condiciones: [
        condicion("vehiculo_asignado", "igual", true),
      ],
    })
  );

  assert.deepEqual(idsResultado(resultado), ["a"]);
});

// ======================================================
// PRUEBAS DE FECHAS Y SUSCRIPCIONES
// ======================================================

test("30 - Comparar fechas según calendario colombiano", async () => {

  prepararEntorno();

  documentos.get("Drivers/a").lastSeen =
    Timestamp.fromDate(
      new Date("2026-12-11T04:59:59Z")
    );

  documentos.get("Drivers/b").lastSeen =
    Timestamp.fromDate(
      new Date("2026-12-11T05:00:00Z")
    );

  const resultado = await evaluar(
    categoriaDinamica({
      condiciones: [
        condicion("ultima_actividad", "entre", [
          "2026-12-10",
          "2026-12-10",
        ]),
      ],
    })
  );

  assert.deepEqual(idsResultado(resultado), ["a"]);
});

test("31 - Diferenciar suscripciones vigentes y vencidas", async () => {

  prepararEntorno();

  const ahora = Date.now();

  documentos.get("Drivers/a").suscripcion = {
    vigente_hasta: Timestamp.fromMillis(
      ahora + 10 * 86400000
    ),
  };

  documentos.get("Drivers/b").suscripcion = {
    vigente_hasta: Timestamp.fromMillis(
      ahora - 86400000
    ),
  };

  for (const [estado, esperado] of [
    ["vigente", ["a"]],
    ["vencida", ["b"]],
    ["sin_suscripcion", ["e"]],
    ["sin_vigencia", ["b", "e"]],
  ]) {

    const resultado = await evaluar(
      categoriaDinamica({
        condiciones: [
          condicion("estado_suscripcion", "igual", estado),
        ],
      })
    );

    assert.deepEqual(idsResultado(resultado), esperado);
  }
});

test("32 - Detectar suscripción próxima a vencer", async () => {

  prepararEntorno();

  documentos.get("Drivers/a").suscripcion = {
    vigente_hasta: Timestamp.fromMillis(
      Date.now() + 3 * 86400000
    ),
  };

  documentos.get("Drivers/b").suscripcion = {
    vigente_hasta: Timestamp.fromMillis(
      Date.now() + 10 * 86400000
    ),
  };

  const resultado = await evaluar(
    categoriaDinamica({
      condiciones: [
        condicion("estado_suscripcion", "igual", "proxima"),
      ],
    })
  );

  assert.deepEqual(idsResultado(resultado), ["a"]);
});

test("33 - Rechazar configuración de renovación incorrecta", async () => {

  prepararEntorno();

  documentos.set("Prices/suscripciones", {
    dias_anticipacion_renovacion: -1,
  });

  await assert.rejects(
    evaluar(categoriaDinamica({
      condiciones: [
        condicion("estado_suscripcion", "igual", "proxima"),
      ],
    })),
    { code: "failed-precondition" }
  );
});

test("34 - No interpretar fecha inválida como suscripción vencida", async () => {

  prepararEntorno();

  documentos.get("Drivers/a").suscripcion = {
    vigente_hasta: "fecha-invalida",
  };

  const resultado = await evaluar(
    categoriaDinamica({
      condiciones: [
        condicion("estado_suscripcion", "igual", "sin_vigencia"),
      ],
    })
  );

  assert.deepEqual(idsResultado(resultado), ["b", "e"]);
});

// ======================================================
// PRUEBAS DE VISTA PREVIA
// ======================================================

test("35 - Vista previa general sin exponer tokens", async () => {

  prepararEntorno();

  const resultado = await previsualizar({
    tipo: "general",
  });

  assert.equal(resultado.total_destinatarios, 3);
  assert.equal(resultado.total_con_token, 2);
  assert.equal(resultado.total_sin_token, 1);

  assert.equal("destinatarios" in resultado, false);
  assert.equal("token" in resultado, false);

  assert.equal(
    JSON.stringify(resultado).includes("token-prueba-"),
    false
  );
});

test("36 - Vista previa personalizada sin escrituras", async () => {

  prepararEntorno();

  const anterior = JSON.stringify([...documentos.entries()]);

  const resultado = await previsualizar({
    tipo: "personalizada",
    categoria: categoriaDinamica(),
  });

  assert.equal(resultado.total_destinatarios, 2);

  assert.equal(
    JSON.stringify([...documentos.entries()]),
    anterior
  );

  assert.equal(contarCategorias(), 0);
});

test("37 - Vista previa de categoría guardada", async () => {

  prepararEntorno();

  const { categoriaId } = await crear();

  const resultado = await previsualizar({
    tipo: "guardada",
    categoriaId,
  });

  assert.equal(resultado.total_destinatarios, 2);
});

test("38 - Rechazar vista previa de categoría deshabilitada", async () => {

  prepararEntorno();

  const { categoriaId } = await crear();

  await cambiarEstadoCategoriaComunicados.run(
    solicitud({
      categoriaId,
      habilitada: false,
    })
  );

  await assert.rejects(
    previsualizar({
      tipo: "guardada",
      categoriaId,
    }),
    { code: "failed-precondition" }
  );
});

test("39 - Rechazar tipos de vista previa incorrectos", async () => {

  prepararEntorno();

  await assert.rejects(
    previsualizar({
      tipo: "incorrecto",
    }),
    { code: "invalid-argument" }
  );
});

test("40 - Recalcular destinatarios con información actual", async () => {

  prepararEntorno();

  const { categoriaId } = await crear();

  const primero = await previsualizar({
    tipo: "guardada",
    categoriaId,
  });

  documentos.get("Drivers/a")["38_Esta_bloqueado"] = true;

  const segundo = await previsualizar({
    tipo: "guardada",
    categoriaId,
  });

  assert.equal(primero.total_destinatarios, 2);
  assert.equal(segundo.total_destinatarios, 1);
});

test("41 - No clasificar una suscripcion malformada como inexistente o vencida", async () => {

  prepararEntorno();

  documentos.get("Drivers/a").suscripcion =
    "estructura-invalida";

  for (const estado of [
    "sin_suscripcion",
    "sin_vigencia",
    "vencida",
    "vigente",
  ]) {

    const resultado = await evaluar(
      categoriaDinamica({
        condiciones: [
          condicion("estado_suscripcion", "igual", estado),
        ],
      })
    );

    assert.equal(
      resultado.destinatarios.some(
        (destinatario) => destinatario.conductor_id === "a"
      ),
      false,
      `Una suscripcion malformada no debe coincidir con ${estado}`
    );
  }
});

test("42 - VIP incluye modelos desde 2020", async () => {

  prepararEntorno();

  for (const [id, modelo] of [
    ["a", "2019"],
    ["b", "2020"],
    ["e", "2026"],
    ["c", "2026"],
    ["d", "2026"],
    ["f", "2026"],
  ]) {
    documentos.get(`Drivers/${id}`).vehiculoActivoId = "ACTIVO";

    documentos.set(`Drivers/${id}/vehiculos/ACTIVO`, {
      "17_Modelo": modelo,
    });
  }

  const resultado = await evaluar(categoriaDinamica({
    condiciones: [
      condicion("modelo_vehiculo_activo", "mayor_igual", 2020),
    ],
  }));

  assert.deepEqual(idsResultado(resultado), ["b", "e"]);
  assert.equal(resultado.resumen.total_destinatarios, 2);
  assert.equal(resultado.resumen.total_sin_token, 1);

  // Cinco conductores activados y tres vehículos elegibles.
  assert.equal(lecturasDrivers, 8);
  assert.deepEqual(camposConsultados, ["17_Modelo"]);
});

test("43 - VIP excluye vehículos inexistentes y modelos inválidos", async () => {

  prepararEntorno();

  documentos.get("Drivers/a").vehiculoActivoId = "INEXISTENTE";
  documentos.get("Drivers/b").vehiculoActivoId = "INVALIDO";
  documentos.get("Drivers/e").vehiculoActivoId = "SIN-MODELO";

  documentos.set("Drivers/b/vehiculos/INVALIDO", {
    "17_Modelo": "2026abc",
  });

  documentos.set("Drivers/e/vehiculos/SIN-MODELO", {});

  agregarConductor("sin-vehiculo");

  agregarConductor("ruta-invalida", {
    vehiculoActivoId: "../vehiculo",
  });

  const resultado = await evaluar(categoriaDinamica({
    condiciones: [
      condicion("modelo_vehiculo_activo", "mayor_igual", 2020),
    ],
  }));

  assert.deepEqual(idsResultado(resultado), []);
});

test("44 - VIP evalúa exclusivamente el vehículo activo", async () => {

  prepararEntorno();

  documentos.get("Drivers/a").vehiculoActivoId = "ANTIGUO";

  documentos.set("Drivers/a/vehiculos/ANTIGUO", {
    "17_Modelo": "2019",
  });

  documentos.set("Drivers/a/vehiculos/NUEVO", {
    "17_Modelo": "2026",
  });

  const { categoriaId } = await crear(categoriaDinamica({
    nombre: "Meta X VIP",
    condiciones: [
      condicion("modelo_vehiculo_activo", "mayor_igual", 2020),
    ],
  }));

  const primero = await previsualizar({
    tipo: "guardada",
    categoriaId,
  });

  assert.equal(primero.total_destinatarios, 0);

  documentos.get("Drivers/a").vehiculoActivoId = "NUEVO";

  const segundo = await previsualizar({
    tipo: "guardada",
    categoriaId,
  });

  assert.equal(segundo.total_destinatarios, 1);

  const categoria = await obtenerCategoriaGuardada(categoriaId);
  const resultado = await calcularDestinatariosCategoria(categoria);

  assert.deepEqual(idsResultado(resultado), ["a"]);
});

test("45 - Categorías anteriores no consultan vehículos", async () => {

  prepararEntorno();

  documentos.get("Drivers/a").vehiculoActivoId = "ACTIVO";

  documentos.set("Drivers/a/vehiculos/ACTIVO", {
    "17_Modelo": "2026",
  });

  const resultado = await evaluar(categoriaDinamica());

  assert.deepEqual(idsResultado(resultado), ["a", "e"]);
  assert.equal(consultasDrivers, 1);
  assert.equal(lecturasDrivers, 5);
  assert.equal(camposConsultados.includes("vehiculoActivoId"), false);
});

test("46 - VIP rechaza condiciones inválidas", async () => {

  prepararEntorno();

  for (const filtro of [
    condicion("modelo_vehiculo_activo", "mayor_igual", "2020"),
    condicion("modelo_vehiculo_activo", "mayor_igual", 2020.5),
    condicion("modelo_vehiculo_activo", "mayor_igual", -2020),
    condicion("modelo_vehiculo_activo", "entre", 2020),
  ]) {

    await assert.rejects(
      crear(categoriaDinamica({
        condiciones: [filtro],
      })),
      { code: "invalid-argument" }
    );
  }
});