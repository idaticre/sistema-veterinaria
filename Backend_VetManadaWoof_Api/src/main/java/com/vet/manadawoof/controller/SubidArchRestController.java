package com.vet.manadawoof.controller;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.multipart.MultipartFile;

import java.io.File;
import java.util.List;

@RestController
@RequestMapping("/api/archivos")
public class SubidArchRestController {

    @Value("${app.upload.dir:C:/Users/edgar/Desktop/archivos/}")
    private String uploadDir;

    @Value("${app.public-base-url:http://localhost:8088}")
    private String publicBaseUrl;

    private String getBaseDir() {
        return uploadDir.endsWith("/") || uploadDir.endsWith("\\") ? uploadDir : uploadDir + "/";
    }

    private String getMultimediaDir() {
        return getBaseDir() + "multimedia/";
    }

    private String getDocumentosDir() {
        return getBaseDir() + "documentos/";
    }

    // Ruta final: POST /api/archivos/subir
    @PostMapping("/subir")
    public ResponseEntity<String> subirArchivo(
            @RequestParam("file") MultipartFile file,
            @RequestParam(required = false) String nombreExistente,
            @RequestParam(required = false) String nombreMascota) {

        try {
            if (file.isEmpty()) {
                return ResponseEntity.badRequest().body("El archivo está vacío");
            }

            String originalName = file.getOriginalFilename();
            if (originalName == null || !originalName.contains(".")) {
                return ResponseEntity.badRequest().body("Archivo inválido");
            }

            // Validar tamaño
            if (file.getSize() > 10_000_000) {
                return ResponseEntity.badRequest().body("Archivo demasiado grande (máx. 10MB)");
            }

            // Extensión
            String extension = originalName.substring(originalName.lastIndexOf(".")).toLowerCase();

            List<String> permitidos = List.of(".jpg", ".jpeg", ".png", ".mp4", ".pdf", ".docx");
            if (!permitidos.contains(extension)) {
                return ResponseEntity.badRequest().body("Tipo de archivo no permitido");
            }

            // Detectar multimedia
            String contentType = file.getContentType();
            boolean esMultimedia = contentType != null &&
                    (contentType.startsWith("image/") || contentType.startsWith("video/"));

            String folder = esMultimedia ? getMultimediaDir() : getDocumentosDir();

            // Crear carpeta
            File directory = new File(folder);
            if (!directory.exists()) directory.mkdirs();

            String nombreFinal;
            if (nombreExistente != null && !nombreExistente.isEmpty()) {
                // Usar nombre existente para reemplazar
                nombreFinal = nombreExistente;
            } else {
                // Limpiar y generar timestamp
                String limpio = (nombreMascota != null ? nombreMascota : "archivo").replaceAll("[^a-zA-Z0-9_-]", "");
                String fecha = java.time.LocalDateTime.now()
                        .format(java.time.format.DateTimeFormatter.ofPattern("yyyyMMdd_HHmmss"));
                nombreFinal = limpio + "_" + fecha + extension;
            }

            File destino = new File(folder + nombreFinal);
            file.transferTo(destino); // sobrescribe si existe

            String normalizedBase = publicBaseUrl != null ? publicBaseUrl.replaceAll("/$", "") : "";
            String publicUrl = normalizedBase + "/archivos/" + (esMultimedia ? "multimedia/" : "documentos/") + nombreFinal;

            return ResponseEntity.ok(publicUrl);

        } catch (Exception e) {
            return ResponseEntity.status(500).body("Error al subir archivo: " + e.getMessage());
        }
    }

    // Ruta final: POST /api/archivos/eliminar
    @PostMapping("/eliminar")
    public ResponseEntity<String> eliminarArchivo(@RequestParam String nombreArchivo) {
        try {
            if (nombreArchivo == null || nombreArchivo.isEmpty()) {
                return ResponseEntity.badRequest().body("Nombre no válido");
            }

            // Detectar carpeta según extensión
            String folder;
            if (nombreArchivo.matches(".*\\.(jpg|jpeg|png|mp4)$")) {
                folder = getMultimediaDir();
            } else {
                folder = getDocumentosDir();
            }

            File archivo = new File(folder + nombreArchivo);

            if (archivo.exists()) {
                if (archivo.delete()) {
                    return ResponseEntity.ok("Archivo eliminado");
                } else {
                    return ResponseEntity.status(500).body("No se pudo eliminar el archivo");
                }
            } else {
                return ResponseEntity.badRequest().body("El archivo no existe");
            }

        } catch (Exception e) {
            return ResponseEntity.status(500).body("Error: " + e.getMessage());
        }
    }
}