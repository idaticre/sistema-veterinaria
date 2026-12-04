package com.vet.manadawoof.service;

import com.vet.manadawoof.entity.RespaldoBdEntity;
import java.util.List;
import java.util.Map;

public interface BackupService {

    Map<String, Object> generarRespaldo(String origen);

    List<RespaldoBdEntity> listarRespaldo();

    List<String> listarDestinos();
}
