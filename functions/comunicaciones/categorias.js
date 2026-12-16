"use strict";

const admin = require("firebase-admin");
const { onCall, HttpsError } = require("firebase-functions/v2/https");

// ============================================================
// COMUNICACIONES - GESTIÓN DE CATEGORÍAS
// ============================================================

const COLECCION_CATEGORIAS = "comunicados_categorias";

const ROLES_GESTION_CATEGORIAS = new Set([
  "Master",
  "operadorFull",
]);

const OPERADORES_NUMERICOS = Object.freeze([
  "igual",
  "mayor",
  "menor",
  "mayor_igual",
  "menor_igual",
]);

const OPERADORES_FECHA = Object.freeze([
  "antes",
  "despues",
  "entre",
]);

// ============================================================
// CATÁLOGO DE FILTROS AUTORIZADOS
// ============================================================

const FILTROS_AUTORIZADOS = Object.freeze({

  estado_suscripcion: {
    tipo: "estado_suscripcion",
    operadores: ["igual"],
    valores: [
      "sin_suscripcion",
      "vencida",
      "proxima",
      "vigente",
      "sin_vigencia",
    ],
  },

  tipo_suscripcion: {
    campo: "suscripcion.tipo_vigencia",
    tipo: "texto",
    operadores: ["igual"],
  },

  saldo_recarga: {
    campo: "32_Saldo_Recarga",
    tipo: "numero",
    operadores: OPERADORES_NUMERICOS,
  },

  numero_viajes: {
    campo: "30_Numero_viajes",
    tipo: "entero",
    operadores: OPERADORES_NUMERICOS,
  },

  fecha_registro: {
    campo: "10_Fecha_Registro_Timestamp",
    tipo: "fecha",
    operadores: OPERADORES_FECHA,
  },

  calificacion: {
    campo: "31_Calificacion",
    tipo: "numero",
    operadores: OPERADORES_NUMERICOS,
  },

  conectado: {
    campo: "39_Esta_conectado",
    tipo: "booleano",
    operadores: ["igual"],
  },

  ultima_actividad: {
    campo: "lastSeen",
    tipo: "fecha",
    operadores: OPERADORES_FECHA,
  },

  app_version: {
    campo: "app_version",
    tipo: "texto",
    operadores: ["igual"],
  },

  app_build_number: {
    campo: "app_build_number",
    tipo: "entero",
    operadores: OPERADORES_NUMERICOS,
  },

  numero_cancelaciones: {
    campo: "40_Numero_Cancelaciones",
    tipo: "entero",
    operadores: OPERADORES_NUMERICOS,
  },

  elite: {
    campo: "is_elite",
    tipo: "booleano",
    operadores: ["igual"],
  },

  escuadron: {
    campo: "escuadron_id",
    tipo: "entero",
    operadores: ["igual"],
  },

  capitan: {
    campo: "es_capitan",
    tipo: "booleano",
    operadores: ["igual"],
  },

  promocion_utilizada: {
    campo: "suscripcion.promocion_utilizada",
    tipo: "booleano",
    operadores: ["igual"],
  },

  prueba_utilizada: {
    campo: "suscripcion.prueba_utilizada",
    tipo: "booleano",
    operadores: ["igual"],
  },

  modelo_vehiculo_activo: {
    campo: "vehiculoActivoId",
    tipo: "entero",
    operadores: OPERADORES_NUMERICOS,
  },

  vehiculo_asignado: {
    campo: "vehiculoActivoId",
    tipo: "existencia",
    operadores: ["igual"],
  },

});

// ============================================================
// VALIDACIÓN DE PERMISOS
// ============================================================

async function verificarPermisoCategorias(request) {

  if (!request.auth || !request.auth.uid) {
    throw new HttpsError(
      "unauthenticated",
      "Debes iniciar sesión."
    );
  }

  const operadorId = request.auth.uid;

  const operadorSnap = await admin.firestore()
    .collection("Operadores")
    .doc(operadorId)
    .get();

  if (!operadorSnap.exists) {
    throw new HttpsError(
      "permission-denied",
      "Operador no autorizado."
    );
  }

  const operador = operadorSnap.data();

  if (
    operador.activo !== true ||
    !ROLES_GESTION_CATEGORIAS.has(operador["20_Rol"])
  ) {
    console.warn(
      "[CATEGORIAS][PERMISOS] Acceso denegado"
    );

    throw new HttpsError(
      "permission-denied",
      "No tienes permiso para gestionar categorías."
    );
  }

  const nombre = [
    operador["01_Nombres"],
    operador["02_Apellidos"],
  ]
    .filter(valor => typeof valor === "string")
    .join(" ")
    .trim();

  console.log(
    "[CATEGORIAS][PERMISOS] Operador autorizado",
    { rol: operador["20_Rol"] }
  );

  return {
    uid: operadorId,
    nombre,
    rol: operador["20_Rol"],
  };
}

// ============================================================
// ELEGIBILIDAD OBLIGATORIA DE DESTINATARIOS
// ============================================================

function conductorElegibleParaEnvioMasivo(conductor) {

  if (!conductor || typeof conductor !== "object") {
    return false;
  }

  return (
    conductor.Verificacion_Status === "activado" &&
    conductor["38_Esta_bloqueado"] === false
  );
}

// ============================================================
// VALIDACIÓN DE FECHAS
// ============================================================

function validarFechaCategoria(valor) {

  if (
    typeof valor !== "string" ||
    !/^\d{4}-\d{2}-\d{2}$/.test(valor)
  ) {
    throw new HttpsError(
      "invalid-argument",
      "La fecha debe tener formato AAAA-MM-DD."
    );
  }

  const fecha = new Date(`${valor}T00:00:00.000Z`);

  if (
    !Number.isFinite(fecha.getTime()) ||
    fecha.toISOString().slice(0, 10) !== valor
  ) {
    throw new HttpsError(
      "invalid-argument",
      "La fecha ingresada no es válida."
    );
  }

  return valor;
}

// ============================================================
// VALIDACIÓN DE CONDICIONES PERSONALIZADAS
// ============================================================

function validarCondicionCategoria(condicion) {

  if (
    !condicion ||
    typeof condicion !== "object" ||
    Array.isArray(condicion)
  ) {
    throw new HttpsError(
      "invalid-argument",
      "La condición no es válida."
    );
  }

  const { campo, operador, valor } = condicion;

  if (
    typeof campo !== "string" ||
    !Object.prototype.hasOwnProperty.call(
      FILTROS_AUTORIZADOS,
      campo
    )
  ) {
    throw new HttpsError(
      "invalid-argument",
      "El filtro seleccionado no está autorizado."
    );
  }

  const filtro = FILTROS_AUTORIZADOS[campo];

  if (!filtro.operadores.includes(operador)) {
    throw new HttpsError(
      "invalid-argument",
      `Operador no permitido para ${campo}.`
    );
  }

  let valorValidado;

  switch (filtro.tipo) {

    case "estado_suscripcion":

      if (!filtro.valores.includes(valor)) {
        throw new HttpsError(
          "invalid-argument",
          "Estado de suscripción no válido."
        );
      }

      valorValidado = valor;
      break;

    case "numero":

      if (
        typeof valor !== "number" ||
        !Number.isFinite(valor)
      ) {
        throw new HttpsError(
          "invalid-argument",
          `El filtro ${campo} requiere un número válido.`
        );
      }

      valorValidado = valor;
      break;

    case "entero":

      if (
        !Number.isSafeInteger(valor) ||
        valor < 0
      ) {
        throw new HttpsError(
          "invalid-argument",
          `El filtro ${campo} requiere un entero no negativo.`
        );
      }

      valorValidado = valor;
      break;

    case "booleano":
    case "existencia":

      if (typeof valor !== "boolean") {
        throw new HttpsError(
          "invalid-argument",
          `El filtro ${campo} requiere verdadero o falso.`
        );
      }

      valorValidado = valor;
      break;

    case "texto":

      if (
        typeof valor !== "string" ||
        !valor.trim() ||
        valor.trim().length > 100
      ) {
        throw new HttpsError(
          "invalid-argument",
          `El filtro ${campo} requiere un texto válido.`
        );
      }

      valorValidado = valor.trim();
      break;

    case "fecha":

      if (operador === "entre") {

        if (
          !Array.isArray(valor) ||
          valor.length !== 2
        ) {
          throw new HttpsError(
            "invalid-argument",
            "Debes indicar dos fechas."
          );
        }

        const desde = validarFechaCategoria(valor[0]);
        const hasta = validarFechaCategoria(valor[1]);

        if (desde > hasta) {
          throw new HttpsError(
            "invalid-argument",
            "La fecha inicial no puede superar la final."
          );
        }

        valorValidado = [desde, hasta];

      } else {

        valorValidado = validarFechaCategoria(valor);

      }

      break;

    default:

      throw new HttpsError(
        "invalid-argument",
        "Tipo de filtro no autorizado."
      );
  }

  return {
    campo,
    operador,
    valor: valorValidado,
  };
}

// ============================================================
// VALIDACIÓN DE CONDUCTORES SELECCIONADOS MANUALMENTE
// ============================================================

function validarConductoresCategoria(conductoresIds) {

  if (
    !Array.isArray(conductoresIds) ||
    conductoresIds.length === 0 ||
    conductoresIds.length > 2000
  ) {
    throw new HttpsError(
      "invalid-argument",
      "Debes seleccionar entre 1 y 2000 conductores."
    );
  }

  const ids = conductoresIds.map(id => {

    if (
      typeof id !== "string" ||
      !id.trim() ||
      id.length > 128 ||
      id !== id.trim() ||
      id.includes("/") ||
      id === "." ||
      id === ".."
    ) {
      throw new HttpsError(
        "invalid-argument",
        "Identificador de conductor no válido."
      );
    }

    return id;
  });

  // Evitar conductores duplicados.
  return [...new Set(ids)];
}

// ============================================================
// VALIDACIÓN COMPLETA DE UNA CATEGORÍA
// ============================================================

function validarCategoria(datos) {

  if (
    !datos ||
    typeof datos !== "object" ||
    Array.isArray(datos)
  ) {
    throw new HttpsError(
      "invalid-argument",
      "Los datos de la categoría no son válidos."
    );
  }

  if (
    typeof datos.nombre !== "string" ||
    !datos.nombre.trim() ||
    datos.nombre.trim().length > 100
  ) {
    throw new HttpsError(
      "invalid-argument",
      "El nombre debe contener entre 1 y 100 caracteres."
    );
  }

  if (
    datos.tipo !== "dinamica" &&
    datos.tipo !== "manual"
  ) {
    throw new HttpsError(
      "invalid-argument",
      "Tipo de categoría no válido."
    );
  }

  const categoria = {
    nombre: datos.nombre.trim(),
    tipo: datos.tipo,
  };

  if (datos.tipo === "dinamica") {

    if (
      datos.modo_condiciones !== "todas" &&
      datos.modo_condiciones !== "alguna"
    ) {
      throw new HttpsError(
        "invalid-argument",
        "Modo de condiciones no válido."
      );
    }

    if (
      !Array.isArray(datos.condiciones) ||
      datos.condiciones.length === 0 ||
      datos.condiciones.length > 20
    ) {
      throw new HttpsError(
        "invalid-argument",
        "Debes configurar entre 1 y 20 condiciones."
      );
    }

    categoria.modo_condiciones =
      datos.modo_condiciones;

    categoria.condiciones =
      datos.condiciones.map(validarCondicionCategoria);

  } else {

    categoria.conductores_ids =
      validarConductoresCategoria(
        datos.conductores_ids
      );
  }

  console.log(
    "[CATEGORIAS][VALIDACION] Categoría válida",
    {
      tipo: categoria.tipo,
      condiciones: categoria.condiciones?.length ?? 0,
      conductores: categoria.conductores_ids?.length ?? 0,
    }
  );

  return categoria;
}

// ============================================================
// MOTOR DE EVALUACIÓN DE CATEGORÍAS
// ============================================================

const DIA_MS = 86400000;
const COLOMBIA_MS = 5 * 3600000;

// Obtener un campo, incluyendo campos anidados.
function obtenerCampoConductor(conductor, ruta) {

  return ruta.split(".").reduce((actual, campo) => {

    if (
      actual === null ||
      typeof actual !== "object" ||
      !Object.prototype.hasOwnProperty.call(actual, campo)
    ) {
      return undefined;
    }

    return actual[campo];

  }, conductor);
}

// ============================================================
// CONVERSIÓN SEGURA DE TIMESTAMP
// ============================================================

function obtenerFechaTimestamp(valor) {

  if (!(valor instanceof admin.firestore.Timestamp)) {
    return null;
  }

  const fecha = valor.toDate();

  return Number.isFinite(fecha.getTime())
    ? fecha
    : null;
}

// ============================================================
// DÍAS CALENDARIO DE COLOMBIA
// ============================================================

function diaColombiaCategoria(fecha) {

  return Math.floor(
    (fecha.getTime() - COLOMBIA_MS) / DIA_MS
  );
}

function diaDesdeTextoCategoria(valor) {

  const fecha = new Date(`${valor}T00:00:00.000Z`);

  return Math.floor(fecha.getTime() / DIA_MS);
}

// ============================================================
// COMPARACIÓN DE NÚMEROS
// ============================================================

function compararNumeroCategoria(actual, operador, esperado) {

  if (
    typeof actual !== "number" ||
    !Number.isFinite(actual)
  ) {
    return false;
  }

  switch (operador) {

    case "igual":
      return actual === esperado;

    case "mayor":
      return actual > esperado;

    case "menor":
      return actual < esperado;

    case "mayor_igual":
      return actual >= esperado;

    case "menor_igual":
      return actual <= esperado;

    default:
      return false;
  }
}

// ============================================================
// COMPARACIÓN DE FECHAS
// ============================================================

function compararFechaCategoria(actual, operador, esperado) {

  const fecha = obtenerFechaTimestamp(actual);

  if (!fecha) {
    return false;
  }

  const diaActual = diaColombiaCategoria(fecha);

  switch (operador) {

    case "antes":
      return diaActual < diaDesdeTextoCategoria(esperado);

    case "despues":
      return diaActual > diaDesdeTextoCategoria(esperado);

    case "entre":

      return (
        diaActual >= diaDesdeTextoCategoria(esperado[0]) &&
        diaActual <= diaDesdeTextoCategoria(esperado[1])
      );

    default:
      return false;
  }
}

// ============================================================
// EVALUACIÓN DEL ESTADO DE SUSCRIPCIÓN
// ============================================================

function cumpleEstadoSuscripcion(
  conductor,
  estadoEsperado,
  contexto
) {

  const suscripcion = conductor.suscripcion;

  if (
    suscripcion != null &&
    (
      typeof suscripcion !== "object" ||
      Array.isArray(suscripcion) ||
      (
        Object.getPrototypeOf(suscripcion) !== Object.prototype &&
        Object.getPrototypeOf(suscripcion) !== null
      )
    )
  ) {
    return false;
  }

  const vencimiento = suscripcion?.vigente_hasta;

  // El conductor no tiene una vigencia registrada.
  if (vencimiento == null) {

    return (
      estadoEsperado === "sin_suscripcion" ||
      estadoEsperado === "sin_vigencia"
    );
  }

  const hasta = obtenerFechaTimestamp(vencimiento);

  // Una fecha inválida no equivale a una suscripción inexistente.
  if (!hasta) {
    return false;
  }

  const ahora = contexto.ahora;

  const vigente = hasta.getTime() > ahora.getTime();

  switch (estadoEsperado) {

    case "sin_suscripcion":
      return false;

    case "vencida":
    case "sin_vigencia":
      return !vigente;

    case "vigente":
      return vigente;

    case "proxima": {

      if (!vigente) {
        return false;
      }

      const anticipacion =
        contexto.diasAnticipacionRenovacion;

      if (
        !Number.isSafeInteger(anticipacion) ||
        anticipacion < 0
      ) {
        throw new HttpsError(
          "failed-precondition",
          "La configuración de renovación no es válida."
        );
      }

      const diasRestantes =
        diaColombiaCategoria(hasta) -
        diaColombiaCategoria(ahora);

      return diasRestantes <= anticipacion;
    }

    default:
      return false;
  }
}

// ============================================================
// EVALUACIÓN DE UNA CONDICIÓN
// ============================================================

function cumpleCondicionCategoria(
  conductor,
  condicion,
  contexto
) {

  const { campo, operador, valor } = condicion;

  if (
    !Object.prototype.hasOwnProperty.call(
      FILTROS_AUTORIZADOS,
      campo
    )
  ) {
    return false;
  }

  const filtro = FILTROS_AUTORIZADOS[campo];

  if (!filtro.operadores.includes(operador)) {
    return false;
  }

  if (filtro.tipo === "estado_suscripcion") {

    return cumpleEstadoSuscripcion(
      conductor,
      valor,
      contexto
    );
  }

  if (campo === "modelo_vehiculo_activo") {
    return compararNumeroCategoria(
      contexto.modeloVehiculoActivo,
      operador,
      valor
    );
  }

  const actual = obtenerCampoConductor(
    conductor,
    filtro.campo
  );

  switch (filtro.tipo) {

    case "numero":

      return compararNumeroCategoria(
        actual,
        operador,
        valor
      );

    case "entero":

      if (!Number.isSafeInteger(actual)) {
        return false;
      }

      return compararNumeroCategoria(
        actual,
        operador,
        valor
      );

    case "booleano":

      return (
        typeof actual === "boolean" &&
        actual === valor
      );

    case "texto":

      return (
        typeof actual === "string" &&
        actual.trim() === valor
      );

    case "fecha":

      return compararFechaCategoria(
        actual,
        operador,
        valor
      );

    case "existencia":

      if (actual != null && typeof actual !== "string") {
        return false;
      }

      const existe =
        typeof actual === "string" &&
        actual.trim().length > 0;

      return existe === valor;

    default:
      return false;
  }
}

// ============================================================
// EVALUACIÓN COMPLETA DE UNA CATEGORÍA DINÁMICA
// ============================================================

function cumpleCategoriaDinamica(
  conductor,
  categoria,
  contexto
) {

  // Esta condición nunca puede ser omitida.
  if (!conductorElegibleParaEnvioMasivo(conductor)) {
    return false;
  }

  if (
    categoria.tipo !== "dinamica" ||
    categoria.habilitada !== true ||
    !Array.isArray(categoria.condiciones) ||
    categoria.condiciones.length === 0
  ) {
    return false;
  }

  if (categoria.modo_condiciones === "todas") {

    return categoria.condiciones.every(condicion =>
      cumpleCondicionCategoria(
        conductor,
        condicion,
        contexto
      )
    );
  }

  if (categoria.modo_condiciones === "alguna") {

    return categoria.condiciones.some(condicion =>
      cumpleCondicionCategoria(
        conductor,
        condicion,
        contexto
      )
    );
  }

  return false;
}

// ============================================================
// CONFIGURACIÓN PARA EVALUAR DESTINATARIOS
// ============================================================

async function obtenerContextoCategorias(categoria) {

  const contexto = {
    ahora: new Date(),
    diasAnticipacionRenovacion: null,
  };

  const requiereConfiguracion =
    categoria.tipo === "dinamica" &&
    categoria.condiciones.some(condicion =>
      condicion.campo === "estado_suscripcion" &&
      condicion.valor === "proxima"
    );

  if (!requiereConfiguracion) {
    return contexto;
  }

  const configSnap = await admin.firestore()
    .collection("Prices")
    .doc("suscripciones")
    .get();

  if (!configSnap.exists) {
    throw new HttpsError(
      "failed-precondition",
      "No existe la configuración de suscripciones."
    );
  }

  const config = configSnap.data();

  const anticipacion =
    config.dias_anticipacion_renovacion;

  if (
    !Number.isSafeInteger(anticipacion) ||
    anticipacion < 0
  ) {
    throw new HttpsError(
      "failed-precondition",
      "La configuración de renovación no es válida."
    );
  }

  contexto.diasAnticipacionRenovacion = anticipacion;

  return contexto;
}

// ============================================================
// VALIDACIÓN DEL IDENTIFICADOR DE CATEGORÍA
// ============================================================

function validarIdCategoria(categoriaId) {

  if (
    typeof categoriaId !== "string" ||
   !/^[a-f0-9]{64}$/.test(categoriaId)
  ) {
    throw new HttpsError(
      "invalid-argument",
      "Identificador de categoría no válido."
    );
  }

  return categoriaId;
}

// ============================================================
// CONSULTAR UNA CATEGORÍA ALMACENADA
// ============================================================

async function obtenerCategoriaGuardada(categoriaId) {

  validarIdCategoria(categoriaId);

  const documento = await admin.firestore()
    .collection(COLECCION_CATEGORIAS)
    .doc(categoriaId)
    .get();

  if (!documento.exists) {
    throw new HttpsError(
      "not-found",
      "La categoría no existe."
    );
  }

  const datos = documento.data();

  if (datos.habilitada !== true) {
    throw new HttpsError(
      "failed-precondition",
      "La categoría está deshabilitada."
    );
  }

  // Validar nuevamente las condiciones almacenadas.
  const categoria = validarCategoria(datos);

  return {
    ...categoria,
    id: documento.id,
    habilitada: true,
  };
}

// ============================================================
// CALCULAR DESTINATARIOS DE UNA CATEGORÍA
// ============================================================

async function calcularDestinatariosCategoria(categoria) {

  const esGeneral = categoria.tipo === "general";

  if (!esGeneral) {

    if (categoria.habilitada !== true) {
      throw new HttpsError(
        "failed-precondition",
        "La categoría está deshabilitada."
      );
    }

    categoria = {
      ...validarCategoria(categoria),
      habilitada: true,
    };
  }

  const contexto =
    await obtenerContextoCategorias(categoria);

  console.log(
    "[CATEGORIAS][DESTINATARIOS] Iniciando consulta",
    { tipo: categoria.tipo }
  );

  const db = admin.firestore();

  const campos = new Set([
    "Verificacion_Status",
    "38_Esta_bloqueado",
    "token",
  ]);

  // Consultar únicamente los campos necesarios.
  if (categoria.tipo === "dinamica") {

    for (const condicion of categoria.condiciones) {

      if (condicion.campo === "estado_suscripcion") {

        campos.add("suscripcion");

      } else {

        const campo =
          FILTROS_AUTORIZADOS[condicion.campo].campo;

        campos.add(
          campo.startsWith("suscripcion.")
            ? "suscripcion"
            : campo
        );
      }
    }
  }

  let documentos;

  if (categoria.tipo === "manual") {

    // Consultar únicamente los conductores seleccionados.
    documentos = [];

    const ids = categoria.conductores_ids;

    for (let i = 0; i < ids.length; i += 200) {

      const referencias = ids
        .slice(i, i + 200)
        .map(id => db.collection("Drivers").doc(id));

      const lote = await db.getAll(
        ...referencias,
        { fieldMask: [...campos] }
      );

      documentos.push(...lote);
    }

  } else {

    // General y dinámica: consultar conductores activados.
    const consulta = await db
      .collection("Drivers")
      .where("Verificacion_Status", "==", "activado")
      .select(...campos)
      .get();

    documentos = consulta.docs;
  }

  const modelosVehiculos = new Map();

  const requiereModeloVehiculo =
    categoria.tipo === "dinamica" &&
    categoria.condiciones.some(
      condicion => condicion.campo === "modelo_vehiculo_activo"
    );

  if (requiereModeloVehiculo) {

    const referencias = [];

    for (const documento of documentos) {

      if (!documento.exists) continue;

      const conductor = documento.data();

      if (!conductorElegibleParaEnvioMasivo(conductor)) {
        continue;
      }

      const vehiculoId = conductor.vehiculoActivoId;

      if (
        typeof vehiculoId !== "string" ||
        !vehiculoId.trim() ||
        vehiculoId !== vehiculoId.trim() ||
        vehiculoId.includes("/") ||
        vehiculoId === "." ||
        vehiculoId === ".."
      ) {
        continue;
      }

      referencias.push(
        documento.ref.collection("vehiculos").doc(vehiculoId)
      );
    }

    for (let i = 0; i < referencias.length; i += 200) {

      const lote = await db.getAll(
        ...referencias.slice(i, i + 200),
        { fieldMask: ["17_Modelo"] }
      );

      for (const vehiculo of lote) {

        if (!vehiculo.exists) continue;

        const modelo = vehiculo.data()["17_Modelo"];

        if (
          typeof modelo !== "string" ||
          !/^\d{4}$/.test(modelo.trim())
        ) {
          continue;
        }

        modelosVehiculos.set(
          vehiculo.ref.parent.parent.id,
          Number(modelo.trim())
        );
      }
    }

    console.log(
      "[CATEGORIAS][VEHICULOS] Modelos consultados",
      {
        consultados: referencias.length,
        validos: modelosVehiculos.size,
      }
    );
  }

  const destinatarios = [];

  let excluidosNoElegibles = 0;
  let excluidosCondiciones = 0;
  let totalSinToken = 0;

  for (const documento of documentos) {

    if (!documento.exists) {
      excluidosNoElegibles++;
      continue;
    }

    const conductor = documento.data();

    // Validación obligatoria para cualquier envío masivo.
    if (!conductorElegibleParaEnvioMasivo(conductor)) {

      excluidosNoElegibles++;
      continue;
    }

    let cumple = false;

    if (esGeneral) {

      cumple = true;

   } else if (categoria.tipo === "manual") {

     cumple = true;

    } else if (categoria.tipo === "dinamica") {

      cumple = cumpleCategoriaDinamica(
        conductor,
        categoria,
        {
          ...contexto,
          modeloVehiculoActivo: modelosVehiculos.get(documento.id),
        }
      );
    }

    if (!cumple) {

      excluidosCondiciones++;
      continue;
    }

    const token =
      typeof conductor.token === "string" &&
      conductor.token.trim()
        ? conductor.token.trim()
        : null;

    if (!token) {
      totalSinToken++;
    }

    destinatarios.push({
      conductor_id: documento.id,
      token,
    });
  }

  const resumen = {
    total_consultados: documentos.length,
    total_destinatarios: destinatarios.length,
    total_con_token:
      destinatarios.length - totalSinToken,
    total_sin_token: totalSinToken,
    excluidos_no_elegibles: excluidosNoElegibles,
    excluidos_condiciones: excluidosCondiciones,
  };

  console.log(
    "[CATEGORIAS][DESTINATARIOS] Consulta finalizada",
    resumen
  );

  return {
    destinatarios,
    resumen,
  };
}

// ============================================================
// VERIFICAR EXISTENCIA DE CONDUCTORES DE CATEGORÍA MANUAL
// ============================================================

async function verificarConductoresCategoria(categoria) {

  if (categoria.tipo !== "manual") {
    return;
  }

  const db = admin.firestore();
  const ids = categoria.conductores_ids;

  const TAMANO_LOTE = 200;

  for (let i = 0; i < ids.length; i += TAMANO_LOTE) {

    const referencias = ids
      .slice(i, i + TAMANO_LOTE)
      .map(id => db.collection("Drivers").doc(id));

    const documentos = await db.getAll(...referencias);

    for (const documento of documentos) {

      if (
        !documento.exists ||
        !conductorElegibleParaEnvioMasivo(documento.data())
      ) {
        throw new HttpsError(
          "failed-precondition",
          "La selección contiene conductores inexistentes, no activados o bloqueados."
        );
      }
    }
  }
}

// ============================================================
// CREAR CATEGORÍA
// ============================================================

exports.crearCategoriaComunicados = onCall(
  { region: "us-central1" },
  async request => {

    const operador =
      await verificarPermisoCategorias(request);

    const categoria =
      validarCategoria(request.data);

    const operacionId = request.data?.operacionId;

    if (
      typeof operacionId !== "string" ||
      !/^[a-zA-Z0-9]{20}$/.test(operacionId)
    ) {
      throw new HttpsError(
        "invalid-argument",
        "El identificador de operación no es válido."
      );
    }

    const crypto = require("node:crypto");

    const categoriaId = crypto
      .createHash("sha256")
      .update(`${operador.uid}:${operacionId}`)
      .digest("hex");

    const huellaCreacion = crypto
      .createHash("sha256")
      .update(JSON.stringify(categoria))
      .digest("hex");

    const db = admin.firestore();

    const referencia = db
      .collection(COLECCION_CATEGORIAS)
      .doc(categoriaId);

    function verificarOperacionExistente(documento) {

      const datos = documento.data();

      if (
        datos.creado_por !== operador.uid ||
        datos.operacion_id !== operacionId ||
        datos.huella_creacion !== huellaCreacion
      ) {
        throw new HttpsError(
          "already-exists",
          "El identificador pertenece a otra operación."
        );
      }

      return {
        creado: true,
        yaExistia: true,
        categoriaId,
      };
    }

    // Recuperar una operación aplicada anteriormente.
    const existente = await referencia.get();

    if (existente.exists) {

      console.log(
        "[CATEGORIAS][CREAR] Operación existente",
        { categoriaId }
      );

      return verificarOperacionExistente(existente);
    }

    await verificarConductoresCategoria(categoria);

    const resultado = await db.runTransaction(async tx => {

      const documento = await tx.get(referencia);

      // Evitar duplicados ante solicitudes simultáneas.
      if (documento.exists) {
        return verificarOperacionExistente(documento);
      }

      const fecha =
        admin.firestore.FieldValue.serverTimestamp();

      tx.create(referencia, {

        ...categoria,

        habilitada: true,

        operacion_id: operacionId,
        huella_creacion: huellaCreacion,

        creado_por: operador.uid,
        creado_por_nombre: operador.nombre,
        creado_en: fecha,

        actualizado_por: operador.uid,
        actualizado_por_nombre: operador.nombre,
        actualizado_en: fecha,

      });

      return {
        creado: true,
        yaExistia: false,
        categoriaId,
      };
    });

    console.log(
      "[CATEGORIAS][CREAR] Operación confirmada",
      {
        categoriaId,
        tipo: categoria.tipo,
        yaExistia: resultado.yaExistia,
      }
    );

    return resultado;
  }
);

// ============================================================
// EDITAR CATEGORÍA
// ============================================================

exports.editarCategoriaComunicados = onCall(
  { region: "us-central1" },
  async request => {

    const operador =
      await verificarPermisoCategorias(request);

    const categoriaId =
      validarIdCategoria(request.data?.categoriaId);

    const categoria =
      validarCategoria(request.data);

    await verificarConductoresCategoria(categoria);

    const db = admin.firestore();

    const referencia = db
      .collection(COLECCION_CATEGORIAS)
      .doc(categoriaId);

    await db.runTransaction(async tx => {

      const documento = await tx.get(referencia);

      if (!documento.exists) {

        throw new HttpsError(
          "not-found",
          "La categoría no existe."
        );
      }

      const eliminarCampo =
        admin.firestore.FieldValue.delete();

      tx.update(referencia, {

        ...categoria,

        // Eliminar campos que no correspondan al tipo actual.
        modo_condiciones:
          categoria.tipo === "dinamica"
            ? categoria.modo_condiciones
            : eliminarCampo,

        condiciones:
          categoria.tipo === "dinamica"
            ? categoria.condiciones
            : eliminarCampo,

        conductores_ids:
          categoria.tipo === "manual"
            ? categoria.conductores_ids
            : eliminarCampo,

        actualizado_por: operador.uid,
        actualizado_por_nombre: operador.nombre,

        actualizado_en:
          admin.firestore.FieldValue.serverTimestamp(),

      });
    });

    console.log(
      "[CATEGORIAS][EDITAR] Categoría actualizada",
      {
        categoriaId,
        tipo: categoria.tipo,
      }
    );

    return {
      actualizado: true,
      categoriaId,
    };
  }
);

// ============================================================
// CONSULTAR CATEGORÍAS
// ============================================================

exports.listarCategoriasComunicados = onCall(
  { region: "us-central1" },
  async request => {

    await verificarPermisoCategorias(request);

    const consulta = await admin.firestore()
      .collection(COLECCION_CATEGORIAS)
      .get();

    const categorias = [];
    let totalInvalidas = 0;

    for (const documento of consulta.docs) {

      const datos = documento.data();

      try {

        const categoria = validarCategoria(datos);

        categorias.push({

          ...categoria,

          id: documento.id,

          habilitada: datos.habilitada === true,

          creado_por_nombre:
            datos.creado_por_nombre ?? "",

          actualizado_por_nombre:
            datos.actualizado_por_nombre ?? "",

          creado_en:
            obtenerFechaTimestamp(datos.creado_en)
              ?.getTime() ?? null,

          actualizado_en:
            obtenerFechaTimestamp(datos.actualizado_en)
              ?.getTime() ?? null,

        });

      } catch (error) {

        if (
          !(error instanceof HttpsError) ||
          error.code !== "invalid-argument"
        ) {
          throw error;
        }

        totalInvalidas++;

        console.warn(
          "[CATEGORIAS][LISTAR] Categoría inválida",
          {
            categoriaId: documento.id,
            codigo: error.code,
          }
        );
      }
    }

    categorias.sort((a, b) =>
      a.nombre.localeCompare(b.nombre, "es")
    );

    console.log(
      "[CATEGORIAS][LISTAR] Consulta finalizada",
      {
        total: categorias.length,
        invalidas: totalInvalidas,
      }
    );

    return {
      categorias,
      total: categorias.length,
      total_invalidas: totalInvalidas,
    };
  }
);

// ============================================================
// HABILITAR O DESHABILITAR CATEGORÍA
// ============================================================

exports.cambiarEstadoCategoriaComunicados = onCall(
  { region: "us-central1" },
  async request => {

    const operador =
      await verificarPermisoCategorias(request);

    const categoriaId =
      validarIdCategoria(request.data?.categoriaId);

    const habilitada =
      request.data?.habilitada;

    if (typeof habilitada !== "boolean") {

      throw new HttpsError(
        "invalid-argument",
        "El estado de la categoría no es válido."
      );
    }

    const db = admin.firestore();

    const referencia = db
      .collection(COLECCION_CATEGORIAS)
      .doc(categoriaId);

    await db.runTransaction(async tx => {

      const documento = await tx.get(referencia);

      if (!documento.exists) {

        throw new HttpsError(
          "not-found",
          "La categoría no existe."
        );
      }

      if (habilitada) {
        validarCategoria(documento.data());
      }

      tx.update(referencia, {

        habilitada,

        actualizado_por: operador.uid,
        actualizado_por_nombre: operador.nombre,

        actualizado_en:
          admin.firestore.FieldValue.serverTimestamp(),

      });
    });

    console.log(
      "[CATEGORIAS][ESTADO] Estado actualizado",
      {
        categoriaId,
        habilitada,
      }
    );

    return {
      actualizado: true,
      categoriaId,
      habilitada,
    };
  }
);

// ============================================================
// VISTA PREVIA DE DESTINATARIOS
// ============================================================

exports.previsualizarDestinatariosComunicados = onCall(
  { region: "us-central1" },
  async request => {

    await verificarPermisoCategorias(request);

    const datos = request.data;

    if (
      !datos ||
      typeof datos !== "object" ||
      Array.isArray(datos)
    ) {
      throw new HttpsError(
        "invalid-argument",
        "La solicitud no es válida."
      );
    }

    let categoria;

    switch (datos.tipo) {

      case "general":

        categoria = {
          nombre: "Todos los conductores",
          tipo: "general",
        };

        break;

      case "guardada":

        categoria = await obtenerCategoriaGuardada(
          datos.categoriaId
        );

        break;

      case "personalizada":

        categoria = {
          ...validarCategoria(datos.categoria),
          habilitada: true,
        };

        break;

      default:

        throw new HttpsError(
          "invalid-argument",
          "Tipo de destinatarios no válido."
        );
    }

    const { resumen } =
      await calcularDestinatariosCategoria(categoria);

    console.log(
      "[CATEGORIAS][PREVISUALIZAR] Vista previa generada",
      {
        tipo: categoria.tipo,
        total: resumen.total_destinatarios,
      }
    );

    return {
      nombre: categoria.nombre,
      tipo: categoria.tipo,
      ...resumen,
    };
  }
);

// ============================================================
// FUNCIONES INTERNAS COMPARTIDAS
// ============================================================

exports.obtenerCategoriaGuardada =
  obtenerCategoriaGuardada;

exports.calcularDestinatariosCategoria =
  calcularDestinatariosCategoria;