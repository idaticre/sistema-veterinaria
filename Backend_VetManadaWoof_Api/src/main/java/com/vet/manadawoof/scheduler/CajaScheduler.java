package com.vet.manadawoof.scheduler;

import com.vet.manadawoof.service.CajaService;
import lombok.RequiredArgsConstructor;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Component;

@Component
@RequiredArgsConstructor
public class CajaScheduler {

    private final CajaService cajaService;

    // Revisa cada minuto: cierra a las 23:59 y recupera jornadas vencidas si el servidor estuvo apagado.
    @Scheduled(cron = "0 * * * * *", zone = "America/Lima")
    public void cerrarJornadasVencidas() {
        int cerradas = cajaService.cerrarCajasVencidasAutomaticamente();
        if (cerradas > 0) {
            System.out.println("Cajas cerradas automáticamente: " + cerradas);
        }
    }
}
