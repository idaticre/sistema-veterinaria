package com.vet.manadawoof.controller;

import com.vet.manadawoof.entity.NotificacionEntity;
import com.vet.manadawoof.service.NotificacionService;
import java.util.List;
import java.util.Map;
import lombok.RequiredArgsConstructor;
import org.springframework.http.ResponseEntity;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.core.userdetails.UserDetails;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

@RestController
@RequestMapping("/api/notificaciones")
@RequiredArgsConstructor
public class NotificacionController {

    private final NotificacionService notificacionService;

    /** GET /api/notificaciones/mias → notificaciones del usuario logueado */
    @GetMapping("/mias")
    public ResponseEntity<List<NotificacionEntity>> listarMias(
            @AuthenticationPrincipal UserDetails userDetails,
            @RequestParam(required = false) Integer usuarioId) {
        if (usuarioId != null) {
            return ResponseEntity.ok(notificacionService.listarMias(usuarioId));
        }
        return ResponseEntity.ok(notificacionService.listarMiasPorUsername(userDetails.getUsername()));
    }

    /** GET /api/notificaciones/no-leidas → cantidad de no leídas del usuario logueado */
    @GetMapping("/no-leidas")
    public ResponseEntity<Map<String, Long>> contarNoLeidas(
            @AuthenticationPrincipal UserDetails userDetails,
            @RequestParam(required = false) Integer usuarioId) {
        long cantidad = usuarioId != null
                ? notificacionService.contarNoLeidas(usuarioId)
                : notificacionService.contarNoLeidasPorUsername(userDetails.getUsername());
        return ResponseEntity.ok(Map.of("cantidad", cantidad));
    }

    /** PUT /api/notificaciones/{id}/leer */
    @PutMapping("/{id}/leer")
    public ResponseEntity<NotificacionEntity> marcarLeida(
            @PathVariable Long id,
            @AuthenticationPrincipal UserDetails userDetails,
            @RequestParam(required = false) Integer usuarioId) {
        if (usuarioId != null) {
            return ResponseEntity.ok(notificacionService.marcarLeida(id, usuarioId));
        }
        return ResponseEntity.ok(
                notificacionService.marcarLeidaPorUsername(id, userDetails.getUsername()));
    }

    /** PUT /api/notificaciones/leer-todas */
    @PutMapping("/leer-todas")
    public ResponseEntity<Map<String, String>> marcarTodasLeidas(
            @AuthenticationPrincipal UserDetails userDetails,
            @RequestParam(required = false) Integer usuarioId) {
        if (usuarioId != null) {
            notificacionService.marcarTodasLeidas(usuarioId);
        } else {
            notificacionService.marcarTodasLeidasPorUsername(userDetails.getUsername());
        }
        return ResponseEntity.ok(Map.of("mensaje", "Notificaciones marcadas como leídas"));
    }

    /** POST /api/notificaciones/generar-prueba → ejecuta los tres procesos manualmente */
    @PostMapping("/generar-prueba")
    public ResponseEntity<Map<String, Object>> generarPrueba() {
        int resumen = notificacionService.generarResumenDiario();
        int citas = notificacionService.revisarCitasProximas();
        int recordatorios = notificacionService.procesarRecordatoriosVencidos();
        return ResponseEntity.ok(Map.of(
                "resumen_diario", resumen,
                "citas_proximas", citas,
                "recordatorios", recordatorios
        ));
    }
}
