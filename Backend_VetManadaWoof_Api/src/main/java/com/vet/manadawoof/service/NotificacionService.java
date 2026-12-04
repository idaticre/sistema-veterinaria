package com.vet.manadawoof.service;

import com.vet.manadawoof.entity.NotificacionEntity;
import java.util.List;

public interface NotificacionService {

    List<NotificacionEntity> listarMias(Integer usuarioId);

    long contarNoLeidas(Integer usuarioId);

    NotificacionEntity marcarLeida(Long id, Integer usuarioId);

    void marcarTodasLeidas(Integer usuarioId);

    List<NotificacionEntity> listarMiasPorUsername(String username);

    long contarNoLeidasPorUsername(String username);

    NotificacionEntity marcarLeidaPorUsername(Long id, String username);

    void marcarTodasLeidasPorUsername(String username);

    int generarResumenDiario();

    int revisarCitasProximas();

    int procesarRecordatoriosVencidos();
}
