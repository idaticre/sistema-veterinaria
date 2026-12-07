package com.vet.manadawoof.service.impl;

import com.google.api.client.googleapis.javanet.GoogleNetHttpTransport;
import com.google.api.client.http.FileContent;
import com.google.api.client.json.gson.GsonFactory;
import com.google.api.services.drive.Drive;
import com.google.api.services.drive.DriveScopes;
import com.google.auth.http.HttpCredentialsAdapter;
import com.google.auth.oauth2.GoogleCredentials;
import com.vet.manadawoof.entity.RespaldoBdEntity;
import com.vet.manadawoof.repository.RespaldoBdRepository;
import com.vet.manadawoof.service.BackupService;
import java.io.FileInputStream;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.security.MessageDigest;
import java.time.Instant;
import java.time.LocalDateTime;
import java.time.format.DateTimeFormatter;
import java.time.temporal.ChronoUnit;
import java.util.HexFormat;
import java.util.List;
import java.util.Map;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.zip.ZipEntry;
import java.util.zip.ZipOutputStream;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Service;

@Slf4j
@Service
@RequiredArgsConstructor
public class BackupServiceImpl implements BackupService {

    private final RespaldoBdRepository respaldoBdRepository;

    private final AtomicBoolean enEjecucion = new AtomicBoolean(false);

    @Value("${backup.mysqldump.path}")
    private String mysqldumpPath;

    @Value("${backup.db.host}")
    private String dbHost;

    @Value("${backup.db.name}")
    private String dbName;

    @Value("${spring.datasource.username}")
    private String dbUser;

    @Value("${spring.datasource.password}")
    private String dbPassword;

    @Value("${backup.local.dir}")
    private String localDir;

    @Value("${backup.google.credentials.path}")
    private String credentialsPath;

    @Value("${backup.google.folder.id}")
    private String folderId;

    @Value("${backup.retention.dias:30}")
    private int retentionDias;

    @Override
    public List<String> listarDestinos() {
        return List.of("GOOGLE_DRIVE");
    }

    @Override
    public List<RespaldoBdEntity> listarRespaldo() {
        return respaldoBdRepository.findAllByOrderByFechaInicioDesc();
    }

    @Override
    public Map<String, Object> generarRespaldo(String origen) {
        if (!enEjecucion.compareAndSet(false, true)) {
            return Map.of(
                    "estado", "FALLIDO",
                    "mensaje", "Ya existe un respaldo en ejecución"
            );
        }

        LocalDateTime inicio = LocalDateTime.now();
        long inicioMs = System.currentTimeMillis();
        String stamp = inicio.format(DateTimeFormatter.ofPattern("yyyyMMdd_HHmmss"));
        String nombreBase = "vet_manada_woof_" + stamp;
        String nombreZip = nombreBase + ".zip";

        Path directorio = Paths.get(localDir);
        Path archivoSql = directorio.resolve(nombreBase + ".sql");
        Path archivoZip = directorio.resolve(nombreBase + ".zip");
        Path archivoCnf = directorio.resolve("mysqldump_" + stamp + ".cnf");

        RespaldoBdEntity registro = null;

        try {
            Files.createDirectories(directorio);

            registro = RespaldoBdEntity.builder()
                    .codigo(generarCodigo())
                    .fechaInicio(inicio)
                    .modo("REMOTO")
                    .hostMysql(dbHost)
                    .baseDatos(dbName)
                    .nombreArchivo(nombreZip)
                    .rutaLocal(archivoZip.toAbsolutePath().toString())
                    .estado("EN_PROCESO")
                    .observacion("Origen: " + origen)
                    .build();
            registro = respaldoBdRepository.save(registro);

            // 1) mysqldump usando un archivo de opciones temporal para no exponer
            //    la contraseña en la lista de procesos de Windows.
            Files.writeString(
                    archivoCnf,
                    "[client]\nuser=" + dbUser + "\npassword=" + dbPassword + "\n",
                    StandardCharsets.UTF_8
            );

            ProcessBuilder pb = new ProcessBuilder(
                    mysqldumpPath,
                    "--defaults-extra-file=" + archivoCnf.toAbsolutePath(),
                    "--host=" + dbHost,
                    "--single-transaction",
                    "--no-tablespaces",
                    "--quick",
                    "--routines",
                    "--triggers",
                    "--events",
                    "--default-character-set=utf8mb4",
                    dbName
            ).redirectErrorStream(true).redirectOutput(archivoSql.toFile());

            Process proceso = pb.start();
            int codigoSalida = proceso.waitFor();

            if (codigoSalida != 0) {
                String salida = Files.exists(archivoSql)
                        ? Files.readString(archivoSql, StandardCharsets.UTF_8)
                        : "(sin salida)";
                throw new RuntimeException(
                        "mysqldump falló (código " + codigoSalida + "): " + truncar(salida));
            }

            if (!Files.exists(archivoSql) || Files.size(archivoSql) == 0) {
                throw new RuntimeException("El archivo SQL generado está vacío");
            }

            // 2) Comprimir el SQL a ZIP
            try (ZipOutputStream zos = new ZipOutputStream(Files.newOutputStream(archivoZip))) {
                zos.putNextEntry(new ZipEntry(archivoSql.getFileName().toString()));
                Files.copy(archivoSql, zos);
                zos.closeEntry();
            }

            long tamanoBytes = Files.size(archivoZip);
            String hashSha256 = HexFormat.of().formatHex(
                    MessageDigest.getInstance("SHA-256").digest(Files.readAllBytes(archivoZip))
            );

            // 3) Subir a Google Drive
            Drive drive = construirDrive();
            com.google.api.services.drive.model.File metadata =
                    new com.google.api.services.drive.model.File();
            metadata.setName(nombreZip);
            metadata.setParents(List.of(folderId));

            FileContent contenido = new FileContent("application/zip", archivoZip.toFile());
            com.google.api.services.drive.model.File subido = drive.files()
                    .create(metadata, contenido)
                    .setFields("id,name,webViewLink")
                    .execute();

            String enlace = subido.getWebViewLink() != null
                    ? subido.getWebViewLink()
                    : "https://drive.google.com/file/d/" + subido.getId() + "/view";

            // 4) Retención: borrar copias antiguas en la carpeta de Drive
            aplicarRetencion(drive);

            // 5) Registrar resultado
            registro.setFechaFin(LocalDateTime.now());
            registro.setDuracionSegundos((int) ((System.currentTimeMillis() - inicioMs) / 1000));
            registro.setTamanoBytes(tamanoBytes);
            registro.setHashSha256(hashSha256);
            registro.setRutaNube(enlace);
            registro.setEstado("EXITOSO");
            registro.setObservacion(truncar(
                    "Subido a Google Drive. fileId=" + subido.getId() + " origen=" + origen));
            respaldoBdRepository.save(registro);

            Files.deleteIfExists(archivoSql);
            Files.deleteIfExists(archivoZip);

            log.info("Respaldo {} generado y subido a Google Drive ({})",
                    registro.getCodigo(), nombreZip);

            return Map.of(
                    "estado", "EXITOSO",
                    "mensaje", "Respaldo generado y subido a Google Drive",
                    "id", registro.getId(),
                    "codigo", registro.getCodigo(),
                    "archivo", nombreZip,
                    "tamano_bytes", tamanoBytes,
                    "hash_sha256", hashSha256,
                    "enlace", enlace
            );

        } catch (Exception e) {
            String mensaje = e.getMessage() == null ? e.toString() : e.getMessage();
            log.error("Error al generar respaldo: {}", mensaje, e);

            if (registro != null) {
                registro.setFechaFin(LocalDateTime.now());
                registro.setDuracionSegundos((int) ((System.currentTimeMillis() - inicioMs) / 1000));
                registro.setEstado("FALLIDO");
                registro.setObservacion(truncar(mensaje));
                respaldoBdRepository.save(registro);

                return Map.of(
                        "estado", "FALLIDO",
                        "mensaje", truncar(mensaje),
                        "id", registro.getId(),
                        "codigo", registro.getCodigo()
                );
            }

            return Map.of("estado", "FALLIDO", "mensaje", truncar(mensaje));

        } finally {
            try {
                Files.deleteIfExists(archivoCnf);
            } catch (Exception ignorado) {
                log.warn("No se pudo borrar el archivo temporal de credenciales");
            }
            enEjecucion.set(false);
        }
    }

    private String generarCodigo() {
        RespaldoBdEntity ultimo = respaldoBdRepository.findTopByOrderByIdDesc();
        long siguiente = ultimo == null || ultimo.getId() == null ? 1L : ultimo.getId() + 1L;
        return String.format("RES-%06d", siguiente);
    }

    private Drive construirDrive() throws Exception {
        GoogleCredentials credentials;
        try (FileInputStream entrada = new FileInputStream(credentialsPath)) {
            credentials = GoogleCredentials.fromStream(entrada)
                    .createScoped(List.of(DriveScopes.DRIVE));
        }

        return new Drive.Builder(
                GoogleNetHttpTransport.newTrustedTransport(),
                GsonFactory.getDefaultInstance(),
                new HttpCredentialsAdapter(credentials)
        ).setApplicationName("VetManadaWoof").build();
    }

    private void aplicarRetencion(Drive drive) {
        try {
            if (retentionDias <= 0) {
                return;
            }
            String corte = Instant.now().minus(retentionDias, ChronoUnit.DAYS).toString();
            String query = "'" + folderId + "' in parents and trashed = false"
                    + " and name contains 'vet_manada_woof_'"
                    + " and createdTime < '" + corte + "'";

            var lista = drive.files().list()
                    .setQ(query)
                    .setFields("files(id,name,createdTime)")
                    .execute();

            for (var archivo : lista.getFiles()) {
                drive.files().delete(archivo.getId()).execute();
                log.info("Respaldo antiguo eliminado de Google Drive: {}", archivo.getName());
            }
        } catch (Exception e) {
            log.warn("No se pudo aplicar la retención en Google Drive: {}", e.getMessage());
        }
    }

    private String truncar(String texto) {
        if (texto == null) {
            return "";
        }
        return texto.length() > 1000 ? texto.substring(0, 1000) : texto;
    }
}
