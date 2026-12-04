package com.vet.manadawoof.entity;

import com.fasterxml.jackson.annotation.JsonIgnore;
import com.fasterxml.jackson.annotation.JsonProperty;
import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.FetchType;
import jakarta.persistence.GeneratedValue;
import jakarta.persistence.GenerationType;
import jakarta.persistence.Id;
import jakarta.persistence.JoinColumn;
import jakarta.persistence.ManyToOne;
import jakarta.persistence.PrePersist;
import jakarta.persistence.Table;
import java.io.Serializable;
import java.time.LocalDateTime;
import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Getter;
import lombok.NoArgsConstructor;
import lombok.Setter;
import org.hibernate.annotations.JdbcTypeCode;
import org.hibernate.type.SqlTypes;

@Builder
@AllArgsConstructor
@NoArgsConstructor
@Getter
@Setter
@Entity
@Table(name = "notificaciones")
public class NotificacionEntity implements Serializable {

    private static final long serialVersionUID = 1L;

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @Column(length = 20, nullable = false, unique = true)
    private String codigo;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "id_usuario", nullable = false)
    @JsonIgnore
    private UsuarioEntity usuario;

    @Column(nullable = false, length = 40)
    private String tipo;

    @Column(nullable = false, length = 120)
    private String titulo;

    @Column(nullable = false, length = 1000)
    private String mensaje;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "id_agenda")
    @JsonIgnore
    private AgendaEntity agenda;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "id_ingreso_servicio")
    @JsonIgnore
    private IngresoServicioEntity ingresoServicio;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "id_recordatorio")
    @JsonIgnore
    private RecordatorioAgendaEntity recordatorio;

    @Column(name = "fecha_referencia")
    private LocalDateTime fechaReferencia;

    @Column(nullable = false, columnDefinition = "TINYINT(1)")
    @JdbcTypeCode(SqlTypes.BIT)
    private Boolean leida = false;

    @Column(name = "fecha_creacion", nullable = false, updatable = false)
    private LocalDateTime fechaCreacion;

    @Column(name = "fecha_lectura")
    private LocalDateTime fechaLectura;

    @Column(name = "enviada_correo", nullable = false, columnDefinition = "TINYINT(1)")
    @JdbcTypeCode(SqlTypes.BIT)
    private Boolean enviadaCorreo = false;

    @Column(name = "error_correo", length = 500)
    private String errorCorreo;

    @jakarta.persistence.Transient
    @JsonProperty("usuarioId")
    public Integer getIdAux() {
        return usuario != null ? usuario.getId() : null;
    }

    @jakarta.persistence.Transient
    @JsonProperty("agendaId")
    public Long getIdAgendaAux() {
        return agenda != null ? agenda.getId() : null;
    }

    @jakarta.persistence.Transient
    @JsonProperty("ingresoServicioId")
    public Long getIdIngresoAux() {
        return ingresoServicio != null ? ingresoServicio.getId() : null;
    }

    @jakarta.persistence.Transient
    @JsonProperty("recordatorioId")
    public Long getIdRecordatorioAux() {
        return recordatorio != null ? recordatorio.getId() : null;
    }

    @PrePersist
    protected void onCreate() {
        if (this.fechaCreacion == null) {
            this.fechaCreacion = LocalDateTime.now();
        }
        if (this.leida == null) {
            this.leida = false;
        }
        if (this.enviadaCorreo == null) {
            this.enviadaCorreo = false;
        }
    }
}
