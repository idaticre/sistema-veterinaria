package com.vet.manadawoof.controller;

import com.vet.manadawoof.entity.RespaldoBdEntity;
import com.vet.manadawoof.service.BackupService;
import java.util.List;
import java.util.Map;
import lombok.RequiredArgsConstructor;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

@RestController
@RequestMapping("/api/backup")
@RequiredArgsConstructor
public class BackupController {

    private final BackupService backupService;

    /** POST /api/backup/generar → genera el respaldo y lo sube a Google Drive */
    @PostMapping("/generar")
    public ResponseEntity<Map<String, Object>> generar() {
        Map<String, Object> resultado = backupService.generarRespaldo("MANUAL");
        if ("EXITOSO".equals(resultado.get("estado"))) {
            return ResponseEntity.ok(resultado);
        }
        return ResponseEntity.status(HttpStatus.INTERNAL_SERVER_ERROR).body(resultado);
    }

    /** GET /api/backup/listar → historial de respaldos */
    @GetMapping("/listar")
    public ResponseEntity<List<RespaldoBdEntity>> listar() {
        return ResponseEntity.ok(backupService.listarRespaldo());
    }

    /** GET /api/backup/destinos → destinos disponibles (para el desplegable de la web) */
    @GetMapping("/destinos")
    public ResponseEntity<List<String>> destinos() {
        return ResponseEntity.ok(backupService.listarDestinos());
    }
}
