package com.vet.manadawoof.repository;

import com.vet.manadawoof.entity.IngresoServicioEntity;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.stereotype.Repository;

import java.util.List;
import java.util.Optional;

@Repository
public interface IngresoServicioRepository extends JpaRepository<IngresoServicioEntity, Long> {

    List<IngresoServicioEntity> findByAgendaId(Long idAgenda);

    Optional<IngresoServicioEntity> findByCodigo(String codigo);

    @org.springframework.data.jpa.repository.Query(
            "SELECT i FROM IngresoServicioEntity i "
            + "JOIN i.agenda a JOIN i.colaborador c JOIN c.usuario u JOIN i.servicio s "
            + "WHERE u.id = :usuarioId AND s.id IN :servicios "
            + "AND a.estado.id IN :estados "
            + "AND a.fecha BETWEEN :desde AND :hasta "
            + "ORDER BY a.fecha, a.hora")
    List<IngresoServicioEntity> findGroomingPorUsuarioYRango(
            @org.springframework.data.repository.query.Param("usuarioId") Long usuarioId,
            @org.springframework.data.repository.query.Param("servicios") List<Integer> servicios,
            @org.springframework.data.repository.query.Param("estados") List<Integer> estados,
            @org.springframework.data.repository.query.Param("desde") java.time.LocalDate desde,
            @org.springframework.data.repository.query.Param("hasta") java.time.LocalDate hasta);
}
