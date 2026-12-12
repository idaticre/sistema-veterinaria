import { useState, useEffect, useMemo, useRef } from "react";
import Br_administrativa from "../../../../components/barra_administrativa/Br_administrativa";
import "./EditarCita.css";
import IST from "../../../../components/proteccion/IST";
import { useLocation } from "react-router-dom";
import Swal from "sweetalert2";
import jsPDF from "jspdf";
import autoTable from "jspdf-autotable";
// 🚨 Nuevas Constantes y Declaraciones de Google Calendar
const CLIENT_ID = import.meta.env.VITE_GOOGLE_CLIENT_ID;
const API_KEY = import.meta.env.VITE_GOOGLE_API_KEY;

declare global {
  interface Window {
    google: any;
    gapi: any;
  }
}

// =======================================================
// INTERFACES
// =======================================================
interface CitaBD {
  id: number;
  codigo: string;
  idCliente: number;
  idMascota: number;
  idMedioSolicitud: number;
  fecha: string;
  hora: string;
  duracionEstimadaMin: number;
  abonoInicial: number;
  totalCita: number;
  idEstado: number;
  observaciones: string;
  fechaRegistro: string;
  idColaborador?: number;
  idGoogleCalendar?: string;
  idSala?: number; // 🆕 SALA ASIGNADA A LA CITA
}

interface EstadoAgenda {
  id: number;
  nombre: string;
}

interface MedioPago {
  id: number;
  nombre: string;
}

interface EntityBase {
  id: number;
  nombre: string;
  documento: string;
  activo: boolean;
}

interface MascotaBase {
  id: number;
  nombre: string;
  cliente: {
    id: number;
    nombre: string;
  };
}

// 🆕 INTERFAZ DE SALA
interface Sala {
  id: number;
  nombre: string;
  descripcion?: string;
  activo?: boolean;
}

// 🚨 Interfaces de Servicios
interface ServicioDetalle {
  id: any;
  id_servicio: number;
  nombre_servicio: string;
  id_veterinario: number;
  nombre_veterinario: string;
  cantidad: number;
  valor_servicio: number;
  bono_inicial: number;
  duracion_min: number;
  duracion_total: number;
  subtotal: number;
  adicionales: string;
  requiereSala?: boolean; // 🆕
}

interface ServicioBase {
  id: number;
  nombre: string;
  duracion: number;
  precio: number;
  requiereSala?: boolean; // 🆕
}

// --- CONSTANTES DEL BACKEND Y ESTADOS TERMINALES ---
const ESTADOS_NO_EDITABLES = ["CANCELADA", "ATENDIDA"];
const ID_MEDIO_SOLICITUD_DEFAULT = 4;

const generarCodigoPago = () => {
  const bytes = new Uint8Array(8);
  window.crypto.getRandomValues(bytes);
  return Array.from(bytes, (byte) => byte.toString(16).padStart(2, "0"))
    .join("")
    .toUpperCase();
};

const escaparHtml = (valor: string) => valor.replace(/[&<>"']/g, (caracter) => ({
  "&": "&amp;",
  "<": "&lt;",
  ">": "&gt;",
  "\"": "&quot;",
  "'": "&#39;",
}[caracter] || caracter));

const CLIENTES_SIMULADOS: EntityBase[] = [];
const MASCOTAS_SIMULADAS: MascotaBase[] = [];
const ESTADOS_AGENDA_SIMULADOS: EstadoAgenda[] = [];
const COLABORADORES_SIMULADOS: EntityBase[] = [];


// --- FUNCIÓN AUXILIAR: Obtiene detalles ---
const getDetallesMascotaCliente = (
  cita: CitaBD,
  clientes: EntityBase[],
  mascotas: MascotaBase[],
  estadosAgenda: EstadoAgenda[],
  colaboradores: EntityBase[],
) => {
  const cliente = clientes.find((c) => c.id === cita.idCliente);
  const mascota = mascotas.find((m) => m.id === cita.idMascota);
  const colaborador = colaboradores.find((c) => c.id === cita.idColaborador);

  const estadoNombre =
    estadosAgenda.find((e) => e.id === cita.idEstado)?.nombre?.toUpperCase() ||
    "N/A";

  return {
    clienteNombre: cliente?.nombre || `Cliente ID ${cita.idCliente}`,
    dni: cliente?.documento || "N/A",
    mascotaNombre: mascota?.nombre || `Mascota ID ${cita.idMascota}`,
    colaboradorNombre: colaborador?.nombre || "No Asignado",
    estadoNombre: estadoNombre,
  };
};

function EditarCita() {

  const [puedeRegistrarPagos] = useState(() => {
    try {
      const roles = JSON.parse(sessionStorage.getItem("roles") || "[]");
      return Array.isArray(roles) && roles.some((rol) =>
        ["ADMINISTRADOR GENERAL", "AUXILIAR CAJA"].includes(String(rol).toUpperCase()),
      );
    } catch {
      return false;
    }
  });

  const location = useLocation();
  const params = new URLSearchParams(location.search);
  const fechaURL = params.get("fecha");
  const [minimizado, setMinimizado] = useState(false);
  const [status, setStatus] = useState("🟡 Inicializando...");

  // 🚨 ESTADOS DE GOOGLE CALENDAR
  const [isSignedIn, setIsSignedIn] = useState(false);
  const [tokenClient, setTokenClient] = useState<any>(null);
  const [gapiInited, setGapiInited] = useState(false);
  const [gisInited, setGisInited] = useState(false);
  const [editingGCId, setEditingGCId] = useState<string | undefined>(undefined);
  const [serviciosEliminados, setServiciosEliminados] = useState<
  { idIngreso: number; idAgenda: number }[]
>([]);

  const [eventos, setEventos] = useState<CitaBD[]>([]);
  const [eventosFiltrados, setEventosFiltrados] = useState<CitaBD[]>([]);
  const [mostrarModal, setMostrarModal] = useState(false);

  const [editandoCita, setEditandoCita] = useState<CitaBD | null>(null);

  const [busqueda, setBusqueda] = useState("");
  const [filtroFecha, setFiltroFecha] = useState(fechaURL || "");

  const [filtroEstadoId, setFiltroEstadoId] = useState<number>(0);

  const [clientes, setClientes] = useState<EntityBase[]>(CLIENTES_SIMULADOS);
  const [mascotas, setMascotas] = useState<MascotaBase[]>(MASCOTAS_SIMULADAS);
  const [colaboradores, setColaboradores] = useState<EntityBase[]>(
    COLABORADORES_SIMULADOS,
  );
  const [estadosAgenda, setEstadosAgenda] = useState<EstadoAgenda[]>(
    ESTADOS_AGENDA_SIMULADOS,
  );
  const [mediosPago, setMediosPago] = useState<MedioPago[]>([]);
  const codigosPagoPendientes = useRef(new Map<number, string>());

  // 🚨 ESTADOS DE SERVICIOS DINÁMICOS
  const [serviciosRegistrados, setServiciosRegistrados] = useState<
    ServicioDetalle[]
  >([]);
  const [editIndexServicio, setEditIndexServicio] = useState<number | null>(
    null,
  );
  const [abonoEditable, setAbonoEditable] = useState(0);
  const [serviciosDisponibles, setServiciosDisponibles] = useState<
    ServicioBase[]
  >([]);

  const [servicioTemporal, setServicioTemporal] = useState({
    id_servicio: "",
    valor_servicio: 0,
    cantidad: 1,
    duracion_min: 0,
    id_veterinario: "",
    adicionales: "",
  });

  const [nuevoEvento, setNuevoEvento] = useState({
    dni: "",
    cliente: "",
    clienteId: 0,
    mascotaId: 0,
    date: new Date().toISOString().split("T")[0],
    startTime: "10:00",
    estado: "",
    duracionEstimadaMin: 30,
    abonoInicial: 0,
    observaciones: "",
    colaboradorId: 0,
    colaboradorNombre: "",
    nombreSala: "", // 🆕
  });

  // 🆕 ESTADOS DE SALAS
  const [salas, setSalas] = useState<Sala[]>([]);
  const [salasDisponibles, setSalasDisponibles] = useState<Sala[]>([]);
  const [salaSeleccionada, setSalaSeleccionada] = useState<number | null>(null);
  const [cargandoSalas, setCargandoSalas] = useState(false);

  const idsEstadosTerminales = useMemo(() => {
    return estadosAgenda
      .filter((e) => ESTADOS_NO_EDITABLES.includes(e.nombre))
      .map((e) => e.id);
  }, [estadosAgenda]);

  // ✅ SOLO UNA VEZ (para usar en todo el componente)
  const totalDuracion = serviciosRegistrados.reduce(
    (sum, s) => sum + s.duracion_total,
    0,
  );

  const totalCosto = serviciosRegistrados.reduce(
    (sum, s) => sum + s.subtotal,
    0,
  );

  // 🆕 ¿La cita actual requiere sala? (por el servicio seleccionado en el combo o por alguno ya agregado)
  const requiereSalaActual = useMemo(() => {
    const servicioSeleccionado = serviciosDisponibles.find(
      (s) => s.id === parseInt(servicioTemporal.id_servicio as string),
    );
    const requiereEnSeleccionado = servicioSeleccionado?.requiereSala === true;
    const requiereEnRegistrados = serviciosRegistrados.some(
      (s) => s.requiereSala === true,
    );
    return requiereEnSeleccionado || requiereEnRegistrados;
  }, [servicioTemporal.id_servicio, serviciosDisponibles, serviciosRegistrados]);

  // =======================================================
  // ✅ EFECTO: ACTUALIZAR DURACIÓN ESTIMADA
  // =======================================================
  useEffect(() => {
    setNuevoEvento((prev) => ({
      ...prev,
      duracionEstimadaMin: totalDuracion,
    }));
  }, [totalDuracion]);

  // =======================================================
  // ✅ AUTOCARGAR PRECIO Y DURACIÓN
  // =======================================================
  useEffect(() => {
    // 🚫 NO ejecutar si estás editando
    if (editIndexServicio !== null) return;

    const serviceId = parseInt(servicioTemporal.id_servicio as string);

    if (!serviceId || isNaN(serviceId)) return;

    const s = serviciosDisponibles.find((s) => s.id === serviceId);

    // 🔥 evita bugs
    if (!s) {
      return;
    }

    setServicioTemporal((prev) => ({
      ...prev,
      valor_servicio: s.precio,

      // ✅ nunca queda en 0
      duracion_min:
        prev.duracion_min === 0 ? (s.duracion ?? 1) : prev.duracion_min,
    }));
  }, [servicioTemporal.id_servicio, serviciosDisponibles, editIndexServicio]);

  // =======================================================
  // ✅ HANDLE CAMBIO SERVICIO
  // =======================================================
  const handleServicioTemporalChange = (
    e: React.ChangeEvent<HTMLSelectElement>,
  ) => {
    const selectedId = parseInt(e.target.value);

    if (!selectedId || isNaN(selectedId)) {
      setServicioTemporal((prev) => ({
        ...prev,
        id_servicio: "",
        valor_servicio: 0,
        duracion_min: 0,
      }));
      return;
    }

    const servicio = serviciosDisponibles.find((s) => s.id === selectedId);

    setServicioTemporal((prev) => ({
      ...prev,
      id_servicio: e.target.value,
      valor_servicio: servicio?.precio || 0,

      // ✅ nunca 0 por error
      duracion_min:
        prev.duracion_min === 0 ? (servicio?.duracion ?? 1) : prev.duracion_min,
    }));
  };
  const agregarServicio = () => {



  const sId = parseInt(servicioTemporal.id_servicio as string);
  const servicioDuplicado = serviciosRegistrados.some(
  (s, index) =>
    s.id_servicio === sId &&
    index !== editIndexServicio
);

if (servicioDuplicado) {
  Swal.fire({
    icon: "warning",
    title: "Servicio duplicado",
    text: "Este servicio ya existe en la cita.",
  });

  return;
}
  const vId = parseInt(servicioTemporal.id_veterinario as string);



  // 1. Validaciones de seguridad
  if (!sId || isNaN(sId)) {
    Swal.fire({
        title: "Alerta",
        text: "Seleccione un servicio válido",
        icon: "warning"
      });
    return;
  }

  if (!vId || isNaN(vId)) {
    Swal.fire({
        title: "Alerta",
        text: "Seleccione un veterinario",
        icon: "warning"
      });
    return;
  }

  const servicioInfo = serviciosDisponibles.find(
    (s) => s.id === sId
  );

  const veterinarioInfo = colaboradores.find(
    (v) => v.id === vId
  );

  if (!servicioInfo || !veterinarioInfo) {
    Swal.fire({
        title: "Alerta",
        text: "Error al obtener información del servicio o veterinario",
        icon: "warning"
      });
    return;
  }

const nuevoServicio: ServicioDetalle = {

  id:
    editIndexServicio !== null
      ? serviciosRegistrados[
          editIndexServicio
        ].id
      : undefined,

  id_servicio: sId,
  nombre_servicio: servicioInfo.nombre,

  id_veterinario: vId,
  nombre_veterinario:
    veterinarioInfo.nombre,

  cantidad:
    servicioTemporal.cantidad,

  valor_servicio:
    servicioTemporal.valor_servicio,

  bono_inicial: 0,

  duracion_min:
    servicioTemporal.duracion_min,

  duracion_total:
    Number(
      servicioTemporal.duracion_min
    ) *
    Number(
      servicioTemporal.cantidad
    ),

  subtotal:
    servicioTemporal.valor_servicio *
    servicioTemporal.cantidad,

  adicionales:
    servicioTemporal.adicionales,

  requiereSala: servicioInfo.requiereSala === true, // 🆕
};

  // 2. Guardar
  if (editIndexServicio !== null) {

    const copia = [...serviciosRegistrados];
    copia[editIndexServicio] = nuevoServicio;

  

    setServiciosRegistrados(copia);

  } else {

    setServiciosRegistrados((prev) => {

      const nuevaLista = [
        ...prev,
        nuevoServicio
      ];


      return nuevaLista;
    });

  }

  // 3. Limpiar formulario
  setEditIndexServicio(null);

  setServicioTemporal({
    id_servicio: "",
    valor_servicio: 0,
    cantidad: 1,
    duracion_min: 0,
    id_veterinario: "",
    adicionales: "",
  });
};

  // ================== CÓDIGO DE GOOGLE CALENDAR (GAPI/GIS) ==================

  useEffect(() => {
    const script = document.createElement("script");
    script.src = "https://apis.google.com/js/api.js";
    script.onload = async () => {
      await new Promise((resolve) =>
        window.gapi.load("client", { callback: resolve }),
      );
      await window.gapi.client.init({
        apiKey: API_KEY,
        discoveryDocs: [
          "https://www.googleapis.com/discovery/v1/apis/calendar/v3/rest",
        ],
      });
      setGapiInited(true);
    };
    document.body.appendChild(script);
  }, []);

  useEffect(() => {
    const script = document.createElement("script");
    script.src = "https://accounts.google.com/gsi/client";
    script.onload = () => {
      const client = window.google.accounts.oauth2.initTokenClient({
        client_id: CLIENT_ID,
        scope: "https://www.googleapis.com/auth/calendar.events",
        callback: (tokenResponse: any) => {
          if (tokenResponse.access_token) {
            window.gapi.client.setToken({
              access_token: tokenResponse.access_token,
            });

            // 🟢 GUARDAMOS TOKEN Y FECHA DE EXPIRACIÓN (1 Hora aprox)
            const expiresIn = tokenResponse.expires_in || 3599; // Segundos
            const expirationTime = Date.now() + expiresIn * 1000;

            localStorage.setItem("google_token", tokenResponse.access_token);
            localStorage.setItem(
              "google_token_expires",
              expirationTime.toString(),
            );

            setIsSignedIn(true);
            setStatus("✅ Google Calendar autenticado.");
          }
        },
      });
      setTokenClient(client);
      setGisInited(true);
    };
    document.body.appendChild(script);
  }, []);

  useEffect(() => {
    if (gapiInited && gisInited) setStatus("🔌 Google Calendar listo.");
  }, [gapiInited, gisInited]);

  // 🟢 VERIFICACIÓN DE SESIÓN AL CARGAR LA PÁGINA
  useEffect(() => {
    if (!gapiInited || !gisInited) return;

    const savedToken = localStorage.getItem("google_token");
    const savedExpiry = localStorage.getItem("google_token_expires");

    if (savedToken && savedExpiry) {
      // Verificamos si la fecha actual es MENOR a la fecha de expiración
      if (Date.now() < parseInt(savedExpiry)) {
        window.gapi.client.setToken({ access_token: savedToken });
        setIsSignedIn(true);
        setStatus("🔓 Google Calendar sesión restaurada.");
      } else {
        // Si ya expiró, limpiamos todo y obligamos a loguear
        localStorage.removeItem("google_token_editor");
        localStorage.removeItem("google_token_expires");
        setIsSignedIn(false);
        setStatus("⚠️ Sesión caducada. Inicie sesión nuevamente.");
      }
    }
  }, [gapiInited, gisInited]);

  const iniciarSesion = () => tokenClient?.requestAccessToken();

  const cerrarSesion = () => {
    const token = window.gapi.client.getToken();
    if (token) window.google.accounts.oauth2.revoke(token.access_token);
    window.gapi.client.setToken(null);
    localStorage.removeItem("google_token_editor");
    localStorage.removeItem("google_token_expires");
    setIsSignedIn(false);
    setStatus("🚪 Google Calendar sesión cerrada.");
  };

  // 🟢 FUNCIÓN DE VALIDACIÓN PARA USAR ANTES DE EDITAR/BORRAR
  const checkTokenValidity = () => {
    const savedExpiry = localStorage.getItem("google_token_expires");
    if (!savedExpiry || Date.now() > parseInt(savedExpiry)) {
      Swal.fire({
        title: "Alerta",
        text: "Su sesión de Google ha caducado. Por favor, inicie sesión nuevamente.",
        icon: "warning"
      });
      cerrarSesion(); // Esto limpiará el estado y mostrará el botón de login
      return false;
    }
    return true;
  };

  // ================== CARGA INICIAL DE DATOS MAESTROS Y CITAS ==================
  const fetchCitas = async () => {
    try {
      const [
        resClientes,
        resColaboradores,
        resMascotas,
        resEstados,
        resCitas,
        resServicios,
        resMediosPago,
      ] = await Promise.all([
        IST.get("/clientes"),
        IST.get("/colaboradores"),
        IST.get("/mascotas"),
        IST.get("/estados-agenda"),
        IST.get("/agenda?page=0&size=100"),
        IST.get("/servicios"),
        IST.get("/medios-pago"),
      ]);

      const listaClientes: EntityBase[] =
        resClientes.data.data.filter((c: any) => c.activo) || [];
      setClientes(listaClientes);

      const listaColaboradores: EntityBase[] = resColaboradores.data.data || [];
      setColaboradores(listaColaboradores);

      const listaMascotas: MascotaBase[] = resMascotas.data.data || [];
      setMascotas(listaMascotas);

      const estadosData = Array.isArray(resEstados.data)
        ? resEstados.data
        : resEstados.data.data;
      const estadosParseados = estadosData.map((e: any) => ({
        id: e.id,
        nombre: e.nombre.toUpperCase(),
      }));
      setEstadosAgenda(estadosParseados);

      const serviciosData = Array.isArray(resServicios.data)
        ? resServicios.data
        : resServicios.data.data;
      const serviciosParseados = serviciosData.map((s: any) => ({
        ...s,
        duracion: parseInt(s.duracion) || 0,
        precio: parseFloat(s.precio) || 0,
        requiereSala: s.requiereSala ?? s.requiere_sala ?? false, // 🆕
      }));
      setServiciosDisponibles(serviciosParseados);

      const mediosData = Array.isArray(resMediosPago.data)
        ? resMediosPago.data
        : resMediosPago.data?.data;
      setMediosPago(Array.isArray(mediosData) ? mediosData : []);

      const citasObtenidas: CitaBD[] = resCitas.data.data.content || [];
      setEventos(citasObtenidas);

      setStatus(`✅ ${citasObtenidas.length} citas cargadas.`);
    } catch (error) {
     
      setStatus("⚠️ Error al cargar datos. Verifique endpoints.");
    }
  };

  useEffect(() => {
    fetchCitas();
  }, []);

  const registrarPagoCita = async (cita: CitaBD) => {
    const saldoPendiente = Math.max(
      0,
      Number(cita.totalCita || 0) - Number(cita.abonoInicial || 0),
    );
    if (saldoPendiente <= 0) {
      await Swal.fire("Cita pagada", "Esta cita no tiene saldo pendiente.", "info");
      return;
    }
    if (!mediosPago.length) {
      await Swal.fire("Sin métodos de pago", "No se pudieron cargar los métodos de pago.", "error");
      return;
    }

    const opcionesMedioPago = mediosPago
      .map((medio) => `<option value="${medio.id}">${escaparHtml(medio.nombre)}</option>`)
      .join("");
    const resultado = await Swal.fire({
      title: `Registrar pago de ${cita.codigo}`,
      html: `
        <div style="text-align:left;display:grid;gap:10px">
          <label for="pago-cita-monto">Monto recibido (S/)</label>
          <input id="pago-cita-monto" class="swal2-input" type="number" min="0.01" max="${saldoPendiente.toFixed(2)}" step="0.01" value="${saldoPendiente.toFixed(2)}" style="margin:0;width:100%;box-sizing:border-box">
          <label for="pago-cita-medio">Método de pago</label>
          <select id="pago-cita-medio" class="swal2-select" style="margin:0;width:100%;box-sizing:border-box">
            <option value="">Selecciona cómo pagó</option>
            ${opcionesMedioPago}
          </select>
          <small>Saldo pendiente: S/ ${saldoPendiente.toFixed(2)}. El pago se registrará en Caja y se asociará a esta cita.</small>
        </div>`,
      showCancelButton: true,
      confirmButtonText: "Registrar en Caja",
      cancelButtonText: "Cancelar",
      showLoaderOnConfirm: true,
      allowOutsideClick: () => !Swal.isLoading(),
      preConfirm: () => {
        const monto = Number((document.getElementById("pago-cita-monto") as HTMLInputElement | null)?.value);
        const medioPagoId = Number((document.getElementById("pago-cita-medio") as HTMLSelectElement | null)?.value);
        if (!Number.isFinite(monto) || monto <= 0) {
          Swal.showValidationMessage("Ingresa un monto mayor que cero.");
          return;
        }
        if (monto > saldoPendiente + 0.0001) {
          Swal.showValidationMessage(`El pago no puede superar S/ ${saldoPendiente.toFixed(2)}.`);
          return;
        }
        if (!medioPagoId) {
          Swal.showValidationMessage("Selecciona el método de pago.");
          return;
        }
        return { monto, medioPagoId };
      },
    });

    if (!resultado.isConfirmed || !resultado.value) return;

    const clavePago = `caja.pago.cita.${cita.id}`;
    const codigo = codigosPagoPendientes.current.get(cita.id)
      || sessionStorage.getItem(clavePago)
      || generarCodigoPago();
    codigosPagoPendientes.current.set(cita.id, codigo);
    sessionStorage.setItem(clavePago, codigo);
    try {
      await IST.post("/caja/pagos-cita", {
        codigo,
        agendaId: cita.id,
        monto: resultado.value.monto,
        medioPagoId: resultado.value.medioPagoId,
        observaciones: `Pago de cita ${cita.codigo}`,
      });
      codigosPagoPendientes.current.delete(cita.id);
      sessionStorage.removeItem(clavePago);
      await fetchCitas();
      await Swal.fire("Pago registrado", "El ingreso quedó asociado a la cita y aparece en Caja.", "success");
    } catch (error: any) {
      await Swal.fire({
        title: "No se pudo registrar el pago",
        text:
          error.response?.data?.mensaje ||
          error.response?.data?.message ||
          "Revisa que la caja del día esté abierta e inténtalo nuevamente.",
        icon: "error",
      });
    }
  };
  useEffect(() => {
  if (fechaURL) {
    setFiltroFecha(fechaURL);
  }
}, [fechaURL]);

  // 🆕 CARGAR LISTA DE SALAS (independiente del Promise.all existente)
  useEffect(() => {
    const listarSalas = async () => {
      try {
        const res = await IST.get("/salas");
        const listaSalas = Array.isArray(res.data) ? res.data : res.data?.data;
        setSalas(Array.isArray(listaSalas) ? listaSalas : []);
      } catch {
        setSalas([]);
      }
    };
    listarSalas();
  }, []);

  // 🆕 CONSULTAR SALAS DISPONIBLES CUANDO EL SERVICIO REQUIERE SALA O CAMBIA FECHA/HORA
  const cargarSalasDisponibles = async (fecha: string, hora: string) => {
    if (!fecha || !hora) return;
    setCargandoSalas(true);
    try {
      const res = await IST.get(`/salas/disponibles?fecha=${fecha}&hora=${hora}`);
      const lista = Array.isArray(res.data) ? res.data : res.data?.data || [];
      setSalasDisponibles(lista);
    } catch (error) {
      setSalasDisponibles([]);
    } finally {
      setCargandoSalas(false);
    }
  };

  useEffect(() => {
    if (requiereSalaActual && nuevoEvento.date && nuevoEvento.startTime) {
      cargarSalasDisponibles(nuevoEvento.date, nuevoEvento.startTime);
    } else {
      setSalasDisponibles([]);
    }
  }, [requiereSalaActual, nuevoEvento.date, nuevoEvento.startTime]);

  // ================== FUNCIONES DE FILTRADO UNIFICADO ==================
  useEffect(() => {
    let filtrados = eventos;

    if (busqueda) {
      const busquedaStr = busqueda.trim().toLowerCase();
      filtrados = filtrados.filter((e) => {
        const cliente = clientes.find((c) => c.id === e.idCliente);
        const mascota = mascotas.find((m) => m.id === e.idMascota);

        const enDNI = cliente?.documento?.includes(busquedaStr);
        const enCliente = cliente?.nombre?.toLowerCase().includes(busquedaStr);
        const enMascota = mascota?.nombre?.toLowerCase().includes(busquedaStr);
        const enObservaciones = e.observaciones
        ?.toLowerCase()
          .includes(busquedaStr);
        const enCodigo = e.codigo?.toLowerCase().includes(busquedaStr);
          

        return enDNI || enCliente || enMascota || enObservaciones || enCodigo;
      });
    }

 if (filtroFecha) {
  filtrados = filtrados.filter((e) => e.fecha === filtroFecha);
}

    if (filtroEstadoId === 0) {
      if (idsEstadosTerminales.length > 0) {
        filtrados = filtrados.filter(
          (e) => !idsEstadosTerminales.includes(e.idEstado),
        );
      }
    } else if (filtroEstadoId > 0) {
      filtrados = filtrados.filter((e) => e.idEstado === filtroEstadoId);
    }

    setEventosFiltrados(filtrados);
  }, [
    busqueda,
    filtroFecha,
    filtroEstadoId,
    eventos,
    clientes,
    mascotas,
    idsEstadosTerminales,
  ]);

  // ================== GESTIÓN DE MODAL Y EDICIÓN ==================

  const resetModalState = () => {
    setMostrarModal(false);
    setEditandoCita(null);
    setEditingGCId(undefined);
    setServiciosRegistrados([]);
     setServiciosEliminados([]);

    // 🧹 LIMPIEZA NUEVA
    setServicioTemporal({
      id_servicio: "",
      valor_servicio: 0,
      cantidad: 1,
      duracion_min: 0,
      id_veterinario: "",
      adicionales: "",
    });

    setEditIndexServicio(null);

    // 🆕 LIMPIEZA DE SALAS
    setSalaSeleccionada(null);
    setSalasDisponibles([]);

    setNuevoEvento({
      dni: "",
      cliente: "",
      clienteId: 0,
      mascotaId: 0,
      date: new Date().toISOString().split("T")[0],
      startTime: "10:00",
      estado: "",
      duracionEstimadaMin: 30,
      abonoInicial: 0,
      observaciones: "",
      colaboradorId: 0,
      colaboradorNombre: "",
      nombreSala: "", // 🆕
    });
  };

  // 🚨 FIX 2: INTEGRACIÓN DEL PARSEADOR EN LA EDICIÓN
// ================== EDITAR EVENTO ==================
const editarEvento = async (cita: CitaBD) => {

  // 🔒 VALIDACIÓN LOGIN
  if (!isSignedIn) {
    Swal.fire({
        title: "Alerta",
        text: "🔒 Por seguridad, debe iniciar sesión en Google Calendar para editar citas.",
        icon: "warning"
      });
    return;
  }

  // 🟢 VALIDAR TOKEN
  if (!checkTokenValidity()) return;

  const estado = estadosAgenda.find(
    (e) => e.id === cita.idEstado
  );

  const estadoNombre =
    estado?.nombre.toUpperCase() || "N/A";

  // 🚫 ESTADOS TERMINALES
  if (
    ESTADOS_NO_EDITABLES.includes(
      estadoNombre
    )
  ) {
    Swal.fire({
      title: "Error",
      text: `🚫 No se puede editar la cita ${cita.codigo} porque su estado es ${estadoNombre}.`,
      icon: "error",
    });
    return;
  }

  // 🔥 OBTENER DATOS
  const cliente = clientes.find(
    (c) => c.id === cita.idCliente
  );

  const mascota = mascotas.find(
    (m) => m.id === cita.idMascota
  );

  const colaboradorAsignado =
    colaboradores.find(
      (c) => c.id === cita.idColaborador
    ) || colaboradores[0];

  // 🔥 SETS INICIALES
  setEditandoCita(cita);

  setAbonoEditable(
    cita.abonoInicial || 0
  );

  setServiciosRegistrados([]);

  // 🆕 PRECARGAR SALA YA ASIGNADA A LA CITA
  setSalaSeleccionada(cita.idSala || null);

  let fetchedObservaciones =
    cita.observaciones || "";

  // ==================================================
  // 🔥 CARGAR SERVICIOS REALES DESDE MYSQL
  // ==================================================

  try {

    setStatus(
      "🟡 Cargando servicios desde MYSQL..."
    );

    const responseServicios =
      await IST.get(
        `/agenda/${cita.id}/servicios`
      );
  

const listaServicios =
  responseServicios.data.data || [];



const serviciosConvertidos = listaServicios.map((srv:any) => ({
  id: srv.id, // IMPORTANTE

  id_servicio: srv.idServicio,
  nombre_servicio: srv.descripcion,

 id_veterinario: srv.idVeterinario,

  nombre_veterinario:
  srv.nombreVeterinario ||
  srv.nombreColaborador ||
  "",

  cantidad: Number(srv.cantidad),

  valor_servicio:
    Number(srv.valorServicio),

  duracion_min:
    Number(srv.duracionMin),

  duracion_total:
    Number(srv.duracionMin) *
    Number(srv.cantidad),

  subtotal:
    Number(srv.subtotal),

  adicionales:
    srv.observaciones || "",

  // 🆕 marca si el servicio requiere sala, según el catálogo cargado
  requiereSala:
    serviciosDisponibles.find((sd) => sd.id === srv.idServicio)
      ?.requiereSala === true,
}));

setServiciosRegistrados(serviciosConvertidos);



    setStatus(
      "✅ Servicios cargados desde MYSQL."
    );

  } catch (error) {

   

    setServiciosRegistrados([]);

    setStatus(
      "⚠️ No se pudieron cargar servicios."
    );
  }

  // ==================================================
  // 🔥 GOOGLE CALENDAR
  // SOLO PARA SINCRONIZACIÓN
  // ==================================================

  setEditingGCId(
    cita.idGoogleCalendar || undefined
  );

  // ==================================================
  // 🔥 DATOS DEL MODAL
  // ==================================================

  setNuevoEvento({

    dni:
      cliente?.documento || "",

    cliente:
      cliente?.nombre || "",

    clienteId:
      cita.idCliente,

    mascotaId:
      cita.idMascota,

    date:
      cita.fecha,

    startTime:
      cita.hora.substring(0, 5),

    estado:
      estadoNombre,

    duracionEstimadaMin:
      cita.duracionEstimadaMin,

    abonoInicial:
      cita.abonoInicial,

    observaciones:
      fetchedObservaciones,

    colaboradorId:
      colaboradorAsignado?.id || 0,

    colaboradorNombre:
      colaboradorAsignado?.nombre || "",

    // 🆕 nombre de la sala ya asignada (si existe)
    nombreSala:
      salas.find((s) => s.id === cita.idSala)?.nombre || "",
  });

  // 🔥 ABRIR MODAL
  setMostrarModal(true);
};

  const handleMascotaChange = (e: React.ChangeEvent<HTMLSelectElement>) => {
    const selectedMascotaId = parseInt(e.target.value);

    setNuevoEvento({
      ...nuevoEvento,
      mascotaId: selectedMascotaId || 0,
    });
  };

 const mascotasDisponibles = useMemo(() => {
  const mascotasCliente = mascotas.filter(
    (m: any) => Number(m.cliente?.id) === Number(nuevoEvento.clienteId)
  );

  const currentMascota = mascotas.find(
    (m) => m.id === nuevoEvento.mascotaId
  );

  if (
    currentMascota &&
    !mascotasCliente.some((m) => m.id === currentMascota.id)
  ) {
    return [...mascotasCliente, currentMascota];
  }

  return mascotasCliente;
}, [mascotas, nuevoEvento.clienteId, nuevoEvento.mascotaId]);

  const eliminarEvento = async (id: number) => {
    // 🔒 BLOQUEO: También impedimos cancelar si no está logueado
    if (!isSignedIn) {
      Swal.fire({
        title: "Alerta",
        text: "🔒 Debe iniciar sesión en Google Calendar para cancelar citas",
        icon: "warning"
      });
      return;
    }

    // 🟢 VALIDACIÓN DE CADUCIDAD DEL TOKEN
    if (!checkTokenValidity()) return;

    if (!confirm("¿Marcar esta cita como CANCELADA?")) return;

    try {
      const citaActual = eventos.find((e) => e.id === id);
      if (!citaActual) {
        Swal.fire({
          title: "Alerta",
          text: "Cita no encontrada en la lista",
          icon: "warning"
        });
        return;
      }

      const estadoCancelado = estadosAgenda.find(
        (e) => e.nombre === "CANCELADA",
      );
      if (!estadoCancelado) {
        Swal.fire({
          title: "Alerta",
          text: "No se encontró el estado 'CANCELADA'",
          icon: "warning"
        });
        return;
      }

      const req = {
        ...citaActual,
        idEstado: estadoCancelado.id,
      };

      const token = sessionStorage.getItem("token");

      const responseDB = await IST.put("/agenda", req);

      if (responseDB.data.success) {
        setStatus(`🗑️ Cita ${citaActual.codigo} CANCELADA.`);

        if (citaActual.idGoogleCalendar && isSignedIn) {
          try {
            await window.gapi.client.calendar.events.delete({
              calendarId: "primary",
              eventId: citaActual.idGoogleCalendar,
            });
            setStatus(
              `🗑️ Cita ${citaActual.codigo} CANCELADA y eliminada de Google Calendar.`,
            );
          } catch (gcError) {
            Swal.fire({
              title: "Alerta",
              text: "Cita cancelada en BD, pero falló la eliminación en Google Calendar",
              icon: "warning"
            });
          }
        }

        fetchCitas();
      } else {
        Swal.fire({
          title: "Alerta",
          text: `Error al cancelar: ${responseDB.data.message}`,
          icon: "warning"
        });
      }
    } catch (error) {
      
      setStatus("⚠️ Error al cancelar la cita");
    }
  };

  // ================== GUARDAR EVENTO (FUNCIÓN CENTRAL) ==================
  const guardarEvento = async () => {
    if (!editandoCita) {
      return Swal.fire({
        title: "Error",
        text: "🚫 ERROR: No se encontró el ID de la cita para actualizar.",
        icon: "error"
      });
    }

    // 🟢 VALIDACIÓN DE CADUCIDAD DEL TOKEN
    if (isSignedIn && !checkTokenValidity()) return;

    if (nuevoEvento.mascotaId === 0)
      return Swal.fire({
          title: "Alerta",
          text: "Debe seleccionar una mascota",
          icon: "warning"
        });
    if (nuevoEvento.colaboradorId === 0)
      return Swal.fire({
            title: "Alerta",
            text: "Debe seleccionar un colaborador",
            icon: "warning"
          });
    if (nuevoEvento.duracionEstimadaMin <= 0)
      return Swal.fire({
            title: "Alerta",
            text: "La duración estimada debe ser mayor a 0 (Agregue servicios)",
            icon: "warning"
          });

    // 🆕 VALIDAR SALA CUANDO EL SERVICIO LA REQUIERE
    if (requiereSalaActual && !salaSeleccionada) {
      return Swal.fire({
        title: "Alerta",
        text: "Debe seleccionar una sala disponible para este servicio",
        icon: "warning"
      });
    }

    const totalMinimoNecesario = totalCosto || editandoCita.totalCita || 0;
    const duracionFinal = totalDuracion || nuevoEvento.duracionEstimadaMin;

    try {
      const citaEditada: CitaBD = editandoCita;

      const estadoEncontrado = estadosAgenda.find(
        (e) => e.nombre === nuevoEvento.estado.toUpperCase(),
      );
      const idEstado = estadoEncontrado
        ? estadoEncontrado.id
        : citaEditada.idEstado;

      if (
        ESTADOS_NO_EDITABLES.includes(citaEditada.codigo) &&
        idEstado !== citaEditada.idEstado
      ) {
        if (
          !confirm(
            `La cita estaba en estado terminal. ¿Estás seguro de que quieres cambiar el estado a ${nuevoEvento.estado}?`,
          )
        ) {
          return;
        }
      }

    const AgendaRequestDTO = {
    id: citaEditada.id,

    idCliente: nuevoEvento.clienteId,
    idMascota: nuevoEvento.mascotaId,

    // NUEVOS CAMPOS
    idServicio: Number(serviciosRegistrados[0].id_servicio),
    idColaborador: Number(nuevoEvento.colaboradorId),
    idVeterinario: null,

    // 🆕 SALA DINÁMICA (se envía siempre que el servicio la requiera)
    idSala: requiereSalaActual
      ? (salaSeleccionada ? Number(salaSeleccionada) : null)
      : null,

    idMedioSolicitud:
        citaEditada.idMedioSolicitud || ID_MEDIO_SOLICITUD_DEFAULT,

    totalCita: totalMinimoNecesario,
    abonoInicial: abonoEditable,

    fecha: nuevoEvento.date,
    hora: nuevoEvento.startTime + ":00",
    duracionEstimadaMin: duracionFinal,
    idEstado: idEstado,
    observaciones: nuevoEvento.observaciones,

    idGoogleCalendar:
        editingGCId || citaEditada.idGoogleCalendar || null,
};

// 1. Actualizar agenda
// 🆕 FIX: ahora se valida la respuesta del backend. Antes se ignoraba, así que si
// el servidor rechazaba el cambio (por ejemplo el nuevo estado o la nueva hora),
// el modal igual se cerraba y mostraba "éxito" sin haber guardado nada.
const responseAgenda = await IST.put("/agenda", AgendaRequestDTO);

if (!responseAgenda.data || !responseAgenda.data.success) {
  throw new Error(
    responseAgenda.data?.message ||
      "El servidor rechazó la actualización de la cita (revisa hora/estado)."
  );
}

// 2. Obtener servicios viejos

for (const servicio of serviciosEliminados) {

  try {

    await IST.delete(
      `/ingresos-servicios/${servicio.idIngreso}/${servicio.idAgenda}`
    );

  } catch (error) {
    Swal.fire({
      title: "Error",
      text: "al eliminar servicio",
      icon: "error"
    });
  }
}

// 4. Crear servicios nuevos
for (const srv of serviciosRegistrados) {

  const dto = {
    idIngreso: srv.id ?? null,
    idAgenda: citaEditada.id,
    idServicio: Number(srv.id_servicio),

    // El responsable del servicio
    idColaborador: Number(srv.id_veterinario),

    // No se utiliza
    idVeterinario: null,

    cantidad: Number(srv.cantidad),
    duracionMin: Number(srv.duracion_min),
    valorServicio: Number(srv.valor_servicio),
    observaciones: srv.adicionales || ""
  };
  if (srv.id) {

   Swal.fire({
  icon: "info",
  title: "Actualizando servicio",
  text: `Servicio ${srv.nombre_servicio} actualizado`,
  timer: 1500,
  showConfirmButton: false
});
    await IST.put(
      "/ingresos-servicios",
      dto
    );

  } else {
    await IST.post(
      "/ingresos-servicios",
      dto
    );

  }

}

// ======================================================
// 🔥 GOOGLE CALENDAR
// ======================================================

if (isSignedIn && editingGCId) {

  try {

    const cliente =
      clientes.find(
        (c) =>
          c.id === nuevoEvento.clienteId
      );

    const mascota =
      mascotas.find(
        (m) =>
          m.id === nuevoEvento.mascotaId
      );

    const newStart = new Date(
      `${nuevoEvento.date}T${nuevoEvento.startTime}`
    );

    const newEnd = new Date(
      newStart.getTime() +
      duracionFinal * 60000
    );

    // 🔥 TEXTO SERVICIOS GC
    const serviciosListaGC =
      serviciosRegistrados
        .map(
          (s) =>
            `• ${s.nombre_servicio} (${s.cantidad}x S/ ${s.valor_servicio.toFixed(2)}) Subtotal: S/${Number(s.subtotal || 0).toFixed(2)} con ${s.nombre_veterinario}. Adicionales: ${s.adicionales || "N/A"}`
        )
        .join("\n");

    const updatedEventResource = {

      summary:
        `${mascota?.nombre || "Mascota"} - Total: S/${totalMinimoNecesario.toFixed(2)}`,

      description:

        `**CLIENTE Y MASCOTA**\n` +

        `Cliente: ${cliente?.nombre} (DNI: ${cliente?.documento})\n` +

        `Mascota: ${mascota?.nombre}\n` +

        `Estado: ${nuevoEvento.estado}\n` +

        `Costo Total: S/${totalCosto.toFixed(2)}\n` +

        `Duración Total: ${duracionFinal} min\n\n` +

        `**SERVICIOS REGISTRADOS**\n${serviciosListaGC}\n\n` +

        `**ADELANTO/ABONO:** S/${citaEditada.abonoInicial.toFixed(2)}\n\n` +

        `**OBSERVACIONES**\n${nuevoEvento.observaciones || "No hay observaciones adicionales."}\n\n` +

        `--------------------------------\n` +

        `[REF_ID:${citaEditada.id}]`,

      start: {

        dateTime:
          newStart.toISOString(),

        timeZone:
          "America/Lima",
      },

      end: {

        dateTime:
          newEnd.toISOString(),

        timeZone:
          "America/Lima",
      },
    };

    await window.gapi.client.calendar.events.update({

      calendarId:
        "primary",

      eventId:
        editingGCId,

      resource:
        updatedEventResource,
    });

    setStatus(
      `✏️ Cita ${citaEditada.codigo} actualizada en BD y Google Calendar.`
    );

  } catch (gcError: any) {

    let gcErrorMessage =
      "Error desconocido.";

    if (
      gcError.result &&
      gcError.result.error
    ) {

      const errorObj =
        gcError.result.error;

      gcErrorMessage =
        `Error GC ${errorObj.code}: ${errorObj.message}`;
    }
    Swal.fire({
        title: "Error",
        text: "Falló Google Calendar",
        icon: "error"
      });

    setStatus(
      `✏️ Cita ${citaEditada.codigo} actualizada en BD. ⚠️ GC falló.`
    );
  }

} else {

  setStatus(
    `✏️ Cita ${citaEditada.codigo} actualizada exitosamente en BD.`
  );
}

await fetchCitas();

resetModalState();
setServiciosEliminados([]);

Swal.fire({
  icon: "success",
  title: "Éxito",
  text: "La cita fue actualizada correctamente"
});
 } catch (error: any) {
  // 🆕 FIX: antes este catch estaba vacío y silenciaba cualquier error
  // (de red o del backend), por eso parecía que "no pasaba nada" al
  // fallar la actualización de hora/estado. Ahora se muestra el motivo real.
  Swal.fire({
    title: "Error",
    text:
      error.response?.data?.message ||
      error.message ||
      "Ocurrió un error al actualizar la cita.",
    icon: "error"
  });
}
  }
  const seleccionarServicio = (index: number) => {

  const s = serviciosRegistrados[index];

  setEditIndexServicio(index);

  setServicioTemporal({
    id_servicio: String(s.id_servicio),
    valor_servicio: s.valor_servicio,
    cantidad: s.cantidad,
    duracion_min: s.duracion_min,
    id_veterinario: String(s.id_veterinario),
    adicionales: s.adicionales,
  });
};
const eliminarServicio = (index: number) => {

  const servicio = serviciosRegistrados[index];

  if (servicio?.id && editandoCita?.id) {

    setServiciosEliminados(prev => [
      ...prev,
      {
        idIngreso: servicio.id,
        idAgenda: editandoCita.id
      }
    ]);

  }

  setServiciosRegistrados(prev =>
    prev.filter((_, i) => i !== index)
  );
};

const exportarCitasPdf = () => {
  const citas = [...eventosFiltrados].sort((a, b) =>
    `${a.fecha}T${a.hora}`.localeCompare(`${b.fecha}T${b.hora}`),
  );
  const documento = new jsPDF({ orientation: "landscape", unit: "mm", format: "a4" });
  const fechaLegible = (fecha: string) => {
    const [anio, mes, dia] = fecha.split("-");
    return anio && mes && dia ? `${dia}/${mes}/${anio}` : fecha;
  };
  const estadoFiltro =
    filtroEstadoId === 0
      ? "Todos (excepto finalizados)"
      : filtroEstadoId === -1
        ? "Mostrar Todos"
        : estadosAgenda.find((estado) => estado.id === filtroEstadoId)?.nombre || "Estado seleccionado";
  const fechaFiltro = filtroFecha ? fechaLegible(filtroFecha) : "Todas las fechas";
  const nombresEstado = new Map(estadosAgenda.map((estado) => [estado.id, estado.nombre]));
  const resumenEstados = estadosAgenda.map((estado) => [
    estado.nombre,
    String(citas.filter((cita) => cita.idEstado === estado.id).length),
  ]);
  const idsEstadoConocidos = new Set(estadosAgenda.map((estado) => estado.id));
  const citasSinEstadoCatalogado = citas.filter((cita) => !idsEstadoConocidos.has(cita.idEstado));
  if (citasSinEstadoCatalogado.length > 0) {
    resumenEstados.push(["Sin estado catalogado", String(citasSinEstadoCatalogado.length)]);
  }

  documento.setFont("helvetica", "bold");
  documento.setFontSize(17);
  documento.text("VETERINARIA MANADA WOOF", 14, 16);
  documento.setFontSize(14);
  documento.text("Reporte de citas", 14, 25);
  documento.setFont("helvetica", "normal");
  documento.setFontSize(9);
  documento.text(`Fecha: ${fechaFiltro}`, 14, 33);
  documento.text(`Estado: ${estadoFiltro}`, 14, 39);
  documento.text(`Búsqueda: ${busqueda.trim() || "Sin búsqueda"}`, 14, 45);

  autoTable(documento, {
    startY: 51,
    head: [["Resumen según los filtros aplicados", "Cantidad"]],
    body: [["Total de citas", String(citas.length)], ...resumenEstados],
    theme: "grid",
    headStyles: { fillColor: [23, 59, 97], textColor: 255 },
    styles: { fontSize: 9, cellPadding: 2 },
    margin: { left: 14, right: 14 },
    tableWidth: 95,
  });

  const inicioDetalle = ((documento as any).lastAutoTable?.finalY || 51) + 8;
  const detalleCitas = citas.length > 0
    ? citas.map((cita) => {
        const detalles = getDetallesMascotaCliente(
          cita,
          clientes,
          mascotas,
          estadosAgenda,
          colaboradores,
        );
        return [
          fechaLegible(cita.fecha),
          cita.hora?.slice(0, 5) || "—",
          cita.codigo || `#${cita.id}`,
          detalles.clienteNombre,
          detalles.dni,
          detalles.mascotaNombre,
          nombresEstado.get(cita.idEstado) || "N/A",
          `${Number(cita.duracionEstimadaMin || 0)} min`,
          `S/ ${Number(cita.totalCita || 0).toFixed(2)}`,
          `S/ ${Number(cita.abonoInicial || 0).toFixed(2)}`,
        ];
      })
    : [["—", "—", "—", "No hay citas con los filtros seleccionados", "—", "—", "—", "—", "—", "—"]];

  autoTable(documento, {
    startY: inicioDetalle,
    head: [["Fecha", "Hora", "Código", "Cliente", "Documento", "Mascota", "Estado", "Duración", "Total", "Abono"]],
    body: detalleCitas,
    theme: "grid",
    headStyles: { fillColor: [23, 59, 97], textColor: 255, fontSize: 8 },
    styles: { fontSize: 8, cellPadding: 2, overflow: "linebreak" },
    columnStyles: {
      0: { cellWidth: 21 },
      1: { cellWidth: 15 },
      2: { cellWidth: 23 },
      3: { cellWidth: 39 },
      4: { cellWidth: 24 },
      5: { cellWidth: 31 },
      6: { cellWidth: 27 },
      7: { cellWidth: 20 },
      8: { cellWidth: 23 },
      9: { cellWidth: 23 },
    },
    margin: { left: 14, right: 14, bottom: 15 },
  });

  const totalPaginas = documento.getNumberOfPages();
  for (let pagina = 1; pagina <= totalPaginas; pagina += 1) {
    documento.setPage(pagina);
    documento.setFontSize(8);
    documento.text(`Página ${pagina} de ${totalPaginas}`, 283, 202, { align: "right" });
  }

  const fechaNombre = filtroFecha || "todas-las-fechas";
  documento.save(`reporte-citas-${fechaNombre}.pdf`);
};

  // ================== RENDER ==================
  return (
    <div id="editarita">
      <Br_administrativa onMinimizeChange={setMinimizado} />

      <main className={minimizado ? "minimize" : ""}>
        <div className="editor-wrapper">
            <section className="editarita-container">
          <div className="editor-header">

  <div className="editor-header">

  <div className="editor-header">

  {/* IZQUIERDA */}
  <h2 className="titulo-editarita">
    📝 Editor de Citas Agendadas
  </h2>

  {/* CENTRO */}
  <div className="header-center">
    <span className="contador">
      ✔ {eventos.length} citas cargadas
    </span>
  </div>

  {/* DERECHA */}
  <div className="header-right">
    {!isSignedIn ? (
      <button className="btn-primary" onClick={iniciarSesion}>
        🔐 Iniciar sesión
      </button>
    ) : (
      <button
        className="btn-cerrar-sesion"
        onClick={cerrarSesion}
      >
        🚪 Cerrar sesión
      </button>
    )}
  </div>
</div>
</div>
</div>
          {!isSignedIn ? (
            <div className="no-eventos">
              {/* 🚨 AQUÍ PROTEGEMOS LA VISTA: Si no hay login, solo sale este mensaje */}
              <p>
                ⚠️ Para visualizar y editar citas, por favor inicie sesión en
                Google Calendar.
              </p>
            </div>
          ) : (
            <>
              {/* 🚨 TODO ESTO SOLO SE VE SI ESTÁS LOGUEADO */}
              <div className="filtros-section">
                <div className="filtro-busqueda">
                  <input
                    id="input-busqueda"
                    name="busqueda"
                    type="text"
                    placeholder="🔍 Buscar por documento, cliente, mascota o código..."
                    value={busqueda}
                    onChange={(e) => setBusqueda(e.target.value)}
                  />
                </div>

                <div className="filtro-fecha">
                  <input
                    id="input-filtro-fecha"
                    name="filtro-fecha"
                    type="date"
                    value={filtroFecha}
                    onChange={(e) => setFiltroFecha(e.target.value)}
                  />
                  {filtroFecha && (
                    <button
                      className="btn-limpiar"
                      onClick={() => setFiltroFecha("")}
                    >
                      ✖️
                    </button>
                  )}
                </div>

                <div className="filtro-estado">
                  <select
                    id="filtro-estado"
                    name="filtro-estado"
                    value={filtroEstadoId}
                    onChange={(e) =>
                      setFiltroEstadoId(parseInt(e.target.value))
                    }
                  >
                    <option value={0}>Todos (Excepto finalizados)</option>
                    <option value={-1}>Mostrar Todos</option>
                    {estadosAgenda.map((estado) => (
                      <option key={estado.id} value={estado.id}>
                        {estado.nombre}
                      </option>
                    ))}
                  </select>
                </div>

                <button
                  className="btn-exportar-pdf"
                  type="button"
                  onClick={exportarCitasPdf}
                  title="Exporta las citas visibles con los filtros actuales"
                >
                  Exportar PDF
                </button>
              </div>

              {eventosFiltrados.length === 0 ? (
                <div className="no-eventos">
                  {eventos.length === 0
                    ? "No hay citas agendadas"
                    : "No se encontraron citas con esos filtros"}
                </div>
              ) : (
                <div className="citas-grid">
                  {eventosFiltrados.map((e) => {
                    const detalles = getDetallesMascotaCliente(
                      e,
                      clientes,
                      mascotas,
                      estadosAgenda,
                      colaboradores,
                    );
                    const fechaHora = new Date(`${e.fecha}T${e.hora}`);
                    const isEditable = !ESTADOS_NO_EDITABLES.includes(
                      detalles.estadoNombre,
                    );

                    return (
                      <div key={e.id} className="cita-card-edit">
                        <div className="cita-header">

  <div className="info-titulo">

    <small className="codigo-cita">
      #{e.codigo || e.id}
    </small>

    <h3>{detalles.mascotaNombre}</h3>

  </div>
                          <span
  className={`estado estado-${detalles.estadoNombre.toLowerCase()}`}
>
  {detalles.estadoNombre || "N/A"}
</span>
                        </div>

                        <div className="cita-info">
                          <p>
                            <strong>📄 Documento:</strong> {detalles.dni}
                          </p>
                          <p>
                            <strong>👤 Cliente:</strong>{" "}
                            {detalles.clienteNombre}
                          </p>
                          <p>
                            <strong>📅 Fecha:</strong>{" "}
                            {fechaHora.toLocaleDateString("es-ES")}
                          </p>
                          <p>
                            <strong>🕐 Hora:</strong>{" "}
                            {fechaHora.toLocaleTimeString("es-ES", {
                              hour: "2-digit",
                              minute: "2-digit",
                            })}
                          </p>
                          <p>
                            <strong>Duración:</strong> {e.duracionEstimadaMin}{" "}
                            min
                          </p>
                          <p>
                            <strong>💰 Abono:</strong> S/
                            {e.abonoInicial.toFixed(2)}
                          </p>
                        </div>

                        <div className="cita-acciones">
                          {puedeRegistrarPagos &&
                            Number(e.totalCita || 0) > Number(e.abonoInicial || 0) &&
                            detalles.estadoNombre !== "CANCELADA" && (
                              <button
                                className="btn-pago-cita"
                                type="button"
                                onClick={() => void registrarPagoCita(e)}
                                title="Registrar un pago o abono en Caja"
                              >
                                💰 Registrar pago
                              </button>
                            )}
                          <button
                            className={`btn-editar ${!isEditable ? "disabled" : ""}`}
                            onClick={() => editarEvento(e)}
                            disabled={!isEditable}
                            title={
                              !isEditable
                                ? "No se puede editar una cita en este estado terminal"
                                : "Editar cita"
                            }
                          >
                            ✏️ Editar
                          </button>
                          <button
                            className="btn-eliminar"
                            onClick={() => eliminarEvento(e.id)}
                          >
                            🗑️ Cancelar
                          </button>
                        </div>
                      </div>
                    );
                  })}
                </div>
              )}
            </>
          )}
        </section>
        </div>
      </main>

      {/* MODAL DE EDICIÓN */}
      {mostrarModal && (
        <div className="modal-overlay">
          <div className="modal-content-edit">
            <h3>✏️ Editar cita</h3>

            <div className="form-grid">
              {/* Cliente (SOLO NOMBRE - DESHABILITADO) */}
              <div className="form-group">
                <label>Cliente  <span className="required">*</span></label>
                <input
                  id="cliente-nombre"
                  name="cliente-nombre"
                  type="text"
                  value={nuevoEvento.cliente}
                  disabled
                  style={{ background: "#f0f0f0" }}
                />
              </div>

              {/* DNI (CAMPO SEPARADO - DESHABILITADO) */}
              <div className="form-group">
                <label>DNI  <span className="required">*</span></label>
                <input
                  id="cliente-dni"
                  name="cliente-dni"
                  type="text"
                  value={nuevoEvento.dni}
                  disabled
                  style={{ background: "#f0f0f0" }}
                />
              </div>

              {/* Select de Mascotas (EDITABLE, lista asegurada) */}
              <div className="form-group">
                <label>Mascota <span className="required">*</span></label>
                <select
                  id="mascota-select"
                  name="mascota-select"
                  value={nuevoEvento.mascotaId}
                  onChange={handleMascotaChange}
                  disabled={!nuevoEvento.clienteId}
                >
                  <option value={0}>Seleccione mascota...</option>
                  {mascotasDisponibles.map((m) => (
                    <option key={m.id} value={m.id}>
                      {m.nombre}
                    </option>
                  ))}
                </select>
              </div>

              {/* Fecha y Hora (EDITABLE) */}
              <div className="form-group">
                <label>Fecha <span className="required">*</span></label>
                <input
                  id="cita-fecha"
                  name="cita-fecha"
                  type="date"
                  value={nuevoEvento.date}
                  onChange={(e) =>
                    setNuevoEvento({ ...nuevoEvento, date: e.target.value })
                  }
                />
              </div>

              <div className="form-group">
                <label>Hora <span className="required">*</span></label>
                <input
                  id="cita-hora"
                  name="cita-hora"
                  type="time"
                  value={nuevoEvento.startTime}
                  onChange={(e) =>
                    setNuevoEvento({
                      ...nuevoEvento,
                      startTime: e.target.value,
                    })
                  }
                />
              </div>

              {/* Duración Estimada (BLOQUEADA) */}
              <div className="form-group">
                <label>Duración Estimada </label>
                <input
                  id="duracion-min"
                  name="duracion-min"
                  type="number"
                  value={nuevoEvento.duracionEstimadaMin}
                  disabled
                  style={{ background: "#f0f0f0", fontWeight: "bold" }}
                  title="Se calcula automáticamente sumando los servicios."
                />
              </div>

              {/* Abono (BLOQUEADO) */}
              <div className="form-group">
                <label>Abono Inicial <span className="required">*</span></label>
                <input
                  id="abono-inicial"
                  name="abono-inicial"
                  type="number"
                  min="0"
                  step="0.01"
                  value={abonoEditable}
                  readOnly
                  style={{ background: "#f0f0f0" }}
                  title="El abono se actualiza al registrar el pago desde la cita o al cobrar el comprobante."
                />
              </div>

              {/* Estado (EDITABLE) */}
              <div className="form-group">
                <label>Estado <span className="required">*</span></label>
                <select
                  id="estado-select"
                  name="estado-select"
                  value={nuevoEvento.estado}
                  onChange={(e) =>
                    setNuevoEvento({ ...nuevoEvento, estado: e.target.value })
                  }
                >
                  <option value="">Seleccione...</option>
                  {estadosAgenda.map((estado) => (
                    <option key={estado.id} value={estado.nombre.toUpperCase()}>
                      {estado.nombre}
                    </option>
                  ))}
                </select>
              </div>
            </div>

            {/* GESTIÓN DE SERVICIOS REGISTRADOS */}
            <div
              className="full-width-section"
              style={{
                borderTop: "1px solid #ccc",
                paddingTop: "20px",
                marginBottom: "20px",
              }}
            >
              <h4>🛠 Servicios</h4>

              <div
                className="service-input-grid"
                id="serviceFormInputs"
                style={{
                  display: "grid",
                  gridTemplateColumns: "repeat(12, 1fr)",
                  gap: "10px",
                  alignItems: "end",
                }}
              >
                <div className="form-group" style={{ gridColumn: "span 6" }}>
                   <label>Servicio <span className="required">*</span></label>
                  <select
                    id="id_servicio_add"
                    name="id_servicio_add"
                    value={servicioTemporal.id_servicio}
                    onChange={handleServicioTemporalChange}
                    style={{ width: "100%" }}
                  >
                    <option value="">Seleccione...</option>
                    {serviciosDisponibles.map((s) => (
                      <option key={s.id} value={s.id}>
                        {s.nombre}
                      </option>
                    ))}
                  </select>
                </div>
                

                <div className="form-group" style={{ gridColumn: "span 6" }}>
                  <label>Veterinario <span className="required">*</span></label>
                  <select
                  
                    id="id_veterinario_add"
                    name="id_veterinario_add"
                    value={servicioTemporal.id_veterinario}
                    onChange={(e) =>
                      setServicioTemporal({
                        ...servicioTemporal,
                        id_veterinario: e.target.value,
                      })
                    }
                    style={{ width: "100%" }}
                  >
                    <option value="">Seleccione...</option>
                    {colaboradores.map((c) => (
                      <option key={c.id} value={c.id}>
                        {c.nombre}
                      </option>
                    ))}
                  </select>
                </div>

                <div className="form-group" style={{ gridColumn: "span 2" }}>
                  <label htmlFor="valor_servicio_add">Costo (S/)<span className="required">*</span></label>
                  <input
                    type="number"
                    id="valor_servicio_add"
                    name="valor_servicio_add"
                    min="0"
                    step="0.01"
                    value={servicioTemporal.valor_servicio}
                    onChange={(e) =>
                      setServicioTemporal({
                        ...servicioTemporal,
                        valor_servicio: parseFloat(e.target.value) || 0,
                      })
                    }
                    style={{ width: "100%" }}
                  />
                </div>

                <div className="form-group" style={{ gridColumn: "span 2" }}>
                  <label htmlFor="cantidad_add">Cantidad <span className="required">*</span></label>
                  <input
                    type="number"
                    id="cantidad_add"
                    name="cantidad_add"
                    min="1"
                    step="1"
                    value={servicioTemporal.cantidad}
                    onChange={(e) =>
                      setServicioTemporal({
                        ...servicioTemporal,
                        cantidad: parseInt(e.target.value) || 1,
                      })
                    }
                    style={{ width: "100%" }}
                  />
                </div>

                <div className="form-group" style={{ gridColumn: "span 2" }}>
                  <label htmlFor="duracion_servicio_add">Duracion <span className="required">*</span></label>
                  <input
                    type="number"
                    id="duracion_servicio_add"
                    name="duracion_servicio_add"
                    min="0"
                    step="5"
                    value={servicioTemporal.duracion_min}
                    onChange={(e) =>
                      setServicioTemporal({
                        ...servicioTemporal,
                        duracion_min: parseInt(e.target.value) || 0,
                      })
                    }
                    style={{ width: "100%" }}
                  />
                </div>

                <div className="form-group" style={{ gridColumn: "span 6" }}>
                  <label htmlFor="duracion_servicio_add">Adcionales <span className="required">*</span></label>
                  <input
                    type="text"
                    id="adicionales_add"
                    name="adicionales_add"
                    placeholder="Ej: Pelo largo"
                    value={servicioTemporal.adicionales}
                    onChange={(e) =>
                      setServicioTemporal({
                        ...servicioTemporal,
                        adicionales: e.target.value,
                      })
                    }
                    style={{ width: "100%" }}
                  />
                </div>

                <div
                  className="form-group"
                  style={{
                    gridColumn: "span 12",
                    display: "flex",
                    justifyContent: "center",
                    marginTop: "10px",
                  }}
                >
                  <button
                    type="button"
                    id="btnAddService"
                    className="btn-primary"
                    onClick={agregarServicio}
                    style={{ height: "40px", width: "100%" }}
                  >
                    ➕ Agregar Servicio
                  </button>
                </div>
              </div>

              {/* 🆕 BLOQUE DE SALAS: solo aparece si algún servicio (agregado o en el
                  formulario) requiere asignación de sala */}
              {requiereSalaActual && (
                <div className="salas-section">
                  <h4>🏠 Sala</h4>

                  {cargandoSalas && (
                    <p className="salas-cargando">
                      Cargando disponibilidad de salas...
                    </p>
                  )}

                  {!cargandoSalas && salas.length === 0 && (
                    <p className="salas-cargando">No hay salas registradas.</p>
                  )}

                  {!cargandoSalas && salas.length > 0 && (
                    <div className="salas-grid">
                      {salas.map((sala) => {
                        // La sala ya asignada a esta cita se considera disponible
                        // aunque el backend la marque como ocupada por sí misma.
                        const disponible =
                          salasDisponibles.some((s) => s.id === sala.id) ||
                          sala.id === salaSeleccionada;
                        const seleccionada = salaSeleccionada === sala.id;

                        return (
                          <div
                            key={sala.id}
                            className={`card-sala ${
                              disponible ? "libre" : "ocupada"
                            } ${seleccionada ? "seleccionada" : ""}`}
                            onClick={() => {
                              if (!disponible) return;
                              setSalaSeleccionada(sala.id);
                              setNuevoEvento((prev) => ({
                                ...prev,
                                nombreSala: sala.nombre,
                              }));
                            }}
                          >
                            <div className="sala-info">
                              <strong>{sala.nombre}</strong>
                              <p>
                                <span
                                  className={`dot ${disponible ? "verde" : "rojo"}`}
                                ></span>
                                {disponible ? "Disponible" : "Ocupada"}
                              </p>
                              {sala.descripcion && <small>{sala.descripcion}</small>}
                            </div>
                            <div
                              className={`sala-radio ${seleccionada ? "activo" : ""}`}
                            ></div>
                          </div>
                        );
                      })}
                    </div>
                  )}

                  <div className="sala-leyenda">
                    <span><span className="dot verde"></span>Disponible</span>
                    <span><span className="dot rojo"></span>Ocupada</span>
                  </div>
                </div>
              )}

              {/* TABLA DE DETALLES DE SERVICIOS - DISEÑO COMPACTO */}
              {serviciosRegistrados.length > 0 && (
                <div style={{ overflowX: "auto" }}>
                  <table
                    className="service-table"
                    style={{
                      width: "100%",
                      marginTop: "15px",
                      borderCollapse: "collapse",
                      fontSize: "0.85rem",
                    }}
                  >
                    <thead>
                      <tr style={{ background: "#f8f9fa" }}>
                        <th
                          style={{
                            textAlign: "left",
                            padding: "8px",
                            borderBottom: "2px solid #ddd",
                          }}
                        >
                          Servicio
                        </th>
                        <th
                          style={{
                            width: "18%",
                            padding: "8px",
                            borderBottom: "2px solid #ddd",
                          }}
                        >
                          Veterinario
                        </th>
                        <th
                          style={{
                            width: "8%",
                            padding: "8px",
                            borderBottom: "2px solid #ddd",
                            textAlign: "center",
                          }}
                        >
                          Cant
                        </th>
                        <th
                          style={{
                            width: "12%",
                            padding: "8px",
                            borderBottom: "2px solid #ddd",
                            textAlign: "right",
                          }}
                        >
                          Valor
                        </th>
                        <th
                          style={{
                            width: "12%",
                            padding: "8px",
                            borderBottom: "2px solid #ddd",
                            textAlign: "right",
                          }}
                        >
                          Total
                        </th>
                        <th
                          style={{
                            width: "12%",
                            padding: "8px",
                            borderBottom: "2px solid #ddd",
                            textAlign: "center",
                          }}
                        >
                          Dur.
                        </th>
                        <th
                          style={{
                            width: "5%",
                            padding: "8px",
                            borderBottom: "2px solid #ddd",
                          }}
                        ></th>
                      </tr>
                    </thead>
                    <tbody>
                      {serviciosRegistrados.map((s, index) => (
                        <tr
                          key={index}
                          // 1. Al hacer clic en cualquier parte de la fila, se selecciona para editar
                          onClick={() => seleccionarServicio(index)}
                          style={{ cursor: "pointer" }}
                          className="fila-servicio"
                        >
                          <td
                            style={{
                              textAlign: "left",
                              padding: "8px",
                              borderBottom: "1px solid #eee",
                            }}
                          >
                            <strong>{s.nombre_servicio}</strong>
                            {s.adicionales && (
                              <div style={{ fontSize: "0.8em", color: "#666" }}>
                                ({s.adicionales})
                              </div>
                            )}
                          </td>
                          <td
                            style={{
                              padding: "8px",
                              borderBottom: "1px solid #eee",
                            }}
                          >
                            {s.nombre_veterinario}
                          </td>
                          <td
                            style={{
                              padding: "8px",
                              borderBottom: "1px solid #eee",
                              textAlign: "center",
                            }}
                          >
                            {s.cantidad}
                          </td>
                          <td
                            style={{
                              padding: "8px",
                              borderBottom: "1px solid #eee",
                              textAlign: "right",
                            }}
                          >
                            S/ {s.valor_servicio.toFixed(2)}
                          </td>
                          <td
                            style={{
                              padding: "8px",
                              borderBottom: "1px solid #eee",
                              textAlign: "right",
                            }}
                          >
                            S/{Number(s.subtotal || 0).toFixed(2)}
                          </td>
                          <td
                            style={{
                              padding: "8px",
                              borderBottom: "1px solid #eee",
                              textAlign: "center",
                            }}
                          >
                            {s.duracion_total} m
                          </td>
                          <td
                            style={{
                              padding: "8px",
                              borderBottom: "1px solid #eee",
                              textAlign: "center",
                            }}
                          >
                            <button
                              type="button"
                              className="btn-eliminar"
                              onClick={(e) => {
                                // 2. IMPORTANTE: e.stopPropagation() evita que se active el onClick de la fila (el de editar)
                                e.stopPropagation();
                                eliminarServicio(index);
                              }}
                              style={{
                                padding: "2px 6px",
                                fontSize: "1em",
                                cursor: "pointer",
                                border: "none",
                                background: "red",
                                color: "white",
                                borderRadius: "4px",
                              }}
                            >
                              🗑️
                            </button>
                          </td>
                        </tr>
                      ))}
                    </tbody>
                    <tfoot style={{ background: "#fafafa" }}>
                      <tr>
                        <td
                          colSpan={5}
                          style={{
                            textAlign: "right",
                            padding: "8px",
                            fontWeight: "bold",
                          }}
                        >
                          Total Duración:
                        </td>
                        <td
                          style={{
                            fontWeight: "bold",
                            padding: "8px",
                            textAlign: "center",
                          }}
                        >
                          {totalDuracion} min
                        </td>
                        <td></td>
                      </tr>
                      <tr>
                        <td
                          colSpan={5}
                          style={{ textAlign: "right", fontWeight: "bold" }}
                        >
                          Total Servicios:
                        </td>
                        <td
                          style={{
                            fontWeight: "bold",
                            padding: "8px",
                            textAlign: "right",
                          }}
                        >
                          S/{totalCosto.toFixed(2)}
                        </td>
                        <td></td>
                      </tr>
                      <tr className="total-row">
                        <td
                          colSpan={5}
                          style={{ textAlign: "right", fontWeight: "bold" }}
                        >
                          Adelanto:
                        </td>
                        <td
                          style={{
                            fontWeight: "bold",
                            padding: "8px",
                            color: "red",
                            textAlign: "right",
                          }}
                        >
                          S/ {abonoEditable.toFixed(2)}
                        </td>
                        <td></td>
                      </tr>
                      <tr style={{ borderTop: "2px solid #ddd" }}>
                        <td colSpan={5} style={{ textAlign: "right" }}>
                          <strong>Pendiente de Pago:</strong>
                        </td>
                        <td
                          id="totalCitaDisplay"
                          style={{
                            fontWeight: "bold",
                            textAlign: "right",
                            fontSize: "1.1em",
                          }}
                        >
                          S/ {Math.max(0, totalCosto - abonoEditable).toFixed(2)}
                        </td>
                        <td></td>
                      </tr>
                    </tfoot>
                  </table>
                </div>
              )}
            </div>

            {/* Observaciones */}
            <div className="form-group-full">
              <label>Observaciones <span className="required">*</span></label>
              <textarea
                id="observaciones"
                name="observaciones"
                value={nuevoEvento.observaciones}
                onChange={(e) =>
                  setNuevoEvento({
                    ...nuevoEvento,
                    observaciones: e.target.value,
                  })
                }
              />
            </div>

            {/* Botones de acción */}
            <div className="modal-acciones">
              <button className="btn-guardar" onClick={guardarEvento}>
                💾 Guardar Cambios
              </button>
              <button className="btn-cancelar" onClick={resetModalState}>
                ❌ Cancelar
              </button>
            </div>
          </div>
        </div>
      )}
    </div>
  );
}

export default EditarCita;
