import PaginaInformativa from "./PaginaInformativa";

function Terminos() {
  return (
    <PaginaInformativa
      titulo="Condiciones del Servicio"
      parrafos={[
        "Ámbito: estas condiciones regulan el uso del sistema de gestión veterinaria Manada Woof y de su módulo de respaldos automáticos. El responsable es Manada Woof S.A.C.S., con correo de contacto idaticre@gmail.com.",
        "Servicio de respaldo: la aplicación genera copias semanales de la base de datos cada lunes a las 02:00, hora de Lima (America/Lima), y las almacena en una carpeta de Google Drive designada por el usuario. La retención de los archivos es de 30 días.",
        "Uso permitido: el permiso de Google Drive se utiliza únicamente para crear, listar para control de retención y eliminar los archivos ZIP generados por esta aplicación. No se utiliza para explorar, leer, modificar ni eliminar otros archivos del usuario.",
        "Responsabilidades del usuario: mantener vigente la autorización otorgada a la aplicación, conservar el acceso a la cuenta Google autorizada, revisar periódicamente la carpeta de destino y revocar el permiso desde https://myaccount.google.com/permissions cuando deje de utilizar el servicio.",
        "Disponibilidad: el servicio depende del funcionamiento del backend, del servidor MySQL, de la conectividad con Google Drive y de la vigencia de las credenciales. No se garantiza disponibilidad continua ni ejecución si el backend está detenido o las credenciales han sido revocadas.",
        "Propiedad de los datos: los datos de la base de datos y los archivos de respaldo generados son propiedad de Manada Woof S.A.C.S. o del usuario autorizado. La aplicación no reclama derechos sobre ellos ni los utiliza para fines distintos del respaldo.",
        "Prohibiciones: no está permitido usar los permisos concedidos para acceder a otros servicios de Google no declarados, compartir las credenciales, eludir los límites de la API de Google ni utilizar el sistema para fines distintos de la gestión veterinaria y el respaldo de su base de datos.",
        "Terminación: el usuario puede dar por terminado el servicio revocando el acceso. A partir de ese momento la aplicación dejará de subir respaldos; los archivos ya generados permanecerán hasta su eliminación por retención o por acción manual del usuario.",
        "Modificaciones: estas condiciones pueden actualizarse. La versión vigente se publica en esta misma dirección. Para consultas, escribir a idaticre@gmail.com.",
      ]}
    />
  );
}

export default Terminos;
