package com.vet.manadawoof.scheduler;

import com.vet.manadawoof.service.NotificacionService;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Component;

@Slf4j
@Component
@RequiredArgsConstructor
public class NotificacionScheduler {

    private final NotificacionService notificacionService;

    /** Resumen de citas de grooming a las 8:00 AM, hora Lima */
    @Scheduled(cron = "0 0 8 * * *", zone = "${notificaciones.timezone:America/Lima}")
    public void resumenDiario() {
        try {
            int creadas = notificacionService.generarResumenDiario();
            log.info("Resumen diario de notificaciones generado: {}", creadas);
        } catch (Exception e) {
            log.error("Error al generar resumen diario de notificaciones", e);
        }
    }

    /** Revisión cada hora: citas próximas y recordatorios vencidos */
    @Scheduled(cron = "0 0 * * * *", zone = "${notificaciones.timezone:America/Lima}")
    public void revisionHoraria() {
        try {
            int citas = notificacionService.revisarCitasProximas();
            int recordatorios = notificacionService.procesarRecordatoriosVencidos();
            log.info("Revisión horaria: {} citas próximas, {} recordatorios procesados",
                    citas, recordatorios);
        } catch (Exception e) {
            log.error("Error en la revisión horaria de notificaciones", e);
        }
    }
}
