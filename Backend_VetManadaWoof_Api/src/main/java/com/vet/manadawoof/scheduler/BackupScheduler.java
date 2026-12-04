package com.vet.manadawoof.scheduler;

import com.vet.manadawoof.service.BackupService;
import java.util.Map;
import lombok.RequiredArgsConstructor;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Component;

@Component
@RequiredArgsConstructor
public class BackupScheduler {

    private static final Logger log = LoggerFactory.getLogger(BackupScheduler.class);

    private final BackupService backupService;

    /** Respaldo semanal: lunes 2:00 AM, hora de Lima */
    @Scheduled(cron = "${backup.cron}", zone = "${backup.timezone}")
    public void respaldoSemanal() {
        log.info("Ejecutando respaldo semanal programado...");
        Map<String, Object> resultado = backupService.generarRespaldo("SCHEDULED");
        log.info("Resultado del respaldo semanal: {}", resultado);
    }
}
