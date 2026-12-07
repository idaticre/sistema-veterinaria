import PaginaInformativa from "./PaginaInformativa";

function Privacidad() {
  return (
    <PaginaInformativa
      titulo="Política de Privacidad"
      parrafos={[
        "Responsable del tratamiento: Manada Woof S.A.C.S., RUC 20613366998. Correo de contacto: idaticre@gmail.com. Aplicación: sistema de gestión veterinaria Manada Woof.",
        "Datos tratados: la aplicación procesa la información operativa de la base de datos del sistema (citas, clientes, mascotas, servicios, comprobantes y configuración). Para el respaldo se genera un volcado lógico de MySQL que se comprime en un archivo ZIP; ese archivo puede contener los datos anteriores.",
        "Permisos solicitados a Google: se solicita el ámbito https://www.googleapis.com/auth/drive y, como parte de las credenciales de la herramienta de desarrollo, https://www.googleapis.com/auth/cloud-platform. Estos permisos se usan exclusivamente para crear archivos de respaldo en una carpeta de Google Drive previamente designada por el usuario y para mantener vigente la autorización desatendida del proceso automático. La aplicación no solicita acceso a Gmail, Contactos, Calendar ni a otros archivos del usuario.",
        "Finalidad: de forma automática y sin intervención del usuario, la aplicación ejecuta mysqldump, comprime el volcado, sube el ZIP a la carpeta designada, registra el resultado en la tabla respaldo_bd y envía avisos por el servicio SMTP del propio sistema. No lee, modifica ni elimina archivos existentes del usuario distintos de los generados por esta aplicación.",
        "Retención y eliminación: los archivos ZIP generados se conservan durante 30 días. Cumplido ese plazo, la aplicación elimina únicamente sus propios ZIP de la carpeta. En la base de datos se conservan metadatos del respaldo (código, fecha, tamaño, hash SHA-256 y enlace) como evidencia del proceso.",
        "Destinatarios: los datos del respaldo permanecen en la cuenta Google Drive del usuario autorizado (idaticre@gmail.com). No se comparten con terceros, no se usan para publicidad, perfilado ni comercialización. Google actúa únicamente como proveedor de almacenamiento.",
        "Seguridad: el tránsito se realiza mediante HTTPS y la API de Drive. El archivo de credenciales se almacena fuera del repositorio de código y se monta como secreto en el servidor. El acceso a la carpeta está limitado a la cuenta autorizada y a esta aplicación.",
        "Derechos del usuario: puede revocar el acceso en cualquier momento desde https://myaccount.google.com/permissions, eliminar la carpeta o los archivos, y solicitar información o eliminación de datos escribiendo a idaticre@gmail.com.",
        "Cambios: esta política puede actualizarse. La versión vigente se publica en esta misma dirección.",
      ]}
    />
  );
}

export default Privacidad;
