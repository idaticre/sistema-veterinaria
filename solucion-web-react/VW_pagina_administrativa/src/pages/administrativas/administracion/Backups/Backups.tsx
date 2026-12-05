import { useEffect, useState } from 'react';
import Br_administrativa from '../../../../components/barra_administrativa/Br_administrativa';
import IST from '../../../../components/proteccion/IST';
import Swal from 'sweetalert2';
import './backups.css';

interface Respaldo {
  id: number;
  codigo: string;
  fechaInicio: string;
  fechaFin: string | null;
  duracionSegundos: number | null;
  modo: string;
  hostMysql: string;
  baseDatos: string;
  nombreArchivo: string;
  rutaLocal: string;
  rutaNube: string | null;
  tamanoBytes: number | null;
  hashSha256: string | null;
  estado: string;
  observacion: string | null;
  fechaRegistro: string;
}

interface ResultadoGeneracion {
  estado: string;
  mensaje: string;
  codigo?: string;
  archivo?: string;
  tamano_bytes?: number;
  hash_sha256?: string;
  enlace?: string;
}

function formatearFecha(fecha: string | null): string {
  if (!fecha) return '—';
  const d = new Date(fecha);
  if (isNaN(d.getTime())) return fecha;
  const pad = (n: number) => String(n).padStart(2, '0');
  return `${pad(d.getDate())}/${pad(d.getMonth() + 1)}/${d.getFullYear()} ${pad(d.getHours())}:${pad(d.getMinutes())}:${pad(d.getSeconds())}`;
}

function formatearTamano(bytes: number | null): string {
  if (bytes === null) return '—';
  if (bytes < 1024) return `${bytes} B`;
  if (bytes < 1024 * 1024) return `${(bytes / 1024).toFixed(1)} KB`;
  return `${(bytes / (1024 * 1024)).toFixed(2)} MB`;
}

function Backups() {
  const [minimizado, setMinimizado] = useState(false);
  const [respaldos, setRespaldos] = useState<Respaldo[]>([]);
  const [destinos, setDestinos] = useState<string[]>([]);
  const [destino, setDestino] = useState('GOOGLE_DRIVE');
  const [generando, setGenerando] = useState(false);
  const [cargando, setCargando] = useState(true);

  const cargarHistorial = () => {
    setCargando(true);
    IST.get('/backup/listar')
      .then((res) => {
        setRespaldos(Array.isArray(res.data) ? res.data : []);
      })
      .catch(() => {
        Swal.fire({ title: 'Error', text: 'No se pudo cargar el historial de respaldos.', icon: 'error' });
      })
      .finally(() => setCargando(false));
  };

  useEffect(() => {
    IST.get('/backup/destinos')
      .then((res) => {
        const lista: string[] = Array.isArray(res.data) ? res.data : [];
        setDestinos(lista);
        if (lista.length > 0) setDestino(lista[0]);
      })
      .catch(() => setDestinos(['GOOGLE_DRIVE']));
    cargarHistorial();
  }, []);

  const generarRespaldo = async () => {
    const confirmacion = await Swal.fire({
      title: 'Generar respaldo',
      text: `Se creará una copia de la base de datos vet_manada_woof en ${destino}.`,
      icon: 'question',
      showCancelButton: true,
      confirmButtonText: 'Sí, generar', 
      cancelButtonText: 'Cancelar',
    });

    if (!confirmacion.isConfirmed) return;

    setGenerando(true);
    try {
      const res = await IST.post<ResultadoGeneracion>('/backup/generar', { destino });
      if (res.data.estado === 'EXITOSO') {
        await Swal.fire({
          title: 'Respaldo generado',
          html: `<b>Código:</b> ${res.data.codigo ?? ''}<br/>
                 <b>Archivo:</b> ${res.data.archivo ?? ''}<br/>
                 <b>Tamaño:</b> ${formatearTamano(res.data.tamano_bytes ?? null)}`,
          icon: 'success',
        });
        cargarHistorial();
      } else {
        Swal.fire({ title: 'No se pudo generar', text: res.data.mensaje, icon: 'error' });
      }
    } catch (err: any) {
      const mensaje = err?.response?.data?.mensaje || err?.message || 'Error desconocido';
      Swal.fire({ title: 'No se pudo generar', text: mensaje, icon: 'error' });
    } finally {
      setGenerando(false);
    }
  };

  return (
    <>
      <div id="backups">
        <Br_administrativa onMinimizeChange={setMinimizado} />
        <main className={minimizado ? 'minimize' : ''}>
          <section id="lst_backups">
            <div id="encabezado">
              <h2>Respaldos de base de datos</h2>
            </div>

            <div id="barra_acciones">
              <div className="grupo-destino">
                <label htmlFor="destino">Destino</label>
                <select
                  id="destino"
                  value={destino}
                  onChange={(e) => setDestino(e.target.value)}
                >
                  {(destinos.length > 0 ? destinos : ['GOOGLE_DRIVE']).map((d) => (
                    <option key={d} value={d}>{d}</option>
                  ))}
                </select>
              </div>
              <button
                id="btn_generar"
                onClick={generarRespaldo}
                disabled={generando}
              >
                <i className="fa-solid fa-cloud-arrow-up"></i>
                {generando ? ' Generando...' : ' Generar respaldo ahora'}
              </button>
              <button id="btn_actualizar" onClick={cargarHistorial} disabled={cargando}>
                <i className="fa-solid fa-rotate-right"></i> Actualizar
              </button>
              <span className="nota-programacion">
                Programado: lunes 2:00 AM (hora Lima) · Retención: 30 días
              </span>
            </div>

            <div id="lista_backups">
              <table>
                <thead>
                  <tr>
                    <th>Código</th>
                    <th>Fecha inicio</th>
                    <th>Estado</th>
                    <th>Archivo</th>
                    <th>Tamaño</th>
                    <th>Duración</th>
                    <th>Destino</th>
                    <th>Enlace</th>
                  </tr>
                </thead>
                <tbody>
                  {cargando ? (
                    <tr><td colSpan={8} className="celda-vacia">Cargando...</td></tr>
                  ) : respaldos.length === 0 ? (
                    <tr><td colSpan={8} className="celda-vacia">Aún no hay respaldos registrados.</td></tr>
                  ) : (
                    respaldos.map((r) => (
                      <tr key={r.id}>
                        <td>{r.codigo}</td>
                        <td>{formatearFecha(r.fechaInicio)}</td>
                        <td>
                          <span className={`estado ${r.estado.toLowerCase()}`}>
                            {r.estado}
                          </span>
                        </td>
                        <td className="archivo">{r.nombreArchivo}</td>
                        <td>{formatearTamano(r.tamanoBytes)}</td>
                        <td>{r.duracionSegundos !== null ? `${r.duracionSegundos} s` : '—'}</td>
                        <td>{r.modo}</td>
                        <td>
                          {r.rutaNube ? (
                            <a href={r.rutaNube} target="_blank" rel="noreferrer">Abrir en Drive</a>
                          ) : (
                            <span title={r.observacion ?? ''}>—</span>
                          )}
                        </td>
                      </tr>
                    ))
                  )}
                </tbody>
              </table>
            </div>
          </section>
        </main>
      </div>
    </>
  );
}

export default Backups;
