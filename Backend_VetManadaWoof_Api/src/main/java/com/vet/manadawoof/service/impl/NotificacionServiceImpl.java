package com.vet.manadawoof.service.impl;

import com.vet.manadawoof.entity.AgendaEntity;
import com.vet.manadawoof.entity.ColaboradorEntity;
import com.vet.manadawoof.entity.IngresoServicioEntity;
import com.vet.manadawoof.entity.NotificacionEntity;
import com.vet.manadawoof.entity.RecordatorioAgendaEntity;
import com.vet.manadawoof.entity.UsuarioEntity;
import com.vet.manadawoof.repository.ColaboradorRepository;
import com.vet.manadawoof.repository.IngresoServicioRepository;
import com.vet.manadawoof.repository.NotificacionRepository;
import com.vet.manadawoof.repository.RecordatorioAgendaRepository;
import com.vet.manadawoof.repository.UsuarioRepository;
import com.vet.manadawoof.service.NotificacionService;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.time.ZoneId;
import java.time.format.DateTimeFormatter;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.stream.Collectors;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.mail.SimpleMailMessage;
import org.springframework.mail.javamail.JavaMailSender;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

@Slf4j
@Service
@RequiredArgsConstructor
public class NotificacionServiceImpl implements NotificacionService {

    private static final DateTimeFormatter HORA_FMT = DateTimeFormatter.ofPattern("HH:mm");
    private static final DateTimeFormatter FECHA_FMT = DateTimeFormatter.ofPattern("dd/MM/yyyy");

    private final NotificacionRepository notificacionRepository;
    private final UsuarioRepository usuarioRepository;
    private final IngresoServicioRepository ingresoRepository;
    private final ColaboradorRepository colaboradorRepository;
    private final RecordatorioAgendaRepository recordatorioRepository;
    private final JavaMailSender mailSender;

    @Value("${notificaciones.timezone:America/Lima}")
    private String timezone;

    @Value("${notificaciones.rol.groomer:AUXILIAR GROMERS}")
    private String rolGroomer;

    @Value("${notificaciones.servicios.grooming.ids:3,4,5,7,8,9,15,16}")
    private String serviciosGroomingIds;

    @Value("${notificaciones.antelacion.minutos:60}")
    private int antelacionMinutos;

    @Value("${notificaciones.correo.enabled:false}")
    private boolean correoEnabled;

    @Value("${notificaciones.correo.from:Vet Manada Woof <noreply@manadawoof.com>}")
    private String correoFrom;

    private ZoneId zona() {
        return ZoneId.of(timezone);
    }

    private List<Integer> serviciosGrooming() {
        return Arrays.stream(serviciosGroomingIds.split(","))
                .map(String::trim)
                .filter(s -> !s.isEmpty())
                .map(Integer::parseInt)
                .toList();
    }

    private List<UsuarioEntity> groomers() {
        return usuarioRepository.findActivosPorRol(rolGroomer);
    }

    private List<Integer> estadosValidos() {
        return List.of(1, 2, 3); // PENDIENTE, CONFIRMADA, REPROGRAMADA
    }

    private String siguienteCodigo() {
        NotificacionEntity ultima = notificacionRepository.findAll().stream()
                .filter(n -> n.getCodigo() != null && n.getCodigo().startsWith("NOT-"))
                .max((a, b) -> Long.compare(
                        Long.parseLong(a.getCodigo().substring(4)),
                        Long.parseLong(b.getCodigo().substring(4))))
                .orElse(null);
        long siguiente = ultima == null ? 1L : Long.parseLong(ultima.getCodigo().substring(4)) + 1;
        return String.format("NOT-%06d", siguiente);
    }

    private void guardarYEnviar(UsuarioEntity usuario, String tipo, String titulo, String mensaje,
                                AgendaEntity agenda, IngresoServicioEntity ingreso,
                                RecordatorioAgendaEntity recordatorio, LocalDateTime referencia) {

        NotificacionEntity notificacion = NotificacionEntity.builder()
                .codigo(siguienteCodigo())
                .usuario(usuario)
                .tipo(tipo)
                .titulo(titulo)
                .mensaje(truncar(mensaje, 1000))
                .agenda(agenda)
                .ingresoServicio(ingreso)
                .recordatorio(recordatorio)
                .fechaReferencia(referencia)
                .leida(false)
                .enviadaCorreo(false)
                .build();

        notificacion = notificacionRepository.save(notificacion);
        enviarCorreo(usuario, titulo, mensaje, notificacion);
    }

    private void enviarCorreo(UsuarioEntity usuario, String titulo, String mensaje,
                              NotificacionEntity notificacion) {
        if (!correoEnabled) {
            return;
        }
        try {
            ColaboradorEntity colaborador = colaboradorRepository.findByUsuarioId(usuario.getId())
                    .orElse(null);
            if (colaborador == null || colaborador.getEntidad() == null
                    || colaborador.getEntidad().getCorreo() == null
                    || colaborador.getEntidad().getCorreo().isBlank()) {
                notificacion.setErrorCorreo("Sin correo configurado para el usuario");
                notificacionRepository.save(notificacion);
                return;
            }

            SimpleMailMessage mail = new SimpleMailMessage();
            mail.setFrom(correoFrom);
            mail.setTo(colaborador.getEntidad().getCorreo());
            mail.setSubject(titulo);
            mail.setText(mensaje + "\n\n— Vet Manada Woof");
            mailSender.send(mail);

            notificacion.setEnviadaCorreo(true);
            notificacion.setErrorCorreo(null);
            notificacionRepository.save(notificacion);
        } catch (Exception e) {
            log.warn("No se pudo enviar correo de notificación {}: {}",
                    notificacion.getCodigo(), e.getMessage());
            notificacion.setErrorCorreo(truncar(e.getMessage(), 500));
            notificacionRepository.save(notificacion);
        }
    }

    private String truncar(String texto, int max) {
        if (texto == null) {
            return "";
        }
        return texto.length() > max ? texto.substring(0, max) : texto;
    }

    private Integer resolverUsuarioId(String username) {
        return usuarioRepository.findByUsernameAndActivoTrue(username)
                .map(UsuarioEntity::getId)
                .orElseThrow(() -> new RuntimeException("Usuario no encontrado: " + username));
    }

    @Override
    @Transactional(readOnly = true)
    public List<NotificacionEntity> listarMiasPorUsername(String username) {
        return listarMias(resolverUsuarioId(username));
    }

    @Override
    @Transactional(readOnly = true)
    public long contarNoLeidasPorUsername(String username) {
        return contarNoLeidas(resolverUsuarioId(username));
    }

    @Override
    @Transactional
    public NotificacionEntity marcarLeidaPorUsername(Long id, String username) {
        return marcarLeida(id, resolverUsuarioId(username));
    }

    @Override
    @Transactional
    public void marcarTodasLeidasPorUsername(String username) {
        marcarTodasLeidas(resolverUsuarioId(username));
    }

    @Override
    @Transactional(readOnly = true)
    public List<NotificacionEntity> listarMias(Integer usuarioId) {
        return notificacionRepository.findByUsuarioIdOrderByFechaCreacionDesc(usuarioId);
    }

    @Override
    @Transactional(readOnly = true)
    public long contarNoLeidas(Integer usuarioId) {
        return notificacionRepository.countByUsuarioIdAndLeidaFalse(usuarioId);
    }

    @Override
    @Transactional
    public NotificacionEntity marcarLeida(Long id, Integer usuarioId) {
        NotificacionEntity n = notificacionRepository.findById(id)
                .orElseThrow(() -> new RuntimeException("Notificación no encontrada"));
        if (!n.getUsuario().getId().equals(usuarioId)) {
            throw new RuntimeException("La notificación no pertenece al usuario");
        }
        n.setLeida(true);
        if (n.getFechaLectura() == null) {
            n.setFechaLectura(LocalDateTime.now(zona()));
        }
        return notificacionRepository.save(n);
    }

    @Override
    @Transactional
    public void marcarTodasLeidas(Integer usuarioId) {
        LocalDateTime ahora = LocalDateTime.now(zona());
        notificacionRepository.findByUsuarioIdOrderByFechaCreacionDesc(usuarioId).stream()
                .filter(n -> !Boolean.TRUE.equals(n.getLeida()))
                .forEach(n -> {
                    n.setLeida(true);
                    n.setFechaLectura(ahora);
                });
        notificacionRepository.flush();
    }

    @Override
    @Transactional
    public int generarResumenDiario() {
        LocalDate hoy = LocalDate.now(zona());
        int creadas = 0;

        for (UsuarioEntity usuario : groomers()) {
            List<IngresoServicioEntity> servicios = ingresoRepository.findGroomingPorUsuarioYRango(
                    usuario.getId().longValue(), serviciosGrooming(), estadosValidos(), hoy, hoy);
            if (servicios.isEmpty()) {
                continue;
            }

            LocalDateTime referencia = hoy.atStartOfDay();
            if (notificacionRepository.existsByUsuarioIdAndTipoAndFechaReferencia(
                    usuario.getId(), "RESUMEN_DIARIO", referencia)) {
                continue;
            }

            String detalle = servicios.stream()
                    .limit(10)
                    .map(i -> "• " + i.getAgenda().getHora().format(HORA_FMT)
                            + " - " + i.getAgenda().getCodigo()
                            + " / " + i.getAgenda().getMascota().getNombre()
                            + " - " + i.getServicio().getNombre())
                    .collect(Collectors.joining("\n"));

            guardarYEnviar(usuario, "RESUMEN_DIARIO",
                    "Resumen de citas de grooming - " + hoy.format(FECHA_FMT),
                    "Tienes " + servicios.size() + " servicio(s) de grooming programados para hoy:\n"
                            + detalle
                            + (servicios.size() > 10 ? "\n... y " + (servicios.size() - 10) + " más." : ""),
                    null, null, null, referencia);
            creadas++;
        }
        return creadas;
    }

    @Override
    @Transactional
    public int revisarCitasProximas() {
        LocalDateTime ahora = LocalDateTime.now(zona());
        LocalDateTime hasta = ahora.plusMinutes(antelacionMinutos);
        LocalDate desde = ahora.toLocalDate();
        LocalDate fin = hasta.toLocalDate();

        int creadas = 0;
        for (UsuarioEntity usuario : groomers()) {
            List<IngresoServicioEntity> servicios = ingresoRepository.findGroomingPorUsuarioYRango(
                    usuario.getId().longValue(), serviciosGrooming(), estadosValidos(), desde, fin);

            for (IngresoServicioEntity ingreso : servicios) {
                AgendaEntity agenda = ingreso.getAgenda();
                LocalDateTime fechaCita = LocalDateTime.of(agenda.getFecha(), agenda.getHora());
                if (fechaCita.isBefore(ahora) || fechaCita.isAfter(hasta)) {
                    continue;
                }

                boolean existe = notificacionRepository
                        .existsByUsuarioIdAndTipoAndAgendaIdAndFechaReferencia(
                                usuario.getId(), "CITA_PROXIMA", agenda.getId(), fechaCita);
                if (existe) {
                    continue;
                }

                guardarYEnviar(usuario, "CITA_PROXIMA",
                        "Cita próxima: " + agenda.getCodigo(),
                        "Tienes una cita de grooming en " + antelacionMinutos + " minutos.\n"
                                + "Hora: " + agenda.getHora().format(HORA_FMT)
                                + "\nMascota: " + agenda.getMascota().getNombre()
                                + "\nServicio: " + ingreso.getServicio().getNombre()
                                + "\nSala: " + (agenda.getSala() != null ? agenda.getSala().getNombre() : "Por asignar"),
                        agenda, ingreso, null, fechaCita);
                creadas++;
            }
        }
        return creadas;
    }

    @Override
    @Transactional
    public int procesarRecordatoriosVencidos() {
        LocalDateTime ahora = LocalDateTime.now(zona());
        LocalDate hoy = ahora.toLocalDate();
        int creados = 0;

        List<RecordatorioAgendaEntity> vencidos =
                recordatorioRepository.findByEnviadoFalseAndFechaRecordatorioLessThanEqual(hoy);

        List<String> tiposGrooming = serviciosGrooming().stream().map(String::valueOf).toList();

        for (RecordatorioAgendaEntity recordatorio : vencidos) {
            LocalDateTime fechaHora = LocalDateTime.of(
                    recordatorio.getFechaRecordatorio(), recordatorio.getHora());
            if (fechaHora.isAfter(ahora)) {
                continue;
            }

            AgendaEntity agenda = recordatorio.getAgenda();
            List<IngresoServicioEntity> serviciosAgenda = ingresoRepository.findByAgendaId(agenda.getId())
                    .stream()
                    .filter(i -> i.getServicio() != null
                            && tiposGrooming.contains(String.valueOf(i.getServicio().getId())))
                    .toList();
            if (serviciosAgenda.isEmpty()) {
                continue;
            }

            for (IngresoServicioEntity ingreso : serviciosAgenda) {
                if (ingreso.getColaborador() == null || ingreso.getColaborador().getUsuario() == null) {
                    continue;
                }
                UsuarioEntity usuario = ingreso.getColaborador().getUsuario();
                if (!groomers().stream().anyMatch(g -> g.getId().equals(usuario.getId()))) {
                    continue;
                }
                if (notificacionRepository.existsByUsuarioIdAndTipoAndRecordatorioId(
                        usuario.getId(), "RECORDATORIO", recordatorio.getId())) {
                    continue;
                }

                guardarYEnviar(usuario, "RECORDATORIO",
                        "Recordatorio: " + agenda.getCodigo(),
                        recordatorio.getMensaje()
                                + "\nFecha: " + recordatorio.getFechaRecordatorio().format(FECHA_FMT)
                                + " " + recordatorio.getHora().format(HORA_FMT),
                        agenda, ingreso, recordatorio, fechaHora);
                creados++;
            }

            recordatorio.setEnviado(true);
            recordatorio.setFechaEnvio(ahora);
            recordatorioRepository.save(recordatorio);
        }
        return creados;
    }
}
