package com.vet.manadawoof.repository;

import com.vet.manadawoof.entity.AgendaPagoEntity;
import org.springframework.data.jpa.repository.JpaRepository;

import java.util.Optional;

public interface AgendaPagoRepository extends JpaRepository<AgendaPagoEntity, Long> {

    Optional<AgendaPagoEntity> findByCodigo(String codigo);
}
