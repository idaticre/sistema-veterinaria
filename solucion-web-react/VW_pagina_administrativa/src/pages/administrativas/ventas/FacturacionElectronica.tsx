import { useEffect, useMemo, useState } from "react";
import jsPDF from "jspdf";
import autoTable from "jspdf-autotable";
import Br_administrativa from "../../../components/barra_administrativa/Br_administrativa";
import IST from "../../../components/proteccion/IST";
import "./FacturacionElectronica.css";
import Swal from 'sweetalert2';

interface Servicio {
  descripcion: string;
  cantidad: number;
  precio: number;
  subtotal: number;
  duracion?: number; // Opcional para evitar errores en carga manual
  veterinario?: string; // Opcional para evitar errores en carga manual
}

interface Cita {
  id: number;
  codigo: string;
  fecha: string;
  hora: string;
  totalCita: number;
  abonoInicial: number;
}

interface MedioPagoOption {
  id: number;
  nombre: string;
}

function FacturacionElectronica() {
  const [minimizado, setMinimizado] = useState(false);
  const [tipoComprobante, setTipoComprobante] = useState("BOLETA");
  const [cliente, setCliente] = useState("");
  const [documento, setDocumento] = useState("");
  const [clienteId, setClienteId] = useState(0);
  const [servicio, setServicio] = useState("");
  const [cantidad, setCantidad] = useState(1);
  const [precio, setPrecio] = useState(0);
  const [buscarCodigo, setBuscarCodigo] = useState("");
  const [servicios, setServicios] = useState<Servicio[]>([]);
  const [citasCliente, setCitasCliente] = useState<Cita[]>([]);
  const [totalAnticipio, setTotalAnticipio] = useState(0);
  const [agendaId, setAgendaId] = useState(0);
  const [comprobanteEmitido, setComprobanteEmitido] = useState(false);
  const [mediosPago, setMediosPago] = useState<MedioPagoOption[]>([]);
  const [registrarPagoEnCaja, setRegistrarPagoEnCaja] = useState(false);
  const [medioPagoId, setMedioPagoId] = useState("");
  const [montoPagado, setMontoPagado] = useState("");

  useEffect(() => {
    IST.get("/medios-pago")
      .then((response) => setMediosPago(response.data || []))
      .catch(() => setMediosPago([]));
  }, []);

  // 🔥 BUSCAR CLIENTE
  // 🛠 CORREGIDO: antes esto llamaba con fetch() directo a
  // "https://sistema-veterinaria.onrender.com" (el backend en la nube),
  // mientras que el resto del sistema (IST) usa tu backend local.
  // Por eso nunca encontraba al cliente: estaba buscando en otra base de datos.
  // Ahora usa IST, igual que Inventario/Proveedores/Agenda, sin cambiar
  // ninguna otra parte de la lógica ni de las validaciones.
  const buscarCliente = async (doc: string) => {
    setDocumento(doc);

    // 🔥 VALIDAR DNI/RUC
    if (tipoComprobante === "BOLETA") {
      if (doc.length > 0 && doc.length !== 8) {
        setCliente("");
        setClienteId(0);
        setCitasCliente([]);
        return;
      }
    }

    if (tipoComprobante === "FACTURA") {
      if (doc.length > 0 && doc.length !== 11) {
        setCliente("");
        setClienteId(0);
        setCitasCliente([]);
        return;
      }
    }

    try {
      const response = await IST.get(`/clientes/documento/${doc}`);
      const clienteData = response.data.data;

      setCliente(clienteData.nombre);
      setClienteId(clienteData.id);

      // 🔥 CITAS DEL CLIENTE
      try {
        const citasResponse = await IST.get(`/agenda/cliente/${clienteData.id}`);
        setCitasCliente(citasResponse.data.data || []);
      } catch {
        // Si falla solo la consulta de citas, no borramos el cliente ya encontrado
        setCitasCliente([]);
      }
    } catch (error: any) {
      setCliente("");
      setClienteId(0);
      setCitasCliente([]);

      // Un 404 (cliente no existe con ese documento) es normal mientras se
      // escribe o si el documento no está registrado: no mostramos error.
      // Cualquier otro problema (servidor caído, etc.) sí se avisa.
      if (error?.response?.status && error.response.status !== 404) {
        Swal.fire({
          title: "Error desconocido",
          text: "Refresque la página por favor",
          icon: "error"
        });
      }
    }
  };

  // 🔥 AGREGAR SERVICIO MANUAL
  const agregarServicio = () => {
    if (!servicio) {
      Swal.fire({
        title: "Alerta",
        text: "Debe ingresar una descripción",
        icon: "warning"
      });
      return;
    }

    if (precio <= 0) {
      Swal.fire({
        title: "Alerta",
        text: "Debe ingresar un precio válido",
        icon: "warning"
      });
      return;
    }

    if (cantidad <= 0) {
      Swal.fire({
        title: "Alerta",
        text: "Debe ingresar una cantidad válida",
        icon: "warning"
      });
      return;
    }

    const nuevoServicio: Servicio = {
      descripcion: servicio,
      cantidad,
      precio,
      subtotal: cantidad * precio,
      duracion: 0, // Se inicializa para evitar errores en el mapeo del PDF
      veterinario: "N/A"
    };

    setServicios([...servicios, nuevoServicio]);
    setServicio("");
    setCantidad(1);
    setPrecio(0);
  };

  // 🔥 AGREGAR DESDE CITA
  // 🛠 CORREGIDO: igual que arriba, usaba fetch() directo a Render.
  const agregarDesdeCita = async (cita: Cita) => {
    try {
      const yaExiste = servicios.some((s) =>
        s.descripcion.startsWith(`Cita ${cita.codigo}`) || s.descripcion.includes(`(Cita ${cita.codigo})`)
      );

      if (yaExiste) {
        Swal.fire({
        title: "Alerta",
        text: "La cita ya fue agregada",
        icon: "warning"
      });
        return;
      }

      const response = await IST.get(`/agenda/${cita.id}/servicios`);
      const result = response.data;
      const listaServicios = result.data || [];

      if (listaServicios.length === 0) {
        Swal.fire({
          title: "Alerta",
          text: "la cita no tiene servicios",
          icon: "warning"
        });
        return;
      }
     

      const nuevosServicios: Servicio[] = listaServicios.map((srv: any) => ({
        descripcion: `${srv.descripcion} (Cita ${cita.codigo})`,
        cantidad: Number(srv.cantidad),
        precio: Number(srv.valorServicio),
        subtotal: Number(srv.subtotal),
        duracion: Number(srv.duracionMin || 0),
        veterinario: srv.nombreVeterinario || "No asignado",
      }));

      setAgendaId(cita.id);

      // Descontar abono inicial si existe
     // Guardar el adelanto para enviarlo al comprobante
setTotalAnticipio(Number(cita.abonoInicial || 0));

      setServicios((prev) => [...prev, ...nuevosServicios]);
    } catch (error) {
      Swal.fire({
        title: "Error",
        text: "al obtener los servicios. Refresque la página",
        icon: "warning"
      });
    }
  };

  // 🔥 ELIMINAR
const eliminarServicio = (index: number) => {

  const nuevosServicios =
    servicios.filter((_, i) => i !== index);

  setServicios(nuevosServicios);

  // Si ya no quedan servicios,
  // limpiar también el abono
  if (nuevosServicios.length === 0) {
    setTotalAnticipio(0);
    setAgendaId(0);
  }
};

  // 🔥 BUSCADOR
  const citasFiltradas = useMemo(() => {
    return citasCliente.filter((c) =>
      c.codigo.toLowerCase().includes(buscarCodigo.toLowerCase())
    );
  }, [citasCliente, buscarCodigo]);

  // 🔥 TOTALES
 // Los precios (s.precio) son el precio FINAL que paga el cliente (con IGV incluido).
 const subtotalServicios = servicios.reduce(
  (acc, s) => acc + s.subtotal,
  0
);

const total = subtotalServicios;    // Σ líneas con IGV = monto final
const totalGravada = total / 1.18;  // base imponible (sin IGV)
const igv = totalGravada * 0.18;    // IGV (18%)
const montoPendiente = Math.max(0, total - totalAnticipio);

  // 🔥 GUARDAR
  // 🛠 CORREGIDO: también apuntaba a Render con fetch() directo.
  const guardarComprobante = async () => {
  try {

const montoRecibido = Number(montoPagado || montoPendiente);
if (registrarPagoEnCaja && !medioPagoId) {
  Swal.fire("Seleccione el medio de pago", "Elija efectivo, Yape, Plin, transferencia u otro medio registrado.", "warning");
  return;
}
if (registrarPagoEnCaja && (montoRecibido <= 0 || montoRecibido > montoPendiente)) {
  Swal.fire("Monto de pago inválido", `El pago debe estar entre S/ 0.01 y S/ ${montoPendiente.toFixed(2)}.`, "warning");
  return;
}

// Fecha LOCAL de Perú (UTC-5): toISOString() cambia de día a las 19:00
// y hacía que NUBEFACT rechazara el comprobante por "fecha mayor a HOY".
const ahora = new Date();
const fechaLocal = `${ahora.getFullYear()}-${String(ahora.getMonth() + 1).padStart(2, "0")}-${String(ahora.getDate()).padStart(2, "0")}`;

const request = {
  clienteId: clienteId,
  agendaId: agendaId, // luego cambiaremos esto por la agenda real
  tipoComprobanteId: tipoComprobante === "FACTURA" ? 1 : 2,

  fechaEmision: fechaLocal,
  fechaVencimiento: fechaLocal,

  tipoMonedaId: 1,

  totalGravada: totalGravada,
  totalInafecta: 0,
  totalExonerada: 0,
  totalIGV: igv,
  totalGratuita: 0,
  totalOtrosCargos: 0,
  total: total,

  tipoPercepcionId: null,
  percepcionBaseImponible: 0,
  totalPercepcion: 0,
  totalIncluidoPercepcion: 0,

  observaciones: "",
  codigoUnico: "",
  condicionesPago: registrarPagoEnCaja ? "CONTADO" : "",
  nubecontTipoVentaCodigo: "",

  totalAnticipio: totalAnticipio,
  medioPagoId: registrarPagoEnCaja ? Number(medioPagoId) : null,
  pagoRecibido: registrarPagoEnCaja,
  montoPagado: registrarPagoEnCaja ? montoRecibido : 0,

  detalles: servicios.map((s, index) => ({
    tipoUnidadMedidaId: 1,
    itemId: index + 1,
    descripcion: s.descripcion,
    cantidad: s.cantidad,
    valorUnitario: s.precio / 1.18, // precio sin IGV
    precioUnitario: s.precio,       // precio con IGV (valorUnitario * 1.18)
    descuento: 0,
    subtotal: s.subtotal / 1.18,    // valor de venta (sin IGV)
    tipoIgvId: 1,
    igv: (s.subtotal / 1.18) * 0.18,
    impuestosBolsas: 0,
    total: s.subtotal               // subtotal línea con IGV (precio * cantidad)
  }))
};
    let respuestaSunat: any = null;
    try {
      respuestaSunat = (await IST.post("/comprobantes/generar", request)).data;
    } catch (postError: any) {
      Swal.fire({
        title: "Error",
        text: postError?.response?.data?.error || "No se pudo generar el comprobante",
        icon: "error"
      });
      return;
    }

    // El backend responde {estado: "ACEPTADA" | "PENDIENTE" | "RECHAZADA", ...}
    const estado = respuestaSunat?.estado || "DESCONOCIDO";

    if (estado === "ACEPTADA") {
      Swal.fire({
        title: "Comprobante aceptado por SUNAT",
        html: `Comprobante generado correctamente.`,
        icon: "success"
      });
    } else if (estado === "PENDIENTE") {
      Swal.fire({
        title: "Comprobante pendiente de SUNAT",
        html: `El comprobante fue emitido y enviado a SUNAT. La aceptación se confirmará en unos minutos.`,
        icon: "info"
      });
    } else {
      Swal.fire({
        title: "Comprobante rechazado por SUNAT",
        html: `${respuestaSunat?.sunat_description || respuestaSunat?.mensaje || "Ver el log del backend"}${respuestaSunat?.pago_registrado_en_caja ? "<br/><br/>El pago que marcaste sí quedó registrado en Caja. No lo vuelvas a marcar como recibido al reintentar." : ""}`,
        icon: "error"
      });
      if (respuestaSunat?.pago_registrado_en_caja) {
        setRegistrarPagoEnCaja(false);
        setMedioPagoId("");
        setMontoPagado("");
      }
      return;
    }

    setServicios([]);

setServicio("");
setCantidad(1);
setPrecio(0);

setBuscarCodigo("");

setCliente("");
setDocumento("");
setClienteId(0);

setCitasCliente([]);

setAgendaId(0);

setTotalAnticipio(0);
setRegistrarPagoEnCaja(false);
setMedioPagoId("");
setMontoPagado("");
setComprobanteEmitido(true);

  } catch (error) {
    Swal.fire({
        title: "Error desconocido",
        text: "Refresque la página por favor",
        icon: "error"
      });
  }
};

  // 🔥 PDF CORREGIDO
  const generarPDF = () => {
    if (servicios.length === 0) {
      Swal.fire({
        title: "Alerta",
        text: "No hay servicios",
        icon: "warning"
      });
      return;
    }

    const doc = new jsPDF();
    doc.setFontSize(18);
    doc.text("VETERINARIA MANADA WOOF", 14, 20);

    doc.setFontSize(12);
    doc.text(`Cliente: ${cliente}`, 14, 35);
    doc.text(`Documento: ${documento}`, 14, 43);
    doc.text(`Tipo: ${tipoComprobante}`, 14, 51);

    autoTable(doc, {
      startY: 65,
      head: [["Descripción", "Cant.", "Precio Unit.", "Subtotal"]],
      body: servicios.map((s) => [
        s.descripcion,
        s.cantidad,
        `S/ ${s.precio.toFixed(2)}`,
        `S/ ${s.subtotal.toFixed(2)}`,
      ]),
    });

    const finalY = (doc as any).lastAutoTable.finalY + 15;

    doc.text(`Subtotal (sin IGV): S/ ${totalGravada.toFixed(2)}`, 14, finalY);
    doc.text(`IGV (18%): S/ ${igv.toFixed(2)}`, 14, finalY + 10);
    doc.text(`TOTAL: S/ ${total.toFixed(2)}`, 14, finalY + 20);

    doc.save(`comprobante_${tipoComprobante.toLowerCase()}_${documento}.pdf`);
  };

  return (
    <div id="facturacion">
      <Br_administrativa onMinimizeChange={setMinimizado} />

      <main className={minimizado ? "minimize" : ""}>
        <section className="facturacion-container">
          <div className="header-factura">
            <h2>📄 Facturación Electrónica</h2>
          </div>

          <div className="factura-card">
            <div className="form-grid">
              <div>
                <label>Tipo comprobante</label>
                <select
                  value={tipoComprobante}
                  onChange={(e) => setTipoComprobante(e.target.value)}
                >
                  <option value="BOLETA">Boleta</option>
                  <option value="FACTURA">Factura</option>
                </select>
              </div>

              <div>
                <label>Serie</label>
                <input
                  type="text"
                  value={tipoComprobante === "FACTURA" ? "FFF1" : "BBB1"}
                  disabled
                />
              </div>

              <div>
                <label>{tipoComprobante === "FACTURA" ? "RUC" : "DNI"}</label>
                <input
                  type="text"
                  value={documento}
                  onChange={(e) => buscarCliente(e.target.value)}
                />
              </div>

              <div>
                <label>Cliente</label>
                <input type="text" value={cliente} readOnly />
              </div>
            </div>

            {/* 🔥 BUSCADOR */}
            <div style={{ marginTop: "20px" }}>
              <input
                type="text"
                placeholder="Buscar cita..."
                value={buscarCodigo}
                onChange={(e) => setBuscarCodigo(e.target.value)}
              />
            </div>

            {/* 🔥 CITAS */}
            {citasFiltradas.length > 0 && (
              <div
                style={{
                  marginTop: "25px",
                  maxHeight: "300px",
                  overflowY: "auto",
                }}
              >
                <h3>📅 Citas del Cliente</h3>

                <table className="tabla-servicios">
                  <thead>
                    <tr>
                      <th>Código</th>
                      <th>Fecha</th>
                      <th>Hora</th>
                      <th>Total</th>
                      <th>Abono</th>
                      <th>Pendiente</th>
                      <th>Acción</th>
                    </tr>
                  </thead>
                   
                  <tbody>
                    {citasFiltradas.map((cita) => {
                      const pendiente =
                        Number(cita.totalCita || 0) -
                        Number(cita.abonoInicial || 0);

                      return (
                        <tr key={cita.id}>
                          <td>{cita.codigo}</td>
                          <td>{cita.fecha}</td>
                          <td>{cita.hora}</td>
                          <td>
                            S/ {Number(cita.totalCita || 0).toFixed(2)}
                          </td>
                          <td>
                            S/ {Number(cita.abonoInicial || 0).toFixed(2)}
                          </td>
                          <td>S/ {pendiente.toFixed(2)}</td>
                          <td>
                            <button className="btn-agregar" onClick={() => agregarDesdeCita(cita)}>
                              ➕ Agregar
                            </button>
                          </td>
                        </tr>
                      );
                    })}
                  </tbody>
                  
                </table>
              </div>
            )}

            <hr />

            <h3>🛠 Servicios</h3>

            <div className="servicio-grid">
              <input
                type="text"
                placeholder="Descripción"
                value={servicio}
                onChange={(e) => setServicio(e.target.value)}
              />

              <input
                type="number"
                placeholder="Cantidad"
                value={cantidad}
                onChange={(e) => setCantidad(Number(e.target.value))}
              />

              <input
                type="number"
                placeholder="Precio"
                value={precio}
                onChange={(e) => setPrecio(Number(e.target.value))}
              />

              <button className="btn-agregar" onClick={agregarServicio}>➕ Agregar</button>
            </div>

           <table className="tabla-servicios">
  <thead>
    <tr>
      <th>Descripción</th>
      <th>Cantidad</th>
      <th>Precio</th>
      <th>Subtotal</th>
      <th>Acción</th>
    </tr>
  </thead>

  <tbody>
    {servicios.map((s, index) => (
      <tr key={index}>
        <td>{s.descripcion}</td>
        <td>{s.cantidad}</td>
        <td>S/ {s.precio.toFixed(2)}</td>
        <td>S/ {s.subtotal.toFixed(2)}</td>
        <td>
          <button
            className="btn-eliminar"
            onClick={() => eliminarServicio(index)}
          >
            🗑
          </button>
        </td>
      </tr>
    ))}
  </tbody>

  <tfoot>
    <tr>
      <td
        colSpan={3}
        style={{
          textAlign: "right",
          fontWeight: "bold"
        }}
      >
        Abono:
      </td>

      <td
        style={{
          fontWeight: "bold",
          color: "green"
        }}
      >
        S/ {totalAnticipio.toFixed(2)}
      </td>

      <td></td>
    </tr>
  </tfoot>
</table>

            <div className="totales">
              <h3>Total Servicios: S/{subtotalServicios.toFixed(2)}</h3>
              <h3>Subtotal (sin IGV): S/{totalGravada.toFixed(2)}</h3>
              <h3>IGV (18%): S/{igv.toFixed(2)}</h3>
              <h2>Total: S/{total.toFixed(2)}</h2>
            </div>

            <section className="caja-pago-comprobante">
              <label className="caja-pago-toggle">
                <input
                  type="checkbox"
                  checked={registrarPagoEnCaja}
                  onChange={(event) => {
                    setRegistrarPagoEnCaja(event.target.checked);
                    setMontoPagado(Math.max(0, total - totalAnticipio).toFixed(2));
                  }}
                />
                <span>El cliente pagó ahora; registrar este ingreso en Caja</span>
              </label>
              {registrarPagoEnCaja && (
                <div className="caja-pago-fields">
                  <label>
                    Medio de pago
                    <select value={medioPagoId} onChange={(event) => setMedioPagoId(event.target.value)} required>
                      <option value="">Seleccione un medio</option>
                      {mediosPago.map((medio) => <option value={medio.id} key={medio.id}>{medio.nombre}</option>)}
                    </select>
                  </label>
                  <label>
                    Monto recibido (S/)
                    <input
                      type="number"
                      min="0.01"
                      max={montoPendiente}
                      step="0.01"
                      value={montoPagado || montoPendiente.toFixed(2)}
                      onChange={(event) => setMontoPagado(event.target.value)}
                    />
                    <small>Saldo pendiente del comprobante: S/ {montoPendiente.toFixed(2)}</small>
                  </label>
                </div>
              )}
              <p>Si el cliente aún no pagó, deja la casilla desmarcada; la factura no se sumará a Caja.</p>
            </section>

            <div className="acciones">
              <button className="btn-guardar" onClick={guardarComprobante} disabled={comprobanteEmitido}>💾 Guardar comprobante</button>

              
            </div>
          </div>
        </section>
      </main>
    </div>
  );
}

export default FacturacionElectronica;
