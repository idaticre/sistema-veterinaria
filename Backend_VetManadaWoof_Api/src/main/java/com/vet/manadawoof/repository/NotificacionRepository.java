package com.vet.manadawoof.repository;

import com.vet.manadawoof.entity.NotificacionEntity;
import java.time.LocalDateTime;
import java.util.List;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.stereotype.Repository;

@Repository
public interface NotificacionRepository extends JpaRepository<NotificacionEntity, Long> {

    List<NotificacionEntity> findByUsuarioIdOrderByFechaCreacionDesc(Integer usuarioId);

    long countByUsuarioIdAndLeidaFalse(Integer usuarioId);

    boolean existsByUsuarioIdAndTipoAndAgendaIdAndFechaReferencia(
            Integer usuarioId, String tipo, Long agendaId, LocalDateTime fechaReferencia);

    boolean existsByUsuarioIdAndTipoAndFechaReferencia(
            Integer usuarioId, String tipo, LocalDateTime fechaReferencia);

    boolean existsByUsuarioIdAndTipoAndRecordatorioId(
            Integer usuarioId, String tipo, Long recordatorioId);
}
