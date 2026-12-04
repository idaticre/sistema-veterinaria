package com.vet.manadawoof.repository;

import com.vet.manadawoof.entity.RespaldoBdEntity;
import java.util.List;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.stereotype.Repository;

@Repository
public interface RespaldoBdRepository extends JpaRepository<RespaldoBdEntity, Long> {

    RespaldoBdEntity findTopByOrderByIdDesc();

    List<RespaldoBdEntity> findAllByOrderByFechaInicioDesc();
}
