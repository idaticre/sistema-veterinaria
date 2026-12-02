package com.vet.manadawoof.dtos.request;

import jakarta.validation.constraints.DecimalMin;
import jakarta.validation.constraints.Digits;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Positive;
import jakarta.validation.constraints.Size;
import lombok.Data;

import java.math.BigDecimal;

@Data
public class CajaPagoCitaRequestDTO {

    @NotBlank(message = "No se recibió el código de confirmación del pago.")
    @Size(max = 16, message = "El código del pago no es válido.")
    private String codigo;

    @NotNull(message = "Seleccione la cita que se está pagando.")
    @Positive(message = "La cita seleccionada no es válida.")
    private Long agendaId;

    @NotNull(message = "Ingrese el monto recibido.")
    @DecimalMin(value = "0.01", message = "El monto debe ser mayor que cero.")
    @Digits(integer = 8, fraction = 2, message = "El monto admite hasta dos decimales.")
    private BigDecimal monto;

    @NotNull(message = "Seleccione el método de pago.")
    @Positive(message = "El método de pago seleccionado no es válido.")
    private Integer medioPagoId;

    @Size(max = 128, message = "La observación admite hasta 128 caracteres.")
    private String observaciones;
}
