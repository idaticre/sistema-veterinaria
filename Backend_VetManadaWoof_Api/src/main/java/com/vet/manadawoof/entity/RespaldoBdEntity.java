package com.vet.manadawoof.entity;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.GeneratedValue;
import jakarta.persistence.GenerationType;
import jakarta.persistence.Id;
import jakarta.persistence.Table;
import java.time.LocalDateTime;
import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Getter;
import lombok.NoArgsConstructor;
import lombok.Setter;
import org.hibernate.annotations.CreationTimestamp;

@Builder
@AllArgsConstructor
@NoArgsConstructor
@Getter
@Setter
@Entity
@Table(name = "respaldo_bd")
public class RespaldoBdEntity {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @Column(name = "codigo", nullable = false, length = 16, unique = true)
    private String codigo;

    @Column(name = "fecha_inicio", nullable = false)
    private LocalDateTime fechaInicio;

    @Column(name = "fecha_fin")
    private LocalDateTime fechaFin;

    @Column(name = "duracion_segundos")
    private Integer duracionSegundos;

    @Column(name = "modo", nullable = false, length = 20)
    private String modo;

    @Column(name = "host_mysql", nullable = false, length = 255)
    private String hostMysql;

    @Column(name = "base_datos", nullable = false, length = 100)
    private String baseDatos;

    @Column(name = "nombre_archivo", nullable = false, length = 255)
    private String nombreArchivo;

    @Column(name = "ruta_local", nullable = false, length = 500)
    private String rutaLocal;

    @Column(name = "ruta_nube", length = 500)
    private String rutaNube;

    @Column(name = "tamano_bytes")
    private Long tamanoBytes;

    @Column(name = "hash_sha256", length = 64, columnDefinition = "CHAR(64)")
    private String hashSha256;

    @Column(name = "estado", nullable = false, length = 20)
    private String estado;

    @Column(name = "observacion", length = 1000)
    private String observacion;

    @CreationTimestamp
    @Column(name = "fecha_registro", insertable = false, updatable = false)
    private LocalDateTime fechaRegistro;
}
