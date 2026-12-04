package com.vet.manadawoof.repository;

import com.vet.manadawoof.entity.ColaboradorEntity;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.stereotype.Repository;

@Repository
public interface ColaboradorRepository extends JpaRepository<ColaboradorEntity, Long> {

    @org.springframework.data.jpa.repository.Query(
            "SELECT c FROM ColaboradorEntity c WHERE c.usuario.id = :usuarioId")
    java.util.Optional<ColaboradorEntity> findByUsuarioId(
            @org.springframework.data.repository.query.Param("usuarioId") Integer usuarioId);
}
