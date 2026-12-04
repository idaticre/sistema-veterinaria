
DROP PROCEDURE IF EXISTS gestionar_rol_usuario;
DELIMITER $$

CREATE PROCEDURE gestionar_rol_usuario(
    IN p_accion VARCHAR(10),
    IN p_id_usuario INT,
    IN p_id_rol INT,
    OUT p_mensaje VARCHAR(255)
)
main_block: BEGIN
    DECLARE v_nombre_usuario VARCHAR(64);
    DECLARE v_nombre_rol VARCHAR(64);
    DECLARE v_id_colaborador BIGINT;
    DECLARE v_fecha_inicio DATE;
    DECLARE v_tiene_roles_previos INT DEFAULT 0;
    DECLARE v_horarios_insertados INT DEFAULT 0;

    SET p_accion = UPPER(TRIM(p_accion));

    IF NOT EXISTS (SELECT 1 FROM usuarios WHERE id = p_id_usuario) THEN
        SET p_mensaje = 'ERROR: Usuario no existe.';
        LEAVE main_block;
    END IF;

    IF NOT EXISTS (SELECT 1 FROM roles WHERE id = p_id_rol) THEN
        SET p_mensaje = 'ERROR: Rol no existe.';
        LEAVE main_block;
    END IF;

    SELECT username INTO v_nombre_usuario FROM usuarios WHERE id = p_id_usuario;
    SELECT nombre INTO v_nombre_rol FROM roles WHERE id = p_id_rol;

    IF p_accion = 'ASIGNAR' THEN
        IF EXISTS (SELECT 1 FROM usuarios_roles WHERE id_usuario = p_id_usuario AND id_rol = p_id_rol) THEN
            SET p_mensaje = CONCAT('ERROR: El usuario ', v_nombre_usuario, ' ya tiene asignado el rol ', v_nombre_rol, '.');
            LEAVE main_block;
        END IF;

        -- Verificar si ya tiene otros roles asignados
        SELECT COUNT(*) INTO v_tiene_roles_previos
        FROM usuarios_roles
        WHERE id_usuario = p_id_usuario;

        -- Insertar rol
        INSERT INTO usuarios_roles (id_usuario, id_rol)
        VALUES (p_id_usuario, p_id_rol);

        -- AUTO-ASIGNAR HORARIOS SOLO SI ES EL PRIMER ROL
        IF v_tiene_roles_previos = 0 THEN
            SELECT id INTO v_id_colaborador
            FROM colaboradores
            WHERE id_usuario = p_id_usuario
            LIMIT 1;
            
            IF v_id_colaborador IS NOT NULL THEN
                SET v_fecha_inicio = CURDATE();
                
                -- INSERTAR TODOS LOS HORARIOS EN UNA SOLA OPERACION (SIN CURSOR)
                INSERT INTO asignacion_horarios (
                    id_colaborador,
                    id_horario_base,
                    id_dia_semana,
                    fecha_inicio_vigencia,
                    fecha_fin_vigencia,
                    motivo_cambio,
                    activo
                )
                SELECT 
                    v_id_colaborador,
                    hbr.id_horario_base,
                    hbr.id_dia_semana,
                    v_fecha_inicio,
                    NULL,
                    CONCAT('Auto-asignado por primer rol: ', v_nombre_rol),
                    1
                FROM horarios_base_roles hbr
                WHERE hbr.id_rol = p_id_rol
                  AND NOT EXISTS (
                      SELECT 1 
                      FROM asignacion_horarios ah
                      WHERE ah.id_colaborador = v_id_colaborador 
                        AND ah.id_dia_semana = hbr.id_dia_semana 
                        AND ah.activo = 1
                        AND ah.fecha_fin_vigencia IS NULL
                  );
                
                -- Contar cuantos horarios se insertaron
                SET v_horarios_insertados = ROW_COUNT();
                
                IF v_horarios_insertados > 0 THEN
                    SET p_mensaje = CONCAT('Rol ', v_nombre_rol, ' asignado. ', v_horarios_insertados, ' horarios auto-asignados.');
                ELSE
                    SET p_mensaje = CONCAT('Rol ', v_nombre_rol, ' asignado. El colaborador ya tenia horarios asignados.');
                END IF;
            ELSE
                SET p_mensaje = CONCAT('Rol ', v_nombre_rol, ' asignado correctamente.');
            END IF;
        ELSE
            SET p_mensaje = CONCAT('Rol ', v_nombre_rol, ' asignado. Horarios no modificados (ya tenia roles previos).');
        END IF;

    ELSEIF p_accion = 'ELIMINAR' THEN
        IF NOT EXISTS (SELECT 1 FROM usuarios_roles WHERE id_usuario = p_id_usuario AND id_rol = p_id_rol) THEN
            SET p_mensaje = CONCAT('ERROR: El usuario ', v_nombre_usuario, ' no tiene asignado el rol ', v_nombre_rol, '.');
            LEAVE main_block;
        END IF;

        DELETE FROM usuarios_roles WHERE id_usuario = p_id_usuario AND id_rol = p_id_rol;
        SET p_mensaje = CONCAT('Rol ', v_nombre_rol, ' eliminado correctamente.');

    ELSE
        SET p_mensaje = 'ERROR: Accion no valida. Use "ASIGNAR" o "ELIMINAR".';
    END IF;
END$$
DELIMITER ;

-- ========================================
-- SP: REGISTRAR_ENTIDAD_BASE
-- Inserta una nueva entidad con datos generales en la tabla 'entidades',
-- genera un código único con prefijo 'ENT' y devuelve el ID y código generado.
-- ========================================
DROP PROCEDURE IF EXISTS registrar_entidad_base;
DELIMITER $$

CREATE PROCEDURE registrar_entidad_base (
    IN p_id_tipo_persona_juridica INT,
    IN p_nombre VARCHAR(128),
    IN p_sexo CHAR(1),
    IN p_documento VARCHAR(20),
    IN p_id_tipo_documento INT,
    IN p_correo VARCHAR(64),
    IN p_telefono VARCHAR(15),
    IN p_direccion VARCHAR(128),
    IN p_ciudad VARCHAR(64),
    IN p_distrito VARCHAR(64),
    IN p_representante VARCHAR(64),
    OUT p_id_entidad BIGINT,
    OUT p_codigo_entidad VARCHAR(16),
    OUT p_mensaje VARCHAR(255)
)
proc_main: BEGIN
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        SET p_id_entidad = NULL;
        SET p_codigo_entidad = NULL;
        SET p_mensaje = 'ERROR: Falló el registro. Transacción revertida.';
    END;

    START TRANSACTION;

    -- Validaciones obligatorias
    IF p_nombre IS NULL OR p_documento IS NULL THEN
        SET p_mensaje = 'ERROR: Nombre y documento obligatorios.';
        ROLLBACK; LEAVE proc_main;
    END IF;

    -- Validar documento duplicado
    IF EXISTS (SELECT 1 FROM entidades WHERE documento = p_documento) THEN
        SET p_mensaje = 'ERROR: Documento ya registrado.';
        ROLLBACK; LEAVE proc_main;
    END IF;

    -- Validar correo duplicado (si no es NULL)
    IF p_correo IS NOT NULL AND EXISTS (SELECT 1 FROM entidades WHERE correo = p_correo) THEN
        SET p_mensaje = 'ERROR: Correo ya registrado.';
        ROLLBACK; LEAVE proc_main;
    END IF;

    -- Validar sexo permitido
    IF p_sexo IS NOT NULL AND p_sexo NOT IN ('M','F','O') THEN
        SET p_mensaje = 'ERROR: Sexo inválido (M, F, O).';
        ROLLBACK; LEAVE proc_main;
    END IF;

    -- Validar teléfono básico
    IF p_telefono IS NOT NULL AND p_telefono NOT REGEXP '^[0-9+ ]{6,15}$' THEN
        SET p_mensaje = 'ERROR: Teléfono inválido.';
        ROLLBACK; LEAVE proc_main;
    END IF;

    -- Insertar entidad
    INSERT INTO entidades (
        id_tipo_persona_juridica, nombre, sexo, documento,
        id_tipo_documento, telefono, correo, direccion,
        ciudad, distrito, representante
    ) VALUES (
        p_id_tipo_persona_juridica, p_nombre, p_sexo, p_documento,
        p_id_tipo_documento, p_telefono, p_correo, p_direccion,
        p_ciudad, p_distrito, p_representante
    );

    SET p_id_entidad = LAST_INSERT_ID();

    -- Generar código único
    SET p_codigo_entidad = CONCAT('ENT', LPAD(p_id_entidad,6,'0'));

    -- Actualizar campo código
    UPDATE entidades SET codigo = p_codigo_entidad WHERE id = p_id_entidad;

    SET p_mensaje = CONCAT('Entidad registrada con código: ', p_codigo_entidad);

    COMMIT;
END$$
DELIMITER ;

-- ========================================
-- SP: ACTUALIZAR_ENTIDAD_BASE
-- Actualiza los datos generales de una entidad.
-- Valida existencia y evita documentos duplicados.
-- ========================================
DROP PROCEDURE IF EXISTS actualizar_entidad_base;
DELIMITER $$

CREATE PROCEDURE actualizar_entidad_base (
    IN p_id_entidad BIGINT,
    IN p_id_tipo_persona_juridica INT,
    IN p_nombre VARCHAR(128),
    IN p_sexo CHAR(1),
    IN p_documento VARCHAR(20),
    IN p_id_tipo_documento INT,
    IN p_correo VARCHAR(64),
    IN p_telefono VARCHAR(15),
    IN p_direccion VARCHAR(128),
    IN p_ciudad VARCHAR(64),
    IN p_distrito VARCHAR(64),
    IN p_representante VARCHAR(64),
    IN p_activo TINYINT,
    OUT p_mensaje VARCHAR(255)
)
proc_main: BEGIN
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        SET p_mensaje = 'ERROR: Falló actualización. Transacción revertida.';
    END;

    START TRANSACTION;

    -- Validar existencia
    IF NOT EXISTS (SELECT 1 FROM entidades WHERE id = p_id_entidad) THEN
        SET p_mensaje = 'ERROR: Entidad no existe.';
        ROLLBACK; LEAVE proc_main;
    END IF;

    -- Validar documento duplicado
    IF EXISTS (SELECT 1 FROM entidades WHERE documento = p_documento AND id <> p_id_entidad) THEN
        SET p_mensaje = 'ERROR: Documento ya registrado en otra entidad.';
        ROLLBACK; LEAVE proc_main;
    END IF;

    -- Validar correo duplicado
    IF p_correo IS NOT NULL AND EXISTS (SELECT 1 FROM entidades WHERE correo = p_correo AND id <> p_id_entidad) THEN
        SET p_mensaje = 'ERROR: Correo ya registrado en otra entidad.';
        ROLLBACK; LEAVE proc_main;
    END IF;

    -- Validar sexo permitido
    IF p_sexo IS NOT NULL AND p_sexo NOT IN ('M','F','O') THEN
        SET p_mensaje = 'ERROR: Sexo inválido (M, F, O).';
        ROLLBACK; LEAVE proc_main;
    END IF;

    -- Validar teléfono
    IF p_telefono IS NOT NULL AND p_telefono NOT REGEXP '^[0-9+ ]{6,15}$' THEN
        SET p_mensaje = 'ERROR: Teléfono inválido.';
        ROLLBACK; LEAVE proc_main;
    END IF;

    -- Actualizar entidad
    UPDATE entidades
    SET
        id_tipo_persona_juridica = p_id_tipo_persona_juridica,
        nombre = p_nombre,
        sexo = p_sexo,
        documento = p_documento,
        id_tipo_documento = p_id_tipo_documento,
        correo = p_correo,
        telefono = p_telefono,
        direccion = p_direccion,
        ciudad = p_ciudad,
        distrito = p_distrito,
        representante = p_representante,
        activo = p_activo
    WHERE id = p_id_entidad;

    SET p_mensaje = CONCAT('Entidad actualizada: ', (SELECT codigo FROM entidades WHERE id = p_id_entidad));

    COMMIT;
END$$
DELIMITER ;

-- ========================================
-- SP: REGISTRAR_COLABORADOR
-- Permite registrar una nueva entidad tipo colaborador,
-- utilizando el procedimiento base registrar_entidad_base para insertar
-- la información común en la tabla entidades con código generado (prefijo "ENT"),
-- y luego crea el registro en la tabla colaboradores asignándole su propio código (prefijo "COL").
-- Retorna los códigos generados y un mensaje informativo o de error.
-- ========================================
DROP PROCEDURE IF EXISTS registrar_colaborador;
DELIMITER $$

CREATE PROCEDURE registrar_colaborador (
    IN p_id_tipo_persona_juridica INT,
    IN p_nombre VARCHAR(128),
    IN p_sexo CHAR(1),
    IN p_documento VARCHAR(20),
    IN p_id_tipo_documento INT,
    IN p_correo VARCHAR(64),
    IN p_telefono VARCHAR(15),
    IN p_direccion VARCHAR(128),
    IN p_ciudad VARCHAR(64),
    IN p_distrito VARCHAR(64),
    IN p_fecha_ingreso DATE,
    IN p_id_usuario INT,
    IN p_foto VARCHAR(128),
    OUT p_codigo_entidad VARCHAR(20),
    OUT p_codigo_colaborador VARCHAR(20),
    OUT p_mensaje VARCHAR(255)
)
proc_main: BEGIN
    DECLARE v_id_entidad BIGINT DEFAULT NULL;
    DECLARE v_id_colaborador BIGINT DEFAULT NULL;
    DECLARE v_error TEXT DEFAULT NULL;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        GET DIAGNOSTICS CONDITION 1 v_error = MESSAGE_TEXT;
        ROLLBACK;
        SET p_codigo_entidad = NULL;
        SET p_codigo_colaborador = NULL;
        SET p_mensaje = CONCAT('ERROR: ', LEFT(COALESCE(v_error, 'No se pudo registrar el colaborador.'), 220));
    END;

    SET p_codigo_entidad = NULL;
    SET p_codigo_colaborador = NULL;
    SET p_mensaje = NULL;

    IF p_nombre IS NULL OR TRIM(p_nombre) = ''
       OR p_documento IS NULL OR TRIM(p_documento) = '' THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Nombre y documento son obligatorios.';
    END IF;

    IF p_ciudad IS NULL OR TRIM(p_ciudad) = ''
       OR p_distrito IS NULL OR TRIM(p_distrito) = '' THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Ciudad y distrito son obligatorios.';
    END IF;

    IF p_sexo IS NOT NULL AND p_sexo NOT IN ('M','F','O') THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Sexo inválido. Use M, F u O.';
    END IF;

    IF p_telefono IS NOT NULL
       AND p_telefono NOT REGEXP '^[0-9+ ]{6,15}$' THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Teléfono inválido.';
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM tipo_persona_juridica
        WHERE id = p_id_tipo_persona_juridica AND activo = 1
    ) THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'El tipo de persona jurídica no existe o está inactivo.';
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM tipo_documento
        WHERE id = p_id_tipo_documento AND activo = 1
    ) THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'El tipo de documento no existe o está inactivo.';
    END IF;

    IF p_id_usuario IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM usuarios WHERE id = p_id_usuario
    ) THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'El usuario asociado no existe.';
    END IF;

    IF EXISTS (SELECT 1 FROM entidades WHERE documento = TRIM(p_documento)) THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'El documento ya está registrado.';
    END IF;

    IF p_correo IS NOT NULL AND TRIM(p_correo) <> ''
       AND EXISTS (SELECT 1 FROM entidades WHERE correo = TRIM(p_correo)) THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'El correo ya está registrado.';
    END IF;

    START TRANSACTION;

    INSERT INTO entidades (
        id_tipo_persona_juridica, nombre, sexo, documento,
        id_tipo_documento, telefono, correo, direccion,
        ciudad, distrito, representante, activo
    ) VALUES (
        p_id_tipo_persona_juridica, TRIM(p_nombre), p_sexo, TRIM(p_documento),
        p_id_tipo_documento, NULLIF(TRIM(p_telefono), ''),
        NULLIF(TRIM(p_correo), ''), NULLIF(TRIM(p_direccion), ''),
        TRIM(p_ciudad), TRIM(p_distrito), NULL, 1
    );

    SET v_id_entidad = LAST_INSERT_ID();
    SET p_codigo_entidad = CONCAT('ENT', LPAD(v_id_entidad, 6, '0'));

    UPDATE entidades
    SET codigo = p_codigo_entidad
    WHERE id = v_id_entidad;

    INSERT INTO colaboradores (
        id_entidad, fecha_ingreso, id_usuario, foto, activo, codigo
    ) VALUES (
        v_id_entidad, p_fecha_ingreso, p_id_usuario, p_foto, 1, NULL
    );

    SET v_id_colaborador = LAST_INSERT_ID();
    SET p_codigo_colaborador = CONCAT('COL', LPAD(v_id_colaborador, 6, '0'));

    UPDATE colaboradores
    SET codigo = p_codigo_colaborador
    WHERE id = v_id_colaborador;

    SET p_mensaje = CONCAT(
        'Colaborador registrado correctamente. Código: ',
        p_codigo_colaborador
    );

    COMMIT;
END$$

DELIMITER ;

-- ========================================
-- SP: ACTUALIZAR_COLABORADOR
-- Actualiza datos generales de la entidad y datos específicos del colaborador,
-- incluyendo actualización lógica de estado.
-- ========================================
DROP PROCEDURE IF EXISTS actualizar_colaborador;
DELIMITER $$
CREATE PROCEDURE actualizar_colaborador (
    IN p_id_entidad BIGINT,
    IN p_id_tipo_persona_juridica INT,
    IN p_nombre VARCHAR(128),
    IN p_sexo CHAR(1),
    IN p_documento VARCHAR(20),
    IN p_id_tipo_documento INT,
    IN p_correo VARCHAR(64),
    IN p_telefono VARCHAR(15),
    IN p_direccion VARCHAR(128),
    IN p_ciudad VARCHAR(64),
    IN p_distrito VARCHAR(64),
    IN p_fecha_ingreso DATE,
    IN p_id_usuario INT,
    IN p_foto VARCHAR(128),
    IN p_activo TINYINT,
    OUT p_mensaje VARCHAR(255)
)
proc_main: BEGIN
    DECLARE v_mensaje_entidad VARCHAR(255);
    DECLARE v_id_colaborador BIGINT;
    DECLARE v_codigo_colaborador VARCHAR(20);

    -- Actualizar entidad
    CALL actualizar_entidad_base(
        p_id_entidad,
        p_id_tipo_persona_juridica,
        p_nombre,
        p_sexo,
        p_documento,
        p_id_tipo_documento,
        p_correo,
        p_telefono,
        p_direccion,
        p_ciudad,
        p_distrito,
        NULL,
        p_activo,
        v_mensaje_entidad
    );

    IF v_mensaje_entidad LIKE 'ERROR:%' THEN
        SET p_mensaje = v_mensaje_entidad;
        LEAVE proc_main;
    END IF;

    -- Obtener colaborador asociado
    SELECT id, codigo
    INTO v_id_colaborador, v_codigo_colaborador
    FROM colaboradores
    WHERE id_entidad = p_id_entidad
    LIMIT 1;

    IF v_id_colaborador IS NULL THEN
        SET p_mensaje = 'ERROR: No existe un colaborador asociado a esa entidad.';
        LEAVE proc_main;
    END IF;

    -- Actualizar datos específicos y estado lógico
    UPDATE colaboradores SET
        fecha_ingreso = p_fecha_ingreso,
        id_usuario = p_id_usuario,
        foto = p_foto,
        activo = p_activo
    WHERE id = v_id_colaborador;

    SET p_mensaje = CONCAT('Colaborador actualizado correctamente. Código Colaborador: ', v_codigo_colaborador);
END$$
DELIMITER ;

-- ========================================
-- SP: REGISTRAR_PROVEEDOR
-- Permite registrar una nueva entidad tipo proveedor,
-- utilizando el procedimiento base registrar_entidad_base para insertar
-- la información común en la tabla entidades con código generado (prefijo "ENT"),
-- y luego crea el registro en la tabla proveedores asignándole su propio código (prefijo "PRO").
-- Retorna los códigos generados y un mensaje informativo o de error.
-- ========================================
DROP PROCEDURE IF EXISTS registrar_proveedor;
DELIMITER $$
CREATE PROCEDURE registrar_proveedor (
    IN p_id_tipo_persona_juridica INT,
    IN p_nombre VARCHAR(128),
    IN p_sexo CHAR(1),
    IN p_documento VARCHAR(20),
    IN p_id_tipo_documento INT,
    IN p_correo VARCHAR(64),
    IN p_telefono VARCHAR(15),
    IN p_direccion VARCHAR(128),
    IN p_ciudad VARCHAR(64),
    IN p_distrito VARCHAR(64),
    IN p_representante VARCHAR(64),
    OUT p_codigo_entidad VARCHAR(20),
    OUT p_codigo_proveedor VARCHAR(20),
    OUT p_mensaje VARCHAR(255)
)
proc_main: BEGIN
    DECLARE v_id_entidad BIGINT DEFAULT NULL;
    DECLARE v_codigo_entidad_local VARCHAR(20);
    DECLARE v_mensaje_entidad VARCHAR(255);
    DECLARE v_id_proveedor BIGINT DEFAULT NULL;

    -- Llamar al SP base (sin id_tipo_entidad)
    CALL registrar_entidad_base(
        p_id_tipo_persona_juridica,
        p_nombre,
        p_sexo,
        p_documento,
        p_id_tipo_documento,
        p_correo,
        p_telefono,
        p_direccion,
        p_ciudad,
        p_distrito,
        p_representante,
        v_id_entidad,
        v_codigo_entidad_local,
        v_mensaje_entidad
    );

    SET p_codigo_entidad = v_codigo_entidad_local;
    SET p_mensaje = v_mensaje_entidad;

    IF v_id_entidad IS NULL THEN
        LEAVE proc_main;
    END IF;

    -- Evitar duplicar rol proveedor
    IF EXISTS (SELECT 1 FROM proveedores WHERE id_entidad = v_id_entidad) THEN
        SELECT codigo INTO p_codigo_proveedor FROM proveedores WHERE id_entidad = v_id_entidad LIMIT 1;
        SET p_mensaje = CONCAT('La entidad ya está registrada como Proveedor. Código Proveedor: ', p_codigo_proveedor);
        LEAVE proc_main;
    END IF;

    -- Insertar en proveedores y generar código
    INSERT INTO proveedores (id_entidad, codigo) VALUES (v_id_entidad, NULL);
    SET v_id_proveedor = LAST_INSERT_ID();

    UPDATE proveedores
    SET codigo = CONCAT('PRV', LPAD(v_id_proveedor, 6, '0'))
    WHERE id = v_id_proveedor;

    SET p_codigo_proveedor = CONCAT('PRV', LPAD(v_id_proveedor, 6, '0'));
    SET p_mensaje = CONCAT('Proveedor registrado correctamente. Código Proveedor: ', p_codigo_proveedor);
END$$
DELIMITER ;

-- ========================================
-- SP: ACTUALIZAR_PROVEEDOR
-- Actualiza datos generales de la entidad, representante y estado lógico del proveedor.
-- ========================================
DROP PROCEDURE IF EXISTS actualizar_proveedor;
DELIMITER $$
CREATE PROCEDURE actualizar_proveedor (
    IN p_id_entidad BIGINT,
    IN p_id_tipo_persona_juridica INT,
    IN p_nombre VARCHAR(128),
    IN p_sexo CHAR(1),
    IN p_documento VARCHAR(20),
    IN p_id_tipo_documento INT,
    IN p_correo VARCHAR(64),
    IN p_telefono VARCHAR(15),
    IN p_direccion VARCHAR(128),
    IN p_ciudad VARCHAR(64),
    IN p_distrito VARCHAR(64),
    IN p_representante VARCHAR(64),
    IN p_activo TINYINT,
    OUT p_mensaje VARCHAR(255)
)
proc_main: BEGIN
    DECLARE v_mensaje_entidad VARCHAR(255);
    DECLARE v_id_proveedor BIGINT;
    DECLARE v_codigo_proveedor VARCHAR(20);

    -- Actualizar entidad
    CALL actualizar_entidad_base(
        p_id_entidad,
        p_id_tipo_persona_juridica,
        p_nombre,
        p_sexo,
        p_documento,
        p_id_tipo_documento,
        p_correo,
        p_telefono,
        p_direccion,
        p_ciudad,
        p_distrito,
        p_representante,
        p_activo,
        v_mensaje_entidad
    );

    IF v_mensaje_entidad LIKE 'ERROR:%' THEN
        SET p_mensaje = v_mensaje_entidad;
        LEAVE proc_main;
    END IF;

    -- Buscar proveedor asociado
    SELECT id, codigo
    INTO v_id_proveedor, v_codigo_proveedor
    FROM proveedores
    WHERE id_entidad = p_id_entidad
    LIMIT 1;

    IF v_id_proveedor IS NULL THEN
        SET p_mensaje = 'ERROR: No existe un proveedor asociado a esa entidad.';
        LEAVE proc_main;
    END IF;

    -- Actualizar estado lógico
    UPDATE proveedores
    SET activo = p_activo
    WHERE id = v_id_proveedor;

    SET p_mensaje = CONCAT('Proveedor actualizado correctamente. Código Proveedor: ', v_codigo_proveedor);
END$$
DELIMITER ;

-- ========================================
-- SP: REGISTRAR_CLIENTE
-- Permite registrar una nueva entidad de tipo cliente,
-- utilizando el procedimiento base registrar_entidad_base para insertar
-- la información común en la tabla entidades con código generado (prefijo "ENT"),
-- y luego crea el registro en la tabla clientes asignándole su propio código (prefijo "CLI").
-- Retorna los códigos generados y un mensaje informativo o de error.
-- ========================================
DROP PROCEDURE IF EXISTS registrar_cliente;
DELIMITER $$
CREATE PROCEDURE registrar_cliente (
    IN p_id_tipo_persona_juridica INT,
    IN p_nombre VARCHAR(128),
    IN p_sexo CHAR(1),
    IN p_documento VARCHAR(20),
    IN p_id_tipo_documento INT,
    IN p_correo VARCHAR(64),
    IN p_telefono VARCHAR(15),
    IN p_direccion VARCHAR(128),
    IN p_ciudad VARCHAR(64),
    IN p_distrito VARCHAR(64),
    IN p_representante VARCHAR(128),
    OUT p_id_entidad BIGINT,
    OUT p_id_cliente BIGINT,
    OUT p_codigo_entidad VARCHAR(20),
    OUT p_codigo_cliente VARCHAR(20),
    OUT p_mensaje VARCHAR(255)
)
proc_main: BEGIN
    DECLARE v_id_entidad BIGINT DEFAULT NULL;
    DECLARE v_codigo_entidad_local VARCHAR(20);
    DECLARE v_mensaje_entidad VARCHAR(255);
    DECLARE v_id_cliente BIGINT DEFAULT NULL;

    -- Llamar al SP base (crear o recuperar entidad)
    CALL registrar_entidad_base(
        p_id_tipo_persona_juridica,
        p_nombre,
        p_sexo,
        p_documento,
        p_id_tipo_documento,
        p_correo,
        p_telefono,
        p_direccion,
        p_ciudad,
        p_distrito,
        p_representante,
        v_id_entidad,
        v_codigo_entidad_local,
        v_mensaje_entidad
    );

    -- Retornar resultados de la entidad
    SET p_codigo_entidad = v_codigo_entidad_local;
    SET p_mensaje = v_mensaje_entidad;

    -- Si no se obtuvo la entidad, salir
    IF v_id_entidad IS NULL THEN
        LEAVE proc_main;
    END IF;

    -- Verificar si ya existe cliente
    IF EXISTS (SELECT 1 FROM clientes WHERE id_entidad = v_id_entidad) THEN
        SELECT id, codigo INTO v_id_cliente, p_codigo_cliente 
        FROM clientes WHERE id_entidad = v_id_entidad LIMIT 1;
        SET p_mensaje = CONCAT('La entidad ya está registrada como Cliente. Código Cliente: ', p_codigo_cliente);
        SET p_id_cliente = v_id_cliente;
        SET p_id_entidad = v_id_entidad;
        LEAVE proc_main;
    END IF;

    -- Crear cliente si no existe
    INSERT INTO clientes (id_entidad, codigo) VALUES (v_id_entidad, NULL);
    SET v_id_cliente = LAST_INSERT_ID();

    -- Generar código cliente
    SET p_codigo_cliente = CONCAT('CLI', LPAD(v_id_cliente, 6, '0'));
    UPDATE clientes
    SET codigo = p_codigo_cliente
    WHERE id = v_id_cliente;

    -- Salidas finales
    SET p_id_entidad = v_id_entidad;
    SET p_id_cliente = v_id_cliente;
    SET p_mensaje = CONCAT('Cliente registrado correctamente. Código Cliente: ', p_codigo_cliente);

END$$
DELIMITER ;


-- ========================================
-- SP: ACTUALIZAR_CLIENTE
-- Actualiza datos generales de la entidad y estado lógico del cliente.
-- ========================================
DROP PROCEDURE IF EXISTS actualizar_cliente;
DELIMITER $$
CREATE PROCEDURE actualizar_cliente (
    IN p_id_entidad INT,
    IN p_id_tipo_persona_juridica INT,
    IN p_nombre VARCHAR(128),
    IN p_sexo CHAR(1),
    IN p_documento VARCHAR(20),
    IN p_id_tipo_documento INT,
    IN p_correo VARCHAR(64),
    IN p_telefono VARCHAR(15),
    IN p_direccion VARCHAR(128),
    IN p_ciudad VARCHAR(64),
    IN p_distrito VARCHAR(64),
    IN p_representante VARCHAR(255),
    IN p_activo TINYINT,
    OUT p_mensaje VARCHAR(255)
)
proc_main: BEGIN
    DECLARE v_mensaje_entidad VARCHAR(255);
    DECLARE v_id_cliente INT;
    DECLARE v_codigo_cliente VARCHAR(20);

    -- Actualizar datos generales de la entidad (representante NULL para cliente)
    CALL actualizar_entidad_base(
        p_id_entidad,
        p_id_tipo_persona_juridica,
        p_nombre,
        p_sexo,
        p_documento,
        p_id_tipo_documento,
        p_correo,
        p_telefono,
        p_direccion,
        p_ciudad,
        p_distrito,
        p_representante,
        p_activo,
        v_mensaje_entidad
    );

    -- Si hubo error en la actualización base, devolverlo
    IF v_mensaje_entidad LIKE 'ERROR:%' THEN
        SET p_mensaje = v_mensaje_entidad;
        LEAVE proc_main;
    END IF;

    -- Obtener cliente asociado
    SELECT id, codigo
    INTO v_id_cliente, v_codigo_cliente
    FROM clientes
    WHERE id_entidad = p_id_entidad
    LIMIT 1;

    IF v_id_cliente IS NULL THEN
        SET p_mensaje = 'ERROR: No existe un cliente asociado a esa entidad.';
        LEAVE proc_main;
    END IF;

    -- Actualizar estado lógico del cliente
    UPDATE clientes
    SET activo = p_activo
    WHERE id = v_id_cliente;

    SET p_mensaje = CONCAT('Cliente actualizado correctamente. Código Cliente: ', v_codigo_cliente);
END$$
DELIMITER ;

-- ========================================
-- SP: REGISTRAR_VETERINARIO
-- Registra un veterinario asociado a una entidad.
-- Si la entidad no tiene colaborador, crea entidad + colaborador.
-- Luego registra veterinario con especialidad y CMP.
-- Genera códigos con prefijos en cada tabla.
-- ========================================
DROP PROCEDURE IF EXISTS registrar_veterinario;
DELIMITER $$

CREATE PROCEDURE registrar_veterinario (
    IN p_id_entidad BIGINT,-- IN p_id_entidad INT, -- Si es 0 o NULL, se crea entidad + colaborador
    IN p_id_tipo_persona_juridica INT,
    IN p_nombre VARCHAR(128),
    IN p_sexo CHAR(1),
    IN p_documento VARCHAR(20),
    IN p_id_tipo_documento INT,
    IN p_correo VARCHAR(64),
    IN p_telefono VARCHAR(15),
    IN p_direccion VARCHAR(128),
    IN p_ciudad VARCHAR(64),
    IN p_distrito VARCHAR(64),
    IN p_representante VARCHAR(64),
    IN p_id_especialidad INT,
    IN p_cmp VARCHAR(32),
    OUT p_codigo_entidad VARCHAR(20),
    OUT p_codigo_colaborador VARCHAR(20),
    OUT p_codigo_veterinario VARCHAR(20),
    OUT p_mensaje VARCHAR(255)
)
registro: BEGIN
    -- DECLARE v_id_tipo_entidad BIGINT DEFAULT NULL;-- ESTO YA NO EXISTE LA TABLA SE ELIMINO Y TODA RELACION
    DECLARE v_id_entidad BIGINT DEFAULT NULL;
    DECLARE v_id_colaborador BIGINT DEFAULT NULL;
    DECLARE v_id_veterinario BIGINT DEFAULT NULL;
    DECLARE v_codigo_entidad_local VARCHAR(20);
    DECLARE v_codigo_colaborador_local VARCHAR(20);
    DECLARE v_codigo_veterinario_local VARCHAR(20);

    -- Obtener id tipo entidad 'COLABORADOR'
    /*SELECT id INTO v_id_tipo_entidad FROM tipo_entidad WHERE nombre = 'COLABORADOR' LIMIT 1;
    IF v_id_tipo_entidad IS NULL THEN
        SET p_mensaje = 'ERROR: Tipo entidad COLABORADOR no encontrado.';
        LEAVE registro;
    END IF;*/

    -- Caso 1: Si p_id_entidad es NULL o 0, crear entidad + colaborador
    IF p_id_entidad IS NULL OR p_id_entidad = 0 THEN
        -- Crear entidad base (tipo colaborador)
        CALL registrar_entidad_base(
             -- v_id_tipo_entidad,
            p_id_tipo_persona_juridica,
            p_nombre,
            p_sexo,
            p_documento,
            p_id_tipo_documento,
            p_correo,
            p_telefono,
            p_direccion,
            p_ciudad,
            p_distrito,
            p_representante,
            @p_id_entidad,
            @p_codigo_entidad,
            @p_mensaje
        );

        SELECT @p_id_entidad INTO v_id_entidad;
        SELECT @p_codigo_entidad INTO v_codigo_entidad_local;
        SELECT @p_mensaje INTO p_mensaje;

        IF v_id_entidad IS NULL THEN
            -- Error, mensaje ya asignado
            LEAVE registro;
        END IF;

        -- Insertar en colaboradores sin código
        INSERT INTO colaboradores (id_entidad, codigo, activo, id_usuario, foto)
        VALUES (v_id_entidad, NULL, 1, 1, NULL); -- Ajustar id_usuario y foto según contexto

        SET v_id_colaborador = LAST_INSERT_ID();

        -- Actualizar código colaborador con prefijo 'COL'
        SET v_codigo_colaborador_local = CONCAT('COL', LPAD(v_id_colaborador, 6, '0'));
        UPDATE colaboradores SET codigo = v_codigo_colaborador_local WHERE id = v_id_colaborador;

        -- Asignar salida
        SET p_codigo_entidad = v_codigo_entidad_local;
        SET p_codigo_colaborador = v_codigo_colaborador_local;

    ELSE
        -- Caso 2: entidad existente, buscar colaborador relacionado
        SET v_id_entidad = p_id_entidad;

        SELECT id INTO v_id_colaborador
        FROM colaboradores
        WHERE id_entidad = v_id_entidad;

        IF v_id_colaborador IS NULL THEN
            -- No hay colaborador, crear uno para la entidad existente
            INSERT INTO colaboradores (id_entidad, codigo, activo, id_usuario, foto)
            VALUES (v_id_entidad, NULL, 1, 1, NULL); -- Ajustar id_usuario y foto según contexto

            SET v_id_colaborador = LAST_INSERT_ID();

            -- Actualizar código colaborador con prefijo 'COL'
            SET v_codigo_colaborador_local = CONCAT('COL', LPAD(v_id_colaborador, 6, '0'));
            UPDATE colaboradores SET codigo = v_codigo_colaborador_local WHERE id = v_id_colaborador;

            -- Obtener código entidad
            SELECT codigo INTO v_codigo_entidad_local FROM entidades WHERE id = v_id_entidad;

            SET p_codigo_entidad = v_codigo_entidad_local;
            SET p_codigo_colaborador = v_codigo_colaborador_local;
        ELSE
            -- Colaborador ya existe, obtener códigos
            SELECT codigo INTO v_codigo_colaborador_local FROM colaboradores WHERE id = v_id_colaborador;
            SELECT codigo INTO v_codigo_entidad_local FROM entidades WHERE id = v_id_entidad;

            SET p_codigo_entidad = v_codigo_entidad_local;
            SET p_codigo_colaborador = v_codigo_colaborador_local;
        END IF;
    END IF;

    -- Validar que no exista veterinario para ese colaborador
    IF EXISTS (
        SELECT 1 FROM veterinarios WHERE id_colaborador = v_id_colaborador
    ) THEN
        SET p_mensaje = CONCAT('ERROR: El colaborador ya está registrado como veterinario. Código colaborador: ', v_codigo_colaborador_local);
        LEAVE registro;
    END IF;

    -- Insertar veterinario sin código
    INSERT INTO veterinarios (id_colaborador, id_especialidad, cmp, activo)
    VALUES (v_id_colaborador, p_id_especialidad, p_cmp, 1);

    SET v_id_veterinario = LAST_INSERT_ID();

    -- Actualizar código veterinario con prefijo 'VET'
    SET v_codigo_veterinario_local = CONCAT('VET', LPAD(v_id_veterinario, 6, '0'));
    UPDATE veterinarios SET codigo = v_codigo_veterinario_local WHERE id = v_id_veterinario;

    SET p_codigo_veterinario = v_codigo_veterinario_local;

    SET p_mensaje = CONCAT('Veterinario registrado correctamente. Código veterinario: ', v_codigo_veterinario_local);
END$$

DELIMITER ;

-- ========================================
-- SP: ACTUALIZAR_VETERINARIO
-- Actualiza los datos generales en entidades,
-- los datos específicos del colaborador,
-- y los datos particulares del veterinario.
-- Incluye manejo de estado activo para eliminación lógica.
-- El mensaje final muestra los códigos (prefijos).
-- ========================================
DROP PROCEDURE IF EXISTS actualizar_veterinario;
DELIMITER $$

CREATE PROCEDURE actualizar_veterinario (
    IN p_id_entidad INT,
    IN p_id_tipo_persona_juridica INT,
    IN p_nombre VARCHAR(128),
    IN p_sexo CHAR(1),
    IN p_documento VARCHAR(20),
    IN p_id_tipo_documento INT,
    IN p_correo VARCHAR(64),
    IN p_telefono VARCHAR(15),
    IN p_direccion VARCHAR(128),
    IN p_ciudad VARCHAR(64),
    IN p_distrito VARCHAR(64),
    IN p_representante VARCHAR(64),
    IN p_id_usuario INT,
    IN p_foto VARCHAR(128),
    IN p_id_especialidad INT,
    IN p_cmp VARCHAR(32),
    IN p_activo TINYINT,
    OUT p_codigo_entidad VARCHAR(20),
    OUT p_codigo_colaborador VARCHAR(20),
    OUT p_codigo_veterinario VARCHAR(20),
    OUT p_mensaje VARCHAR(255)
)
actualizar: BEGIN
    DECLARE v_id_colaborador BIGINT;
    DECLARE v_codigo_entidad_local VARCHAR(20);
    DECLARE v_codigo_colaborador_local VARCHAR(20);
    DECLARE v_codigo_veterinario_local VARCHAR(20);

    -- Validar existencia de la entidad
    IF NOT EXISTS (SELECT 1 FROM entidades WHERE id = p_id_entidad) THEN
        SET p_mensaje = 'ERROR: La entidad especificada no existe.';
        LEAVE actualizar;
    END IF;

    -- Validar duplicidad de documento en otra entidad
    IF EXISTS (SELECT 1 FROM entidades WHERE documento = p_documento AND id <> p_id_entidad) THEN
        SET p_mensaje = 'ERROR: Ya existe otra entidad con ese número de documento.';
        LEAVE actualizar;
    END IF;

    -- Obtener ID y código del colaborador relacionado a la entidad
    SELECT id, codigo INTO v_id_colaborador, v_codigo_colaborador_local
    FROM colaboradores
    WHERE id_entidad = p_id_entidad;

    IF v_id_colaborador IS NULL THEN
        SET p_mensaje = 'ERROR: No existe un colaborador asociado a esta entidad.';
        LEAVE actualizar;
    END IF;

    -- Verificar que exista registro en veterinarios para este colaborador
    IF NOT EXISTS (SELECT 1 FROM veterinarios WHERE id_colaborador = v_id_colaborador) THEN
        SET p_mensaje = 'ERROR: Este colaborador no está registrado como veterinario.';
        LEAVE actualizar;
    END IF;

    -- Obtener códigos de entidad y veterinario
    SELECT codigo INTO v_codigo_entidad_local FROM entidades WHERE id = p_id_entidad;
    SELECT codigo INTO v_codigo_veterinario_local FROM veterinarios WHERE id_colaborador = v_id_colaborador;

    -- Actualizar datos generales de la entidad
    UPDATE entidades
    SET
        id_tipo_persona_juridica = p_id_tipo_persona_juridica,
        nombre = p_nombre,
        sexo = p_sexo,
        documento = p_documento,
        id_tipo_documento = p_id_tipo_documento,
        correo = p_correo,
        telefono = p_telefono,
        direccion = p_direccion,
        ciudad = p_ciudad,
        distrito = p_distrito,
        representante = p_representante,
        activo = p_activo
    WHERE id = p_id_entidad;

    -- Actualizar datos del colaborador
    UPDATE colaboradores
    SET
        id_usuario = p_id_usuario,
        foto = p_foto,
        activo = p_activo
    WHERE id = v_id_colaborador;

    -- Actualizar datos específicos del veterinario
    UPDATE veterinarios
    SET
        id_especialidad = p_id_especialidad,
        cmp = p_cmp,
        activo = p_activo
    WHERE id_colaborador = v_id_colaborador;

    -- Asignar códigos de salida
    SET p_codigo_entidad = v_codigo_entidad_local;
    SET p_codigo_colaborador = v_codigo_colaborador_local;
    SET p_codigo_veterinario = v_codigo_veterinario_local;

    SET p_mensaje = CONCAT(
        'Veterinario actualizado correctamente. Código veterinario: ', v_codigo_veterinario_local
    );
END$$

DELIMITER ;

-- ========================================
-- PROCEDIMIENTO: gestionar_horarios_rango
-- Aplica acción HORARIO/DESCANSO/DESASIGNAR en un rango de fechas para un colaborador
-- ========================================
DROP PROCEDURE IF EXISTS gestionar_asignar_rango;

DELIMITER $$

CREATE PROCEDURE gestionar_asignar_rango(
    IN p_id_colaborador   BIGINT,
    IN p_fecha_inicio     DATE,
    IN p_fecha_fin        DATE,
    IN p_tipo_accion      VARCHAR(20),
    IN p_id_horario_base  INT,
    IN p_id_usuario       BIGINT,
    IN p_motivo           VARCHAR(255)
)
proc_label: BEGIN
    -- Declaración de variables
    DECLARE v_fecha_actual   DATE DEFAULT p_fecha_inicio;
    DECLARE v_dia_semana_id  INT;
    DECLARE v_id_asignacion  BIGINT DEFAULT NULL;
    DECLARE v_id_detalle     BIGINT DEFAULT NULL;
    DECLARE v_hora_inicio    TIME DEFAULT NULL;
    DECLARE v_hora_fin       TIME DEFAULT NULL;
    DECLARE v_horario_creado BOOLEAN DEFAULT FALSE;

    -- Normalizar tipo de acción
    SET p_tipo_accion = UPPER(TRIM(p_tipo_accion));

    -- Validación de parámetros obligatorios
    IF p_id_colaborador IS NULL OR p_fecha_inicio IS NULL OR p_fecha_fin IS NULL THEN
        SELECT 'ERROR' AS status, 'Faltan parametros obligatorios' AS mensaje;
        LEAVE proc_label;
    END IF;

    -- Validación de rango de fechas
    IF p_fecha_fin < p_fecha_inicio THEN
        SELECT 'ERROR' AS status, 'Rango de fechas invalido' AS mensaje;
        LEAVE proc_label;
    END IF;

    -- Validación de tipo de acción
    IF p_tipo_accion NOT IN ('ASIGNAR_HORARIO', 'ASIGNAR_DESCANSO', 'RESTAURAR_BASE') THEN
        SELECT 'ERROR' AS status, 'Accion invalida. Use: ASIGNAR_HORARIO, ASIGNAR_DESCANSO o RESTAURAR_BASE' AS mensaje;
        LEAVE proc_label;
    END IF;

    -- Validación específica para ASIGNAR_HORARIO
    IF p_tipo_accion = 'ASIGNAR_HORARIO' AND (p_id_horario_base IS NULL OR p_id_horario_base <= 0) THEN
        SELECT 'ERROR' AS status, 'Debe proporcionar un ID de horario base valido' AS mensaje;
        LEAVE proc_label;
    END IF;

    -- Verificar que el horario base existe
    IF NOT EXISTS(SELECT 1 FROM horarios_base WHERE id = p_id_horario_base) THEN
        SELECT 'ERROR' AS status, CONCAT('El horario base ID ', p_id_horario_base, ' no existe') AS mensaje;
        LEAVE proc_label;
    END IF;

    -- Inicio de transacción
    START TRANSACTION;

    -- Bucle por cada fecha en el rango
    WHILE v_fecha_actual <= p_fecha_fin DO
        -- Calcular día de la semana (1=Lunes, 7=Domingo)
        SET v_dia_semana_id = CASE DAYOFWEEK(v_fecha_actual) 
                                WHEN 1 THEN 7 
                                ELSE DAYOFWEEK(v_fecha_actual) - 1 
                              END;

        -- Buscar asignación de horario base activa
        SELECT ah.id INTO v_id_asignacion
        FROM asignacion_horarios ah
        WHERE ah.id_colaborador = p_id_colaborador
          AND ah.id_dia_semana = v_dia_semana_id
          AND ah.activo = 1
          AND v_fecha_actual BETWEEN ah.fecha_inicio_vigencia 
                                AND COALESCE(ah.fecha_fin_vigencia, '9999-12-31')
        ORDER BY ah.fecha_inicio_vigencia DESC 
        LIMIT 1;

        -- ✅ NUEVO: Si NO existe asignación base, crearla automáticamente
        IF v_id_asignacion IS NULL THEN
            INSERT INTO asignacion_horarios (
                id_colaborador,
                id_horario_base,
                id_dia_semana,
                fecha_inicio_vigencia,
                fecha_fin_vigencia,
                motivo_cambio,
                activo
            ) VALUES (
                p_id_colaborador,
                p_id_horario_base,
                v_dia_semana_id,
                v_fecha_actual,
                NULL,
                CONCAT('Auto-creado por gestionar_asignar_rango: ', COALESCE(p_motivo, 'Sin motivo')),
                1
            );
            
            SET v_id_asignacion = LAST_INSERT_ID();
            SET v_horario_creado = TRUE;
        END IF;

        -- Validar que no exista registro de asistencia
        IF EXISTS(SELECT 1 FROM registro_asistencias 
                  WHERE id_colaborador = p_id_colaborador 
                    AND fecha = v_fecha_actual) THEN
            ROLLBACK;
            SELECT 'ERROR' AS status, 
                   CONCAT('Ya existe registro de asistencia para el dia ', DATE_FORMAT(v_fecha_actual, '%d/%m/%Y')) AS mensaje;
            LEAVE proc_label;
        END IF;

        -- Buscar si existe detalle de excepción
        SELECT id_detalle INTO v_id_detalle
        FROM asignacion_horarios_detalle
        WHERE id_asignacion = v_id_asignacion 
          AND fecha = v_fecha_actual;

        -- Ejecutar acción según tipo
        IF p_tipo_accion = 'RESTAURAR_BASE' THEN
            -- RESTAURAR BASE: Eliminar excepción
            IF v_id_detalle IS NOT NULL THEN
                DELETE FROM asignacion_horarios_detalle 
                WHERE id_detalle = v_id_detalle;
            END IF;

        ELSEIF p_tipo_accion = 'ASIGNAR_DESCANSO' THEN
            -- ASIGNAR DESCANSO: Crear o actualizar con horas NULL
            IF v_id_detalle IS NULL THEN
                INSERT INTO asignacion_horarios_detalle(
                    id_asignacion, fecha, hora_inicio, hora_fin, es_excepcion
                )
                VALUES(
                    v_id_asignacion, v_fecha_actual, NULL, NULL, 1
                );
            ELSE
                UPDATE asignacion_horarios_detalle 
                SET hora_inicio = NULL, 
                    hora_fin = NULL, 
                    es_excepcion = 1 
                WHERE id_detalle = v_id_detalle;
            END IF;

        ELSEIF p_tipo_accion = 'ASIGNAR_HORARIO' THEN
            -- ASIGNAR HORARIO: Crear o actualizar con horario específico
            -- Obtener horario del horario base
            SELECT hora_inicio, hora_fin 
            INTO v_hora_inicio, v_hora_fin 
            FROM horarios_base 
            WHERE id = p_id_horario_base;

            -- Validar que no sea horario de descanso
            IF v_hora_inicio IS NULL THEN
                ROLLBACK;
                SELECT 'ERROR' AS status, 
                       'El horario seleccionado es un horario de descanso' AS mensaje;
                LEAVE proc_label;
            END IF;

            -- Insertar o actualizar detalle
            IF v_id_detalle IS NULL THEN
                INSERT INTO asignacion_horarios_detalle(
                    id_asignacion, fecha, hora_inicio, hora_fin, es_excepcion
                )
                VALUES(
                    v_id_asignacion, v_fecha_actual, v_hora_inicio, v_hora_fin, 1
                );
            ELSE
                UPDATE asignacion_horarios_detalle 
                SET hora_inicio = v_hora_inicio, 
                    hora_fin = v_hora_fin, 
                    es_excepcion = 1 
                WHERE id_detalle = v_id_detalle;
            END IF;
        END IF;

        -- Avanzar al siguiente día
        SET v_fecha_actual = DATE_ADD(v_fecha_actual, INTERVAL 1 DAY);
        SET v_id_asignacion = NULL; -- Reset para el siguiente día
    END WHILE;

    -- Confirmar transacción
    COMMIT;

    -- Mensaje de éxito
    SELECT 'OK' AS status,
           CONCAT(
               CASE p_tipo_accion
                   WHEN 'RESTAURAR_BASE'   THEN 'Horario base restaurado'
                   WHEN 'ASIGNAR_DESCANSO' THEN 'Descanso asignado'
                   WHEN 'ASIGNAR_HORARIO'  THEN 'Horario asignado'
               END,
               ' del ', DATE_FORMAT(p_fecha_inicio, '%d/%m/%Y'),
               ' al ', DATE_FORMAT(p_fecha_fin, '%d/%m/%Y'),
               IF(v_horario_creado, ' (horarios base creados automaticamente)', '')
           ) AS mensaje;

END$$

DELIMITER ;
-- ========================================
-- PROCEDIMIENTO: gestionar_dia_especial
-- Controla la asignacion, desasignacion o un descanso por dia
-- ========================================
DROP PROCEDURE IF EXISTS gestionar_dia_especial;
DELIMITER $$

CREATE PROCEDURE gestionar_dia_especial(
    IN p_id_colaborador BIGINT,
    IN p_fecha          DATE,
    IN p_tipo_accion    VARCHAR(20),
    IN p_hora_inicio    TIME,
    IN p_hora_fin       TIME,
    IN p_id_usuario     BIGINT
)
gestionDia: BEGIN
    DECLARE v_id_asignacion       BIGINT DEFAULT NULL;
    DECLARE v_detalle_existente   BIGINT DEFAULT NULL;
    DECLARE v_asistencia_existente BIGINT DEFAULT NULL;
    DECLARE v_tipo_accion         VARCHAR(20);
    DECLARE v_dia_semana          INT;
    DECLARE v_nombre_dia          VARCHAR(20);
    DECLARE v_error_msg           VARCHAR(500);

    -- SOLO UN EXIT HANDLER
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        GET DIAGNOSTICS CONDITION 1
            @sqlstate = RETURNED_SQLSTATE,
            @errno = MYSQL_ERRNO,
            @text = MESSAGE_TEXT;
        
        ROLLBACK;
        
        SELECT 'ERROR' AS status, 
               CONCAT('Error SQL [', @errno, ']: ', @text) AS mensaje;
    END;

    -- ========================================
    -- VALIDACIONES INICIALES
    -- ========================================
    SET v_tipo_accion = UPPER(TRIM(p_tipo_accion));

    IF v_tipo_accion NOT IN ('HORARIO','DESCANSO','DESASIGNAR') THEN
        SELECT 'ERROR' AS status, 'Accion invalida. Use: HORARIO, DESCANSO o DESASIGNAR.' AS mensaje;
        LEAVE gestionDia;
    END IF;

    IF p_id_colaborador IS NULL OR p_fecha IS NULL THEN
        SELECT 'ERROR' AS status, 'Faltan datos obligatorios (colaborador, fecha).' AS mensaje;
        LEAVE gestionDia;
    END IF;

    IF v_tipo_accion = 'HORARIO' THEN
        IF p_hora_inicio IS NULL OR p_hora_fin IS NULL THEN
            SELECT 'ERROR' AS status, 'Para accion HORARIO se requieren hora_inicio y hora_fin.' AS mensaje;
            LEAVE gestionDia;
        END IF;
        IF p_hora_fin <= p_hora_inicio THEN
            SELECT 'ERROR' AS status, 'hora_fin debe ser mayor que hora_inicio.' AS mensaje;
            LEAVE gestionDia;
        END IF;
    END IF;

    -- ========================================
    -- OBTENER DIA DE LA SEMANA
    -- ========================================
    SET v_dia_semana = CASE DAYOFWEEK(p_fecha)
                           WHEN 1 THEN 7
                           ELSE DAYOFWEEK(p_fecha) - 1
                       END;

    SELECT nombre INTO v_nombre_dia
    FROM dias_semana
    WHERE id = v_dia_semana;

    -- ========================================
    -- BUSCAR ASIGNACION BASE ACTIVA
    -- ========================================
    SELECT ah.id INTO v_id_asignacion
    FROM asignacion_horarios ah
    WHERE ah.id_colaborador = p_id_colaborador
      AND ah.id_dia_semana = v_dia_semana
      AND ah.fecha_inicio_vigencia <= p_fecha
      AND (ah.fecha_fin_vigencia IS NULL OR ah.fecha_fin_vigencia >= p_fecha)
      AND ah.activo = 1
    LIMIT 1;

    IF v_id_asignacion IS NULL THEN
        SET v_error_msg = CONCAT(
            'No existe horario base asignado para ',
            v_nombre_dia,
            ' (', DATE_FORMAT(p_fecha, '%d/%m/%Y'), ')',
            '. Debe asignar primero un horario base para este dia.'
        );
        
        SELECT 'ERROR' AS status, v_error_msg AS mensaje;
        LEAVE gestionDia;
    END IF;

    -- ========================================
    -- VERIFICAR DETALLE EXISTENTE
    -- ========================================
    SELECT id_detalle INTO v_detalle_existente
    FROM asignacion_horarios_detalle
    WHERE id_asignacion = v_id_asignacion
      AND fecha = p_fecha
    LIMIT 1;

    -- ========================================
    -- VERIFICAR ASISTENCIA YA REGISTRADA
    -- ========================================
    SELECT id INTO v_asistencia_existente
    FROM registro_asistencias
    WHERE id_colaborador = p_id_colaborador
      AND fecha = p_fecha
    LIMIT 1;

    IF v_asistencia_existente IS NOT NULL THEN
        SET v_error_msg = CONCAT('No se puede modificar el dia ', DATE_FORMAT(p_fecha, '%d/%m/%Y'), ': ya existe asistencia registrada.');
        SELECT 'ERROR' AS status, v_error_msg AS mensaje;
        LEAVE gestionDia;
    END IF;

    -- ========================================
    -- INICIAR TRANSACCION
    -- ========================================
    START TRANSACTION;

    -- ========================================
    -- ACCION: DESASIGNAR
    -- ========================================
    IF v_tipo_accion = 'DESASIGNAR' THEN
        IF v_detalle_existente IS NOT NULL THEN
            DELETE FROM asignacion_horarios_detalle WHERE id_detalle = v_detalle_existente;
            COMMIT;
            SELECT 'OK' AS status, 'Excepcion eliminada - vuelve al horario base' AS mensaje;
            LEAVE gestionDia;
        ELSE
            COMMIT;
            SELECT 'OK' AS status, 'No habia excepcion - ya usa horario base' AS mensaje;
            LEAVE gestionDia;
        END IF;
    END IF;

    -- ========================================
    -- ACCION: DESCANSO
    -- ========================================
    IF v_tipo_accion = 'DESCANSO' THEN
        IF v_detalle_existente IS NULL THEN
            INSERT INTO asignacion_horarios_detalle (id_asignacion, fecha, hora_inicio, hora_fin, es_excepcion)
            VALUES (v_id_asignacion, p_fecha, NULL, NULL, 1);
        ELSE
            UPDATE asignacion_horarios_detalle
            SET hora_inicio = NULL,
                hora_fin    = NULL,
                es_excepcion = 1,
                actualizado_en = NOW()
            WHERE id_detalle = v_detalle_existente;
        END IF;

        COMMIT;
        SELECT 'OK' AS status, 'Descanso registrado correctamente' AS mensaje;
        LEAVE gestionDia;
    END IF;

    -- ========================================
    -- ACCION: HORARIO PERSONALIZADO
    -- ========================================
    IF v_tipo_accion = 'HORARIO' THEN
        IF v_detalle_existente IS NULL THEN
            INSERT INTO asignacion_horarios_detalle (id_asignacion, fecha, hora_inicio, hora_fin, es_excepcion)
            VALUES (v_id_asignacion, p_fecha, p_hora_inicio, p_hora_fin, 1);
        ELSE
            UPDATE asignacion_horarios_detalle
            SET hora_inicio = p_hora_inicio,
                hora_fin    = p_hora_fin,
                es_excepcion = 1,
                actualizado_en = NOW()
            WHERE id_detalle = v_detalle_existente;
        END IF;

        COMMIT;
        SELECT 'OK' AS status, 
               CONCAT('Horario personalizado ', TIME_FORMAT(p_hora_inicio,'%H:%i'), '-', TIME_FORMAT(p_hora_fin,'%H:%i'), ' asignado') AS mensaje;
        LEAVE gestionDia;
    END IF;

END gestionDia$$
DELIMITER ;

-- ========================================
-- CONSULTAR HISTORIAL DE CAMBIOS
-- Ver todos los cambios de horario de un colaborador
-- ========================================
DROP PROCEDURE IF EXISTS consultar_historial_horarios;
DELIMITER $$

CREATE PROCEDURE consultar_historial_horarios (
    IN p_id_colaborador BIGINT,
    IN p_id_dia_semana INT          -- NULL = todos los días
)
BEGIN
    SELECT 
        ah.id,
        c.id AS id_colaborador,
        e.nombre AS colaborador,
        ds.nombre AS dia,
        hb.nombre AS horario,
        CONCAT(
            TIME_FORMAT(hb.hora_inicio, '%H:%i'), 
            ' - ', 
            TIME_FORMAT(hb.hora_fin, '%H:%i')
        ) AS rango_horario,
        DATE_FORMAT(ah.fecha_inicio_vigencia, '%d/%m/%Y') AS desde,
        IFNULL(DATE_FORMAT(ah.fecha_fin_vigencia, '%d/%m/%Y'), 'ACTUAL') AS hasta,
        DATEDIFF(
            IFNULL(ah.fecha_fin_vigencia, CURDATE()), 
            ah.fecha_inicio_vigencia
        ) AS dias_vigencia,
        ah.motivo_cambio,
        IF(ah.activo = 1, 'ACTIVO', 'INACTIVO') AS estado,
        DATE_FORMAT(ah.fecha_asignacion, '%d/%m/%Y %H:%i') AS fecha_registro
    FROM asignacion_horarios ah
    JOIN colaboradores c ON c.id = ah.id_colaborador
    JOIN entidades e ON e.id = c.id_entidad
    JOIN dias_semana ds ON ds.id = ah.id_dia_semana
    JOIN horarios_base hb ON hb.id = ah.id_horario_base
    WHERE ah.id_colaborador = p_id_colaborador
      AND (p_id_dia_semana IS NULL OR ah.id_dia_semana = p_id_dia_semana)
    ORDER BY ah.fecha_inicio_vigencia DESC, ds.orden;
END$$
DELIMITER ;

-- ========================================
-- VER HORARIOS VIGENTES ACTUALES
-- Muestra qué horario tiene cada colaborador AHORA
-- ========================================
DROP PROCEDURE IF EXISTS ver_horarios_vigentes;
DELIMITER $$

CREATE PROCEDURE ver_horarios_vigentes (
    IN p_id_colaborador BIGINT
)
BEGIN
    SELECT 
        c.id AS id_colaborador,
        e.nombre AS colaborador,
        ds.nombre AS dia,
        hb.nombre AS horario,
        CASE 
            WHEN hb.hora_inicio IS NULL THEN 'DESCANSO'
            ELSE CONCAT(
                TIME_FORMAT(hb.hora_inicio, '%H:%i'), 
                ' - ', 
                TIME_FORMAT(hb.hora_fin, '%H:%i')
            )
        END AS rango,
        DATE_FORMAT(ah.fecha_inicio_vigencia, '%d/%m/%Y') AS vigente_desde,
        DATEDIFF(CURDATE(), ah.fecha_inicio_vigencia) AS dias_con_este_horario,
        CASE 
            WHEN ah.fecha_fin_vigencia IS NULL THEN 'INDEFINIDO'
            ELSE DATE_FORMAT(ah.fecha_fin_vigencia, '%d/%m/%Y')
        END AS vigente_hasta
    FROM asignacion_horarios ah
    JOIN colaboradores c ON c.id = ah.id_colaborador
    JOIN entidades e ON e.id = c.id_entidad
    JOIN dias_semana ds ON ds.id = ah.id_dia_semana
    JOIN horarios_base hb ON hb.id = ah.id_horario_base
    WHERE ah.activo = 1
      -- Muestra horarios vigentes HOY (con o sin fecha fin)
      AND ah.fecha_inicio_vigencia <= CURDATE()
      AND (ah.fecha_fin_vigencia IS NULL OR ah.fecha_fin_vigencia >= CURDATE())
      AND (p_id_colaborador IS NULL OR c.id = p_id_colaborador)
    ORDER BY e.nombre, ds.orden;
END$$
DELIMITER ;
-- ========================================
-- RESUMEN DE HORARIOS POR COLABORADOR
-- Vista consolidada de la semana completa
-- ========================================
DROP PROCEDURE IF EXISTS resumen_horarios_colaborador;
DELIMITER $$

CREATE PROCEDURE resumen_horarios_colaborador (
    IN p_id_colaborador BIGINT
)
BEGIN
    SELECT 
        c.id,
        e.nombre AS colaborador,
        MAX(CASE WHEN ds.id = 1 THEN hb.nombre END) AS lunes,
        MAX(CASE WHEN ds.id = 2 THEN hb.nombre END) AS martes,
        MAX(CASE WHEN ds.id = 3 THEN hb.nombre END) AS miercoles,
        MAX(CASE WHEN ds.id = 4 THEN hb.nombre END) AS jueves,
        MAX(CASE WHEN ds.id = 5 THEN hb.nombre END) AS viernes,
        MAX(CASE WHEN ds.id = 6 THEN hb.nombre END) AS sabado,
        MAX(CASE WHEN ds.id = 7 THEN hb.nombre END) AS domingo
    FROM colaboradores c
    JOIN entidades e ON e.id = c.id_entidad
    LEFT JOIN asignacion_horarios ah ON ah.id_colaborador = c.id 
        AND ah.activo = 1 
        AND ah.fecha_fin_vigencia IS NULL
    LEFT JOIN dias_semana ds ON ds.id = ah.id_dia_semana
    LEFT JOIN horarios_base hb ON hb.id = ah.id_horario_base
    WHERE c.id = p_id_colaborador
    GROUP BY c.id, e.nombre;
END$$
DELIMITER ;

-- ========================================
-- PROCEDIMIENTO: gestionar_asistencia_automatica
-- Registra marcaciones con asignación automática del horario vigente
-- ========================================
DROP PROCEDURE IF EXISTS gestionar_asistencia;
DELIMITER $$
CREATE PROCEDURE gestionar_asistencia(
    IN p_colaborador_id BIGINT,
    IN p_fecha DATE,
    IN p_hora TIME,
    IN p_tipo_movimiento VARCHAR(20),
    OUT p_mensaje VARCHAR(500),
    OUT p_success TINYINT(1),
    OUT p_tardanza_minutos INT,
    OUT p_estado_final VARCHAR(50)
)
proc_main: BEGIN
    DECLARE v_dia_semana_id INT;
    DECLARE v_horario_base_id INT;
    DECLARE v_hora_inicio TIME;
    DECLARE v_tolerancia_min INT DEFAULT 0;
    DECLARE v_minutos_lunch_std INT DEFAULT 60;
    DECLARE v_id_registro BIGINT DEFAULT NULL;
    DECLARE v_est_presente INT;
    DECLARE v_est_tardanza INT;
    DECLARE v_est_completado INT;
    DECLARE v_est_descanso INT;
    DECLARE v_entrada TIME DEFAULT NULL;
    DECLARE v_lunch_in TIME DEFAULT NULL;
    DECLARE v_lunch_out TIME DEFAULT NULL;
    DECLARE v_salida TIME DEFAULT NULL;
    DECLARE v_tolerancia_time TIME;
    DECLARE v_es_tarde BOOLEAN DEFAULT FALSE;
    DECLARE v_lunch_real INT DEFAULT 60;
    DECLARE v_nombre_colaborador VARCHAR(128);

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        SET p_success = 0;
        SET p_mensaje = 'Error interno en gestionar_asistencia';
        SET p_tardanza_minutos = 0;
        SET p_estado_final = '';
        
        SELECT 
            p_mensaje AS mensaje,
            p_success AS success,
            0 AS tardanza_minutos,
            '' AS estado_final,
            p_colaborador_id AS id_colaborador,
            NULL AS colaborador,
            p_hora AS hora_marcacion,
            p_tipo_movimiento AS tipo_marca;
    END;

    START TRANSACTION;

    SET v_dia_semana_id = WEEKDAY(p_fecha) + 1;

    SELECT id INTO v_est_presente FROM estado_asistencia WHERE nombre = 'PRESENTE' LIMIT 1;
    SELECT id INTO v_est_tardanza FROM estado_asistencia WHERE nombre = 'TARDANZA' LIMIT 1;
    SELECT id INTO v_est_completado FROM estado_asistencia WHERE nombre = 'COMPLETADO' LIMIT 1;
    SELECT id INTO v_est_descanso FROM estado_asistencia WHERE nombre = 'DESCANSO_SEMANAL' LIMIT 1;

    SELECT e.nombre INTO v_nombre_colaborador
    FROM colaboradores c
    JOIN entidades e ON e.id = c.id_entidad
    WHERE c.id = p_colaborador_id;

    SELECT ah.id_horario_base, hb.hora_inicio, COALESCE(hb.minutos_tolerancia_entrada,0), COALESCE(hb.minutos_lunch,60)
      INTO v_horario_base_id, v_hora_inicio, v_tolerancia_min, v_minutos_lunch_std
      FROM asignacion_horarios ah
      JOIN horarios_base hb ON hb.id = ah.id_horario_base
     WHERE ah.id_colaborador = p_colaborador_id
       AND ah.id_dia_semana = v_dia_semana_id
       AND ah.activo = 1
       AND p_fecha BETWEEN ah.fecha_inicio_vigencia AND COALESCE(ah.fecha_fin_vigencia,'9999-12-31')
     ORDER BY ah.fecha_inicio_vigencia DESC LIMIT 1;

    IF v_horario_base_id IS NULL THEN
        IF NOT EXISTS (SELECT 1 FROM registro_asistencias WHERE id_colaborador = p_colaborador_id AND fecha = p_fecha) THEN
            INSERT INTO registro_asistencias(id_colaborador, fecha, id_estado_asistencia, observaciones)
            VALUES (p_colaborador_id, p_fecha, v_est_descanso, 'Descanso semanal programado');
        END IF;
        
        SET p_success = 0;
        SET p_mensaje = 'Dia de descanso programado';
        SET p_tardanza_minutos = 0;
        SET p_estado_final = 'DESCANSO_SEMANAL';
        
        COMMIT;
        
        SELECT 
            p_mensaje AS mensaje,
            p_success AS success,
            0 AS tardanza_minutos,
            p_estado_final AS estado_final,
            p_colaborador_id AS id_colaborador,
            v_nombre_colaborador AS colaborador,
            p_hora AS hora_marcacion,
            p_tipo_movimiento AS tipo_marca;
        
        LEAVE proc_main;
    END IF;

    SELECT id, hora_entrada, hora_lunch_inicio, hora_lunch_fin, hora_salida
      INTO v_id_registro, v_entrada, v_lunch_in, v_lunch_out, v_salida
      FROM registro_asistencias
     WHERE id_colaborador = p_colaborador_id AND fecha = p_fecha;

    IF v_id_registro IS NULL THEN
        INSERT INTO registro_asistencias(id_colaborador, fecha, id_horario_base, id_estado_asistencia)
        VALUES (p_colaborador_id, p_fecha, v_horario_base_id, v_est_presente);
        SET v_id_registro = LAST_INSERT_ID();
    END IF;

    SET v_tolerancia_time = SEC_TO_TIME(v_tolerancia_min * 60);
    SET p_tardanza_minutos = 0;
    SET v_lunch_real = v_minutos_lunch_std;

    CASE UPPER(p_tipo_movimiento)
        WHEN 'ENTRADA' THEN
            IF v_entrada IS NOT NULL THEN
                SET p_success = 0;
                SET p_mensaje = 'Ya hay entrada registrada hoy';
            ELSE
                IF p_hora > ADDTIME(v_hora_inicio, v_tolerancia_time) THEN
                    SET v_es_tarde = TRUE;
                    SET p_tardanza_minutos = TIMESTAMPDIFF(MINUTE, ADDTIME(v_hora_inicio, v_tolerancia_time), p_hora);
                END IF;
                
                UPDATE registro_asistencias SET
                    hora_entrada = p_hora,
                    tardanza_minutos = p_tardanza_minutos,
                    id_estado_asistencia = IF(v_es_tarde, v_est_tardanza, v_est_presente)
                WHERE id = v_id_registro;
                
                SET p_success = 1;
                SET p_mensaje = IF(v_es_tarde, CONCAT('Entrada con ', p_tardanza_minutos, ' min de tardanza'), 'Entrada puntual');
                SET p_estado_final = IF(v_es_tarde, 'TARDANZA', 'PRESENTE');
            END IF;

        WHEN 'LUNCH_IN' THEN
            IF v_lunch_in IS NOT NULL THEN
                SET p_success = 0;
                SET p_mensaje = 'Ya inicio almuerzo hoy';
            ELSEIF v_entrada IS NULL THEN
                SET p_success = 0;
                SET p_mensaje = 'Debe marcar entrada primero';
            ELSE
                UPDATE registro_asistencias SET hora_lunch_inicio = p_hora WHERE id = v_id_registro;
                SET p_success = 1;
                SET p_mensaje = 'Inicio de almuerzo registrado';
                SET p_estado_final = 'EN_ALMUERZO';
            END IF;

        WHEN 'LUNCH_OUT' THEN
            IF v_lunch_out IS NOT NULL THEN
                SET p_success = 0;
                SET p_mensaje = 'Ya finalizo almuerzo hoy';
            ELSEIF v_lunch_in IS NULL THEN
                SET p_success = 0;
                SET p_mensaje = 'Debe iniciar almuerzo primero';
            ELSE
                SET v_lunch_real = TIMESTAMPDIFF(MINUTE, v_lunch_in, p_hora);
                UPDATE registro_asistencias SET hora_lunch_fin = p_hora, minutos_lunch = v_lunch_real WHERE id = v_id_registro;
                SET p_success = 1;
                SET p_mensaje = 'Fin de almuerzo registrado';
                SET p_estado_final = 'PRESENTE';
            END IF;

        WHEN 'SALIDA' THEN
            IF v_salida IS NOT NULL THEN
                SET p_success = 0;
                SET p_mensaje = 'Ya registro salida hoy';
            ELSEIF v_entrada IS NULL THEN
                SET p_success = 0;
                SET p_mensaje = 'No puede salir sin entrada';
            ELSE
                IF v_lunch_in IS NOT NULL AND v_lunch_out IS NOT NULL THEN
                    SET v_lunch_real = TIMESTAMPDIFF(MINUTE, v_lunch_in, v_lunch_out);
                ELSEIF v_lunch_in IS NOT NULL AND v_lunch_out IS NULL THEN
                    SET v_lunch_real = v_minutos_lunch_std;
                ELSE
                    SET v_lunch_real = 0;
                END IF;
                
                UPDATE registro_asistencias SET
                    hora_salida = p_hora,
                    minutos_trabajados = TIMESTAMPDIFF(MINUTE, v_entrada, p_hora) - v_lunch_real,
                    minutos_lunch = v_lunch_real,
                    id_estado_asistencia = v_est_completado
                WHERE id = v_id_registro;
                
                SET p_success = 1;
                SET p_mensaje = 'Salida registrada - Jornada completada';
                SET p_estado_final = 'COMPLETADO';
            END IF;

        ELSE
            SET p_success = 0;
            SET p_mensaje = 'Tipo de movimiento invalido';
    END CASE;

    IF p_success = 1 THEN
        COMMIT;
    ELSE
        ROLLBACK;
    END IF;

    SELECT 
        p_mensaje AS mensaje,
        p_success AS success,
        COALESCE(p_tardanza_minutos, 0) AS tardanza_minutos,
        COALESCE(p_estado_final, 'PRESENTE') AS estado_final,
        p_colaborador_id AS id_colaborador,
        v_nombre_colaborador AS colaborador,
        p_hora AS hora_marcacion,
        p_tipo_movimiento AS tipo_marca;

END proc_main$$
DELIMITER ;
-- ========================================
-- SP: Reporte de asistencias por rango de fechas
-- ========================================
DROP PROCEDURE IF EXISTS ver_asistencia_por_rango;
DELIMITER $$
CREATE PROCEDURE ver_asistencia_por_rango(
    IN p_fecha_inicio DATE,
    IN p_fecha_fin DATE,
    IN p_id_colaborador BIGINT, 
    IN p_id_estado INT           
)
BEGIN
    WITH RECURSIVE calendario AS (
        SELECT p_fecha_inicio AS fecha
        UNION ALL
        SELECT fecha + INTERVAL 1 DAY
        FROM calendario
        WHERE fecha + INTERVAL 1 DAY <= p_fecha_fin
    ),
    horarios_vigentes AS (
        SELECT 
            col.id AS id_colaborador,
            ent.nombre AS colaborador,
            cal.fecha,
            CASE DAYOFWEEK(cal.fecha) WHEN 1 THEN 7 ELSE DAYOFWEEK(cal.fecha)-1 END AS id_dia_semana,
            ds.nombre AS dia_semana,
            ah.id_horario_base,
            hb.nombre AS horario_programado,
            hb.hora_inicio,
            hb.hora_fin,
            COALESCE(hd.hora_inicio, hb.hora_inicio) AS hora_inicio_real,
            COALESCE(hd.hora_fin, hb.hora_fin) AS hora_fin_real,
            IF(hb.id IS NULL OR (hd.hora_inicio IS NULL AND hd.hora_fin IS NULL), 1, 0) AS es_descanso
        FROM colaboradores col
        JOIN entidades ent ON ent.id = col.id_entidad
        CROSS JOIN calendario cal
        LEFT JOIN dias_semana ds ON ds.id = WEEKDAY(cal.fecha)+1
        LEFT JOIN asignacion_horarios ah ON ah.id_colaborador = col.id
            AND ah.id_dia_semana = WEEKDAY(cal.fecha)+1
            AND ah.activo = 1
            AND cal.fecha BETWEEN ah.fecha_inicio_vigencia AND COALESCE(ah.fecha_fin_vigencia, '9999-12-31')
            AND ah.fecha_inicio_vigencia = (
                SELECT MAX(ah2.fecha_inicio_vigencia) 
                FROM asignacion_horarios ah2 
                WHERE ah2.id_colaborador = col.id 
                  AND ah2.id_dia_semana = WEEKDAY(cal.fecha)+1
                  AND ah2.activo = 1
                  AND cal.fecha >= ah2.fecha_inicio_vigencia
            )
        LEFT JOIN horarios_base hb ON hb.id = ah.id_horario_base
        LEFT JOIN asignacion_horarios_detalle hd ON hd.id_asignacion = ah.id AND hd.fecha = cal.fecha
        WHERE (p_id_colaborador IS NULL OR col.id = p_id_colaborador)
    )
    SELECT 
        hv.id_colaborador,
        hv.colaborador,
        hv.fecha,
        hv.dia_semana,
        IF(hv.es_descanso=1, 'Descanso', hv.horario_programado) AS horario,
        ra.hora_entrada,
        ra.hora_lunch_inicio,
        ra.hora_lunch_fin,
        ra.hora_salida,
        ra.minutos_trabajados,
        ra.minutos_lunch,
        ra.tardanza_minutos,
        COALESCE(ea.nombre, 
            IF(hv.es_descanso=1, 'DESCANSO_SEMANAL',
                IF(ra.id IS NULL, 'PENDIENTE', 'PRESENTE')
            )
        ) AS estado,
        hv.hora_inicio_real AS programada_inicio,
        hv.hora_fin_real AS programada_fin,
        ra.observaciones
    FROM horarios_vigentes hv
    LEFT JOIN registro_asistencias ra ON ra.id_colaborador = hv.id_colaborador AND ra.fecha = hv.fecha
    LEFT JOIN estado_asistencia ea ON ea.id = ra.id_estado_asistencia
    WHERE (p_id_estado IS NULL OR ra.id_estado_asistencia = p_id_estado)
    ORDER BY hv.fecha DESC, hv.colaborador;
END$$
DELIMITER ;


-- BLOQUE 02 PROCEDIMIENTOS ALMACENADOS CRUD

-- ========================================
-- SP: REGISTRAR_MASCOTA
-- Registra una nueva mascota validando cliente, duplicados y consistencia de datos.
-- Genera código único y crea historia clínica inicial.
-- ========================================
DROP PROCEDURE IF EXISTS registrar_mascota;
DELIMITER $$

CREATE PROCEDURE registrar_mascota (
    IN p_nombre VARCHAR(64),
    IN p_sexo CHAR(1),
    IN p_id_cliente BIGINT,
    IN p_id_raza INT,
    IN p_id_especie INT,
    IN p_fecha_nacimiento DATE,
    IN p_pelaje VARCHAR(16),
    IN p_id_tamano INT,
    IN p_id_etapa INT,
    IN p_esterilizado TINYINT,
    IN p_alergias VARCHAR(128),
    IN p_peso DECIMAL(6,2),
    IN p_chip TINYINT,
    IN p_pedigree TINYINT,
    IN p_factor_dea TINYINT,
    IN p_agresividad TINYINT,
    IN p_foto VARCHAR(255),
    OUT p_id_mascota BIGINT,
    OUT p_codigo_mascota VARCHAR(16),
    OUT p_mensaje VARCHAR(255)
)
proc_main: BEGIN
    DECLARE v_estado_activa INT;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        SET p_id_mascota = NULL;
        SET p_codigo_mascota = NULL;
        SET p_mensaje = 'ERROR: Falló el registro de mascota. Transacción revertida.';
    END;

    START TRANSACTION;

    -- Validar cliente existente
    IF NOT EXISTS (SELECT 1 FROM clientes WHERE id = p_id_cliente) THEN
        SET p_mensaje = 'ERROR: Cliente no existe.';
        ROLLBACK; LEAVE proc_main;
    END IF;

    -- Validar especie obligatoria
    IF p_id_especie IS NULL THEN
        SET p_mensaje = 'ERROR: Especie obligatoria.';
        ROLLBACK; LEAVE proc_main;
    END IF;

    -- Validar nombre obligatorio
    IF p_nombre IS NULL OR TRIM(p_nombre) = '' THEN
        SET p_mensaje = 'ERROR: Nombre de mascota obligatorio.';
        ROLLBACK; LEAVE proc_main;
    END IF;

    -- Prevenir duplicado (nombre + cliente + especie)
    IF EXISTS (
        SELECT 1 FROM mascotas 
        WHERE nombre = p_nombre 
          AND id_cliente = p_id_cliente 
          AND id_especie = p_id_especie
    ) THEN
        SET p_mensaje = 'ERROR: Ya existe una mascota con el mismo nombre para este cliente y especie.';
        ROLLBACK; LEAVE proc_main;
    END IF;

    -- Obtener estado "ACTIVA"
    SELECT id INTO v_estado_activa FROM estado_mascota WHERE nombre = 'ACTIVA' LIMIT 1;

    IF v_estado_activa IS NULL THEN
        SET p_mensaje = 'ERROR: No existe estado "ACTIVA" en catálogo estado_mascota.';
        ROLLBACK; LEAVE proc_main;
    END IF;

    -- Insertar mascota
    INSERT INTO mascotas (
        codigo, nombre, sexo, id_cliente, id_raza, id_especie,
        id_estado, fecha_nacimiento, pelaje, id_tamano, id_etapa,
        esterilizado, alergias, peso, chip, pedigree, factor_dea,
        agresividad, foto
    )
    VALUES (
        NULL, p_nombre, p_sexo, p_id_cliente, p_id_raza, p_id_especie,
        v_estado_activa, p_fecha_nacimiento, p_pelaje, p_id_tamano, p_id_etapa,
        p_esterilizado, p_alergias, p_peso, p_chip, p_pedigree, p_factor_dea,
        p_agresividad, p_foto
    );

    SET p_id_mascota = LAST_INSERT_ID();
    SET p_codigo_mascota = CONCAT('PET', LPAD(p_id_mascota, 6, '0'));

    -- Actualizar código generado
    UPDATE mascotas SET codigo = p_codigo_mascota WHERE id = p_id_mascota;

    SET p_mensaje = CONCAT('Mascota registrada correctamente con código: ', p_codigo_mascota);

    COMMIT;
END$$
DELIMITER ;

-- ========================================
-- SP: ACTUALIZAR_MASCOTA
-- Actualiza los datos generales de una mascota,
-- incluyendo cambio de estado (eliminación lógica si aplica).
-- ========================================
DROP PROCEDURE IF EXISTS actualizar_mascota;
DELIMITER $$

CREATE PROCEDURE actualizar_mascota (
    IN p_id_mascota BIGINT,              
    IN p_nombre VARCHAR(64),             
    IN p_sexo CHAR(1),                   
    IN p_id_raza INT,                    
    IN p_id_especie INT,                 
    IN p_id_estado INT,                  
    IN p_fecha_nacimiento DATE,          
    IN p_pelaje VARCHAR(16),             
    IN p_id_tamano INT,                  
    IN p_id_etapa INT,                   
    IN p_esterilizado TINYINT,           
    IN p_alergias VARCHAR(128),          
    IN p_peso DECIMAL(6,2),              
    IN p_chip TINYINT,                   
    IN p_pedigree TINYINT,               
    IN p_factor_dea TINYINT,             
    IN p_agresividad TINYINT,            
    IN p_foto VARCHAR(255),              
    OUT p_mensaje VARCHAR(255)           
)
proc_main: BEGIN
    DECLARE v_id_cliente BIGINT;         -- ID del cliente dueño de la mascota
    DECLARE v_codigo_mascota VARCHAR(16);-- Código único de la mascota

    -- Manejo de errores: ante cualquier excepción se revierte la transacción
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        SET p_mensaje = 'ERROR: Falló actualización de mascota. Transacción revertida.';
    END;

    START TRANSACTION;

    -- 1️ Validar existencia de la mascota
    IF NOT EXISTS (SELECT 1 FROM mascotas WHERE id = p_id_mascota) THEN
        SET p_mensaje = 'ERROR: Mascota no existe.';
        ROLLBACK; LEAVE proc_main;
    END IF;

    -- 2️⃣ Obtener cliente y código asociados (para validaciones posteriores y mensaje final)
    SELECT id_cliente, codigo
    INTO v_id_cliente, v_codigo_mascota
    FROM mascotas
    WHERE id = p_id_mascota;

    -- 3️⃣ Validar duplicado: mismo nombre + cliente + especie (excluyendo la misma mascota)
    IF EXISTS (
        SELECT 1 FROM mascotas
        WHERE nombre = p_nombre
          AND id_cliente = v_id_cliente
          AND id_especie = p_id_especie
          AND id <> p_id_mascota
    ) THEN
        SET p_mensaje = 'ERROR: Ya existe una mascota con el mismo nombre para este cliente y especie.';
        ROLLBACK; LEAVE proc_main;
    END IF;

    -- 4️⃣ Validar existencia de especie
    IF NOT EXISTS (SELECT 1 FROM especies WHERE id = p_id_especie) THEN
        SET p_mensaje = 'ERROR: Especie no válida.';
        ROLLBACK; LEAVE proc_main;
    END IF;

    -- 5️ Validar existencia del estado
    IF NOT EXISTS (SELECT 1 FROM estado_mascota WHERE id = p_id_estado) THEN
        SET p_mensaje = 'ERROR: Estado no válido.';
        ROLLBACK; LEAVE proc_main;
    END IF;

    -- 6️⃣ Actualizar datos generales y estado lógico
    UPDATE mascotas
    SET nombre = p_nombre,
        sexo = p_sexo,
        id_raza = p_id_raza,
        id_especie = p_id_especie,
        id_estado = p_id_estado,
        fecha_nacimiento = p_fecha_nacimiento,
        pelaje = p_pelaje,
        id_tamano = p_id_tamano,
        id_etapa = p_id_etapa,
        esterilizado = p_esterilizado,
        alergias = p_alergias,
        peso = p_peso,
        chip = p_chip,
        pedigree = p_pedigree,
        factor_dea = p_factor_dea,
        agresividad = p_agresividad,
        foto = p_foto,
        fecha_modificacion = NOW()
    WHERE id = p_id_mascota;

    -- 7️ Generar mensaje final adaptado al cambio de estado (actualización o eliminación lógica)
    IF (SELECT nombre FROM estado_mascota WHERE id = p_id_estado) LIKE 'INACTIVA%' THEN
        SET p_mensaje = CONCAT('Mascota ', v_codigo_mascota, ' desactivada (eliminación lógica).');
    ELSE
        SET p_mensaje = CONCAT('Mascota actualizada correctamente. Código: ', v_codigo_mascota);
    END IF;

    COMMIT;
END$$
DELIMITER ;

-- ========================================
-- SP: REGISTRAR_MEDICAMENTO_MASCOTA
-- Registra la administración de un medicamento a una mascota,
-- validando duplicados y relaciones referenciales.
-- ========================================
DROP PROCEDURE IF EXISTS registrar_medicamento_mascota;
DELIMITER $$

CREATE PROCEDURE registrar_medicamento_mascota (
    IN p_id_mascota BIGINT,              
    IN p_id_medicamento INT,             
    IN p_id_via INT,                     
    IN p_dosis VARCHAR(32),              
    IN p_fecha_aplicacion DATE,          
    IN p_id_colaborador BIGINT,          
    IN p_id_veterinario BIGINT,          
    IN p_observaciones VARCHAR(64),      
    OUT p_mensaje VARCHAR(255)           
)
proc_main: BEGIN
    DECLARE v_codigo_registro VARCHAR(16);
    DECLARE v_nombre_medicamento VARCHAR(64);
    DECLARE v_nuevo_id BIGINT DEFAULT 0;
    DECLARE v_sqlstate CHAR(5);
    DECLARE v_sqlmsg TEXT;

    -- Manejo de errores con detalle real
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        GET DIAGNOSTICS CONDITION 1
            v_sqlstate = RETURNED_SQLSTATE,
            v_sqlmsg = MESSAGE_TEXT;
        ROLLBACK;
        SET p_mensaje = CONCAT('ERROR SQL: [', v_sqlstate, '] ', v_sqlmsg);
    END;

    START TRANSACTION;

    -- 1️⃣ Validar existencia de mascota
    IF NOT EXISTS (SELECT 1 FROM mascotas WHERE id = p_id_mascota) THEN
        SET p_mensaje = 'ERROR: Mascota no existente.';
        ROLLBACK; LEAVE proc_main;
    END IF;

    -- 2️⃣ Validar existencia de medicamento
    IF NOT EXISTS (SELECT 1 FROM medicamentos WHERE id = p_id_medicamento) THEN
        SET p_mensaje = 'ERROR: Medicamento no válido.';
        ROLLBACK; LEAVE proc_main;
    END IF;

    -- 3️⃣ Validar existencia de vía de aplicación
    IF NOT EXISTS (SELECT 1 FROM vias_aplicacion WHERE id = p_id_via) THEN
        SET p_mensaje = 'ERROR: Vía de aplicación no válida.';
        ROLLBACK; LEAVE proc_main;
    END IF;

    -- 4️⃣ Validar duplicado
    IF EXISTS (
        SELECT 1 FROM medicamentos_mascota
        WHERE id_mascota = p_id_mascota
          AND id_medicamento = p_id_medicamento
          AND fecha_aplicacion = p_fecha_aplicacion
    ) THEN
        SET p_mensaje = 'ERROR: Ya existe un registro para este medicamento en esa fecha.';
        ROLLBACK; LEAVE proc_main;
    END IF;

    -- 5️⃣ Calcular próximo ID de forma segura
    SELECT IFNULL(MAX(id), 0) + 1 INTO v_nuevo_id FROM medicamentos_mascota;

    -- 6️⃣ Insertar nuevo registro
    INSERT INTO medicamentos_mascota (
        codigo, id_mascota, id_medicamento, id_via, dosis,
        fecha_aplicacion, id_colaborador, id_veterinario, observaciones
    )
    VALUES (
        CONCAT('MEDM', LPAD(v_nuevo_id, 6, '0')),
        p_id_mascota,
        p_id_medicamento,
        p_id_via,
        p_dosis,
        p_fecha_aplicacion,
        p_id_colaborador,
        p_id_veterinario,
        p_observaciones
    );

    -- 7️⃣ Obtener el código insertado
    SELECT codigo INTO v_codigo_registro 
    FROM medicamentos_mascota 
    WHERE id = LAST_INSERT_ID();

    -- 8️⃣ Obtener nombre del medicamento
    SELECT nombre INTO v_nombre_medicamento FROM medicamentos WHERE id = p_id_medicamento;

    COMMIT;

    -- 9️⃣ Mensaje final
    SET p_mensaje = CONCAT('Medicamento "', v_nombre_medicamento,
                            '" registrado correctamente. Código del registro: ', v_codigo_registro, '.');
END$$
DELIMITER ;



-- ========================================
-- SP: ACTUALIZAR_MEDICAMENTO_MASCOTA
-- Actualiza la información del medicamento aplicado a una mascota
-- o realiza eliminación lógica mediante campo activo.
-- ========================================
DROP PROCEDURE IF EXISTS actualizar_medicamento_mascota;
DELIMITER $$

CREATE PROCEDURE actualizar_medicamento_mascota (
    IN p_id_registro INT,                
    IN p_id_mascota BIGINT,              
    IN p_id_medicamento INT,             
    IN p_id_via INT,                     
    IN p_dosis VARCHAR(32),              
    IN p_fecha_aplicacion DATE,          
    IN p_id_colaborador BIGINT,          
    IN p_id_veterinario BIGINT,          
    IN p_observaciones VARCHAR(64),      
    IN p_activo TINYINT,                 
    OUT p_mensaje VARCHAR(255)          
)
proc_main: BEGIN
    DECLARE v_codigo_registro VARCHAR(16);
    DECLARE v_codigo_mascota VARCHAR(16);
    DECLARE v_nombre_medicamento VARCHAR(64);

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        GET DIAGNOSTICS CONDITION 1 
            p_mensaje = MESSAGE_TEXT;
    END;

    START TRANSACTION;

    IF NOT EXISTS (SELECT 1 FROM medicamentos_mascota WHERE id = p_id_registro) THEN
        SET p_mensaje = 'ERROR: Registro no existente.';
        ROLLBACK; LEAVE proc_main;
    END IF;

SELECT 
    codigo
INTO v_codigo_registro FROM
    medicamentos_mascota
WHERE
    id = p_id_registro;
SELECT 
    codigo
INTO v_codigo_mascota FROM
    mascotas
WHERE
    id = p_id_mascota;
SELECT 
    nombre
INTO v_nombre_medicamento FROM
    medicamentos
WHERE
    id = p_id_medicamento;

UPDATE medicamentos_mascota 
SET 
    id_mascota = p_id_mascota,
    id_medicamento = p_id_medicamento,
    id_via = p_id_via,
    dosis = p_dosis,
    fecha_aplicacion = p_fecha_aplicacion,
    id_colaborador = p_id_colaborador,
    id_veterinario = p_id_veterinario,
    observaciones = p_observaciones,
    fecha_modificacion = NOW(),
    activo = p_activo
WHERE
    id = p_id_registro;

    COMMIT;

    IF p_activo = 0 THEN
        SET p_mensaje = CONCAT('Registro ', v_codigo_registro,
                               ' desactivado (eliminación lógica).');
    ELSE
        SET p_mensaje = CONCAT('Registro ', v_codigo_registro,
                               ' actualizado correctamente (', v_nombre_medicamento,
                               ' - Mascota ', v_codigo_mascota, ').');
    END IF;
END$$
DELIMITER ;


-- ========================================
-- SP: REGISTRAR_VACUNA_MASCOTA
-- Registra una nueva vacuna aplicada a una mascota.
-- ========================================
DROP PROCEDURE IF EXISTS registrar_vacuna_mascota;
DELIMITER $$

CREATE PROCEDURE registrar_vacuna_mascota(
    IN p_id_mascota BIGINT,
    IN p_id_vacuna INT,
    IN p_id_via INT,
    IN p_dosis VARCHAR(32),
    IN p_fecha_aplicacion DATE,
    IN p_durabilidad_anios INT,
    IN p_id_colaborador BIGINT,
    IN p_id_veterinario BIGINT,
    IN p_observaciones VARCHAR(64),
    OUT p_mensaje VARCHAR(255)
)
proc_main: BEGIN
    DECLARE v_codigo_registro VARCHAR(16);
    DECLARE v_nombre_vacuna VARCHAR(64);
    DECLARE v_nuevo_id BIGINT DEFAULT 0;
    DECLARE v_sqlstate CHAR(5);
    DECLARE v_sqlmsg TEXT;

    -- Manejo de errores con detalle
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        GET DIAGNOSTICS CONDITION 1
            v_sqlstate = RETURNED_SQLSTATE,
            v_sqlmsg = MESSAGE_TEXT;
        ROLLBACK;
        SET p_mensaje = CONCAT('ERROR SQL: [', v_sqlstate, '] ', v_sqlmsg);
    END;

    START TRANSACTION;

    -- 1️⃣ Validar existencia de mascota
    IF NOT EXISTS (SELECT 1 FROM mascotas WHERE id = p_id_mascota) THEN
        SET p_mensaje = 'ERROR: Mascota no existente.';
        ROLLBACK; LEAVE proc_main;
    END IF;

    -- 2️⃣ Validar existencia de vacuna
    IF NOT EXISTS (SELECT 1 FROM vacunas WHERE id = p_id_vacuna) THEN
        SET p_mensaje = 'ERROR: Vacuna no válida.';
        ROLLBACK; LEAVE proc_main;
    END IF;

    -- 3️⃣ Validar existencia de vía
    IF NOT EXISTS (SELECT 1 FROM vias_aplicacion WHERE id = p_id_via) THEN
        SET p_mensaje = 'ERROR: Vía de aplicación no válida.';
        ROLLBACK; LEAVE proc_main;
    END IF;

    -- 4️⃣ Validar duplicado (misma vacuna y fecha)
    IF EXISTS (
        SELECT 1 FROM vacunas_mascota
        WHERE id_mascota = p_id_mascota
          AND id_vacuna = p_id_vacuna
          AND fecha_aplicacion = p_fecha_aplicacion
    ) THEN
        SET p_mensaje = 'ERROR: Ya existe un registro de esta vacuna en esa fecha.';
        ROLLBACK; LEAVE proc_main;
    END IF;

    -- 5️⃣ Calcular nuevo ID para generar código
    SELECT IFNULL(MAX(id), 0) + 1 INTO v_nuevo_id FROM vacunas_mascota;

    -- 6️⃣ Insertar nuevo registro
    INSERT INTO vacunas_mascota (
        codigo, id_mascota, id_vacuna, id_via, dosis,
        fecha_aplicacion, durabilidad_anios, proxima_dosis,
        id_colaborador, id_veterinario, observaciones, activo
    )
    VALUES (
        CONCAT('VACM', LPAD(v_nuevo_id, 6, '0')),
        p_id_mascota,
        p_id_vacuna,
        p_id_via,
        p_dosis,
        p_fecha_aplicacion,
        p_durabilidad_anios,
        DATE_ADD(p_fecha_aplicacion, INTERVAL p_durabilidad_anios YEAR),
        p_id_colaborador,
        p_id_veterinario,
        p_observaciones,
        1
    );

    -- 7️⃣ Obtener código insertado
    SELECT codigo INTO v_codigo_registro 
    FROM vacunas_mascota 
    WHERE id = LAST_INSERT_ID();

    -- 8️⃣ Obtener nombre de la vacuna
    SELECT nombre INTO v_nombre_vacuna FROM vacunas WHERE id = p_id_vacuna;

    COMMIT;

    -- 9️⃣ Mensaje final
    SET p_mensaje = CONCAT('Vacuna "', v_nombre_vacuna,
                            '" registrada correctamente. Código del registro: ', v_codigo_registro, '.');
END$$

DELIMITER ;


-- ========================================
-- SP: ACTUALIZAR_VACUNA_MASCOTA
-- Actualiza los datos de una vacuna aplicada o realiza
-- la eliminación lógica del registro si corresponde.
-- ========================================
DROP PROCEDURE IF EXISTS actualizar_vacuna_mascota;
DELIMITER $$

CREATE PROCEDURE actualizar_vacuna_mascota(
    IN p_id_vacuna_mascota INT,
    IN p_id_vacuna INT,
    IN p_id_via INT,
    IN p_dosis VARCHAR(32),
    IN p_fecha_aplicacion DATE,
    IN p_durabilidad_anios INT,
    IN p_proxima_dosis DATE,
    IN p_id_colaborador BIGINT,
    IN p_id_veterinario BIGINT,
    IN p_observaciones VARCHAR(128),
    IN p_activo TINYINT,
    OUT p_mensaje VARCHAR(255)
)
proc_main: BEGIN
    DECLARE v_codigo VARCHAR(16);
    DECLARE v_nombre_vacuna VARCHAR(64);
    DECLARE v_nombre_mascota VARCHAR(64);

    DECLARE EXIT HANDLER FOR SQLEXCEPTION 
    BEGIN
        ROLLBACK;
        GET DIAGNOSTICS CONDITION 1 
            p_mensaje = MESSAGE_TEXT;
    END;

    START TRANSACTION;

    IF NOT EXISTS (SELECT 1 FROM vacunas_mascota WHERE id = p_id_vacuna_mascota) THEN
        SET p_mensaje = 'ERROR: Registro de vacuna no existe.';
        ROLLBACK; LEAVE proc_main;
    END IF;

    IF NOT EXISTS (SELECT 1 FROM vacunas WHERE id = p_id_vacuna) THEN
        SET p_mensaje = 'ERROR: Vacuna no válida.';
        ROLLBACK; LEAVE proc_main;
    END IF;

    IF NOT EXISTS (SELECT 1 FROM vias_aplicacion WHERE id = p_id_via) THEN
        SET p_mensaje = 'ERROR: Vía de aplicación no válida.';
        ROLLBACK; LEAVE proc_main;
    END IF;

    SELECT codigo INTO v_codigo FROM vacunas_mascota WHERE id = p_id_vacuna_mascota;
    SELECT v.nombre, m.nombre
    INTO v_nombre_vacuna, v_nombre_mascota
    FROM vacunas_mascota vm
    JOIN vacunas v ON vm.id_vacuna = v.id
    JOIN mascotas m ON vm.id_mascota = m.id
    WHERE vm.id = p_id_vacuna_mascota;

    UPDATE vacunas_mascota
    SET id_vacuna = p_id_vacuna,
        id_via = p_id_via,
        dosis = p_dosis,
        fecha_aplicacion = p_fecha_aplicacion,
        durabilidad_anios = p_durabilidad_anios,
        proxima_dosis = p_proxima_dosis,
        id_colaborador = p_id_colaborador,
        id_veterinario = p_id_veterinario,
        observaciones = p_observaciones,
        fecha_modificacion = NOW()
    WHERE id = p_id_vacuna_mascota;

    IF p_activo = 0 THEN
        UPDATE vacunas_mascota SET activo = 0, fecha_modificacion = NOW() WHERE id = p_id_vacuna_mascota;
        SET p_mensaje = CONCAT('Vacuna "', v_nombre_vacuna, '" para la mascota "', v_nombre_mascota, '" desactivada.');
    ELSE
        SET p_mensaje = CONCAT('Vacuna "', v_nombre_vacuna, '" actualizada correctamente. Código: ', v_codigo);
    END IF;

    COMMIT;
END$$
DELIMITER ;

-- ========================================
-- SP 1: GESTIONAR AGENDA (Crear/Actualizar)
-- ========================================
DROP PROCEDURE IF EXISTS sp_gestionar_agenda;

DELIMITER $$

CREATE PROCEDURE sp_gestionar_agenda(

    IN p_accion VARCHAR(10),
    IN p_id_agenda BIGINT,
    IN p_id_cliente BIGINT,
    IN p_id_mascota BIGINT,
    IN p_id_medio_solicitud INT,
    IN p_fecha DATE,
    IN p_hora TIME,
    IN p_duracion_estimada_min INT,
    IN p_id_estado INT,
    IN p_abono_inicial DECIMAL(10,2),
    IN p_total_cita DECIMAL(10,2),
    IN p_observaciones VARCHAR(256),

    OUT p_id_resultado BIGINT,
    OUT p_codigo VARCHAR(16),
    OUT p_mensaje VARCHAR(255)

)

main_block: BEGIN

    DECLARE v_existe_cita INT DEFAULT 0;
    DECLARE v_nuevo_codigo VARCHAR(16);
    DECLARE v_estado_actual INT;

    SET p_accion = UPPER(TRIM(p_accion));

    -- =========================================
    -- VALIDACIONES GENERALES
    -- =========================================

    IF p_accion NOT IN ('CREAR', 'ACTUALIZAR') THEN

        SET p_mensaje =
        'ERROR: Acción inválida';

        LEAVE main_block;

    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM clientes
        WHERE id = p_id_cliente
    ) THEN

        SET p_mensaje =
        'ERROR: Cliente no existe';

        LEAVE main_block;

    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM mascotas
        WHERE id = p_id_mascota
    ) THEN

        SET p_mensaje =
        'ERROR: Mascota no existe';

        LEAVE main_block;

    END IF;

    IF p_id_medio_solicitud IS NOT NULL
    AND NOT EXISTS (
        SELECT 1
        FROM medio_solicitud
        WHERE id = p_id_medio_solicitud
    ) THEN

        SET p_mensaje =
        'ERROR: Medio solicitud inválido';

        LEAVE main_block;

    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM estado_agenda
        WHERE id = p_id_estado
    ) THEN

        SET p_mensaje =
        'ERROR: Estado agenda inválido';

        LEAVE main_block;

    END IF;

    IF p_fecha < CURDATE() THEN

        SET p_mensaje =
        'ERROR: Fecha inválida';

        LEAVE main_block;

    END IF;

    IF p_duracion_estimada_min < 0 THEN

        SET p_mensaje =
        'ERROR: Duración inválida';

        LEAVE main_block;

    END IF;

    IF p_abono_inicial < 0 THEN

        SET p_mensaje =
        'ERROR: Abono inválido';

        LEAVE main_block;

    END IF;

    -- =========================================
    -- CREAR
    -- =========================================

    IF p_accion = 'CREAR' THEN

        SELECT COUNT(*)
        INTO v_existe_cita
        FROM agenda
        WHERE id_mascota = p_id_mascota
        AND fecha = p_fecha
        AND hora = p_hora
        AND id_estado NOT IN (4,6);

        IF v_existe_cita > 0 THEN

            SET p_mensaje =
            'ERROR: Ya existe una cita';

            LEAVE main_block;

        END IF;

        -- GENERAR CÓDIGO
        SET v_nuevo_codigo =
            CONCAT(
                'AG-',
                LPAD(
                    FLOOR(1 + RAND() * 999999),
                    6,
                    '0'
                )
            );

        WHILE EXISTS (
            SELECT 1
            FROM agenda
            WHERE codigo = v_nuevo_codigo
        ) DO

            SET v_nuevo_codigo =
                CONCAT(
                    'AG-',
                    LPAD(
                        FLOOR(1 + RAND() * 999999),
                        6,
                        '0'
                    )
                );

        END WHILE;

        INSERT INTO agenda(

            codigo,
            id_cliente,
            id_mascota,
            id_medio_solicitud,
            fecha,
            hora,
            duracion_estimada_min,
            abono_inicial,
            total_cita,
            id_estado,
            observaciones

        )
        VALUES(

            v_nuevo_codigo,
            p_id_cliente,
            p_id_mascota,
            p_id_medio_solicitud,
            p_fecha,
            p_hora,
            p_duracion_estimada_min,
            p_abono_inicial,
            p_total_cita,
            p_id_estado,
            p_observaciones

        );

        SET p_id_resultado = LAST_INSERT_ID();

        SET p_codigo = v_nuevo_codigo;

        SET p_mensaje =
            CONCAT(
                'Cita ',
                v_nuevo_codigo,
                ' creada correctamente'
            );

    -- =========================================
    -- ACTUALIZAR
    -- =========================================

    ELSEIF p_accion = 'ACTUALIZAR' THEN

        IF p_id_agenda IS NULL THEN

            SET p_mensaje =
            'ERROR: Debe enviar ID';

            LEAVE main_block;

        END IF;

        IF NOT EXISTS (
            SELECT 1
            FROM agenda
            WHERE id = p_id_agenda
        ) THEN

            SET p_mensaje =
            'ERROR: Cita no existe';

            LEAVE main_block;

        END IF;

        SELECT id_estado
        INTO v_estado_actual
        FROM agenda
        WHERE id = p_id_agenda;

        IF v_estado_actual IN (4,5) THEN

            SET p_mensaje =
            'ERROR: No se puede actualizar';

            LEAVE main_block;

        END IF;

        UPDATE agenda
        SET
            id_cliente = p_id_cliente,
            id_mascota = p_id_mascota,
            id_medio_solicitud = p_id_medio_solicitud,
            fecha = p_fecha,
            hora = p_hora,
            duracion_estimada_min = p_duracion_estimada_min,
            abono_inicial = p_abono_inicial,
            total_cita = p_total_cita,
            id_estado = p_id_estado,
            observaciones = p_observaciones
        WHERE id = p_id_agenda;

        SELECT codigo
        INTO p_codigo
        FROM agenda
        WHERE id = p_id_agenda;

        SET p_id_resultado = p_id_agenda;

        SET p_mensaje =
            CONCAT(
                'Cita ',
                p_codigo,
                ' actualizada correctamente'
            );

    END IF;

END$$

DELIMITER ;

-- ========================================
-- SP 2: GESTIONAR INGRESO SERVICIO (Crear/Actualizar/Eliminar)
-- ========================================
DROP PROCEDURE IF EXISTS sp_gestionar_ingreso_servicio;
DELIMITER $$

CREATE PROCEDURE sp_gestionar_ingreso_servicio(
    IN p_accion VARCHAR(10),
    IN p_id_ingreso BIGINT,
    IN p_id_agenda BIGINT,
    IN p_id_servicio INT,
    IN p_id_colaborador BIGINT,
    IN p_id_veterinario BIGINT,
    IN p_cantidad INT,
    IN p_duracion_min INT,
    IN p_valor_servicio DECIMAL(10,2),
    IN p_observaciones VARCHAR(128),
    OUT p_id_resultado BIGINT,
    OUT p_codigo VARCHAR(16),
    OUT p_nuevo_total_cita DECIMAL(10,2),
    OUT p_mensaje VARCHAR(255)
)
main_block: BEGIN
    DECLARE v_nuevo_codigo VARCHAR(16);
    DECLARE v_estado_cita INT;
    DECLARE v_existe_servicio INT DEFAULT 0;
    DECLARE v_requiere_sala BIT DEFAULT 0;
    DECLARE v_sala_libre BIGINT DEFAULT NULL;
    DECLARE v_sala_actual BIGINT DEFAULT NULL;
    
    -- Variables para almacenar los datos de la cita y evitar subconsultas anidadas
    DECLARE v_fecha_cita DATE;
    DECLARE v_hora_cita TIME;
    
    SET p_accion = UPPER(TRIM(p_accion));
    
    -- ========================================
    -- VALIDACIONES GENERALES
    -- ========================================
    IF p_accion NOT IN ('CREAR', 'ACTUALIZAR', 'ELIMINAR') THEN
        SET p_mensaje = 'ERROR: Acción no válida. Use "CREAR", "ACTUALIZAR" o "ELIMINAR".';
        LEAVE main_block;
    END IF;
    
    IF NOT EXISTS (SELECT 1 FROM agenda WHERE id = p_id_agenda) THEN
        SET p_mensaje = 'ERROR: Cita no existe.';
        LEAVE main_block;
    END IF;
    
    -- Almacenamos el estado, la fecha y hora de la cita en variables
    SELECT id_estado, fecha, hora 
    INTO v_estado_cita, v_fecha_cita, v_hora_cita 
    FROM agenda 
    WHERE id = p_id_agenda;
    
    IF v_estado_cita IN (4, 5) THEN -- CANCELADA, ATENDIDA
        SET p_mensaje = 'ERROR: No se pueden agregar servicios a una cita cancelada o atendida.';
        LEAVE main_block;
    END IF;
    
    -- ========================================
    -- CREAR NUEVO SERVICIO
    -- ========================================
    IF p_accion = 'CREAR' THEN
        
        IF NOT EXISTS (SELECT 1 FROM servicios WHERE id = p_id_servicio) THEN
            SET p_mensaje = 'ERROR: Servicio no existe.';
            LEAVE main_block;
        END IF;
        
        IF p_id_colaborador IS NOT NULL AND NOT EXISTS (SELECT 1 FROM colaboradores WHERE id = p_id_colaborador) THEN
            SET p_mensaje = 'ERROR: Colaborador no existe.';
            LEAVE main_block;
        END IF;
        
        IF p_id_veterinario IS NOT NULL AND NOT EXISTS (SELECT 1 FROM veterinarios WHERE id = p_id_veterinario) THEN
            SET p_mensaje = 'ERROR: Veterinario no existe.';
            LEAVE main_block;
        END IF;
        
        IF p_id_colaborador IS NOT NULL AND p_id_veterinario IS NOT NULL THEN
            SET p_mensaje = 'ERROR: No puede asignar colaborador y veterinario al mismo tiempo.';
            LEAVE main_block;
        END IF;
        
        IF p_cantidad <= 0 THEN
            SET p_mensaje = 'ERROR: La cantidad debe ser mayor a 0.';
            LEAVE main_block;
        END IF;
        
        IF p_valor_servicio <= 0 THEN
            SET p_mensaje = 'ERROR: El valor del servicio debe ser mayor a 0.';
            LEAVE main_block;
        END IF;
        
        SELECT COUNT(*) INTO v_existe_servicio
        FROM ingresos_servicios
        WHERE id_agenda = p_id_agenda
          AND id_servicio = p_id_servicio;
        
        IF v_existe_servicio > 0 THEN
            SET p_mensaje = 'ERROR: Este servicio ya fue agregado a la cita. Use ACTUALIZAR para modificarlo.';
            LEAVE main_block;
        END IF;
        
        -- Generar código único
        SET v_nuevo_codigo = CONCAT('IS-', LPAD(FLOOR(1 + RAND() * 999999), 6, '0'));
        
        WHILE EXISTS (SELECT 1 FROM ingresos_servicios WHERE codigo = v_nuevo_codigo) DO
            SET v_nuevo_codigo = CONCAT('IS-', LPAD(FLOOR(1 + RAND() * 999999), 6, '0'));
        END WHILE;

      -- =========================================
-- VALIDAR DISPONIBILIDAD DEL RESPONSABLE
-- (Colaborador o Veterinario)
-- =========================================

-- Si viene un veterinario, obtener su colaborador
IF p_id_veterinario IS NOT NULL THEN

    SELECT id_colaborador
    INTO p_id_colaborador
    FROM veterinarios
    WHERE id = p_id_veterinario;

END IF;

-- Validar disponibilidad del colaborador
IF p_id_colaborador IS NOT NULL THEN

SELECT COUNT(*)
INTO v_existe_servicio
FROM ingresos_servicios i
INNER JOIN agenda a
    ON a.id = i.id_agenda
WHERE i.id_colaborador = p_id_colaborador
  AND a.fecha = v_fecha_cita
  AND a.hora = v_hora_cita
  AND a.id <> p_id_agenda          -- Ignorar la agenda actual
  AND a.id_estado NOT IN (4, 6);

    IF v_existe_servicio > 0 THEN

        SET p_mensaje = CONCAT(
            'ERROR: Colaborador ocupado. Coincidencias encontradas: ',
            v_existe_servicio
        );

        LEAVE main_block;

    END IF;

END IF;

       -- ==========================
-- NUEVA LÓGICA DE SALAS
-- ==========================

SELECT requiere_sala
INTO v_requiere_sala
FROM servicios
WHERE id = p_id_servicio;

IF v_requiere_sala = 1 THEN

    SELECT id_sala
    INTO v_sala_actual
    FROM agenda
    WHERE id = p_id_agenda;

    IF v_sala_actual IS NULL THEN

        SET v_sala_libre = NULL;

        SELECT s.id
        INTO v_sala_libre
        FROM salas s
        WHERE s.activo = 1
          AND s.id NOT IN (
                SELECT DISTINCT a.id_sala
                FROM agenda a
                WHERE a.fecha = v_fecha_cita
                  AND a.hora = v_hora_cita
                  AND a.id_sala IS NOT NULL
                  AND a.id_estado NOT IN (4,6)
                  AND a.id <> p_id_agenda
          )
        LIMIT 1;

        IF v_sala_libre IS NULL THEN
            SET p_mensaje = 'ERROR: No existen salas disponibles.';
            LEAVE main_block;
        END IF;

        UPDATE agenda
        SET id_sala = v_sala_libre
        WHERE id = p_id_agenda;

    ELSE

        SET v_sala_libre = v_sala_actual;

    END IF;

END IF;
        
        -- Inserción del registro del servicio
        INSERT INTO ingresos_servicios (
            codigo, id_agenda, id_servicio, id_colaborador, id_veterinario,
            cantidad, duracion_min, valor_servicio, observaciones
        ) VALUES (
            v_nuevo_codigo, p_id_agenda, p_id_servicio, p_id_colaborador, p_id_veterinario,
            p_cantidad, p_duracion_min, p_valor_servicio, p_observaciones
        );
        
        SET p_id_resultado = LAST_INSERT_ID();
        SET p_codigo = v_nuevo_codigo;
        
        -- Actualizar total de la cita
        UPDATE agenda SET
            total_cita = (
                SELECT COALESCE(SUM(cantidad * valor_servicio), 0)
                FROM ingresos_servicios
                WHERE id_agenda = p_id_agenda
            )
        WHERE id = p_id_agenda;
        
        SELECT total_cita INTO p_nuevo_total_cita FROM agenda WHERE id = p_id_agenda;
        SET p_mensaje = CONCAT('Servicio ', v_nuevo_codigo, ' agregado exitosamente.');
    
    -- ========================================
    -- ACTUALIZAR SERVICIO EXISTENTE
    -- ========================================
    
    ELSEIF p_accion = 'ACTUALIZAR' THEN
        
        IF p_id_ingreso IS NULL THEN
            SET p_mensaje = 'ERROR: Debe proporcionar el ID del servicio a actualizar.';
            LEAVE main_block;
        END IF;
        
        IF NOT EXISTS (SELECT 1 FROM ingresos_servicios WHERE id = p_id_ingreso) THEN
            SET p_mensaje = 'ERROR: Servicio no existe.';
            LEAVE main_block;
        END IF;
        
        IF p_id_colaborador IS NOT NULL AND NOT EXISTS (SELECT 1 FROM colaboradores WHERE id = p_id_colaborador) THEN
            SET p_mensaje = 'ERROR: Colaborador no existe.';
            LEAVE main_block;
        END IF;
        
        IF p_id_veterinario IS NOT NULL AND NOT EXISTS (SELECT 1 FROM veterinarios WHERE id = p_id_veterinario) THEN
            SET p_mensaje = 'ERROR: Veterinario no existe.';
            LEAVE main_block;
        END IF;
        
        IF p_cantidad <= 0 THEN
            SET p_mensaje = 'ERROR: La cantidad debe ser mayor a 0.';
            LEAVE main_block;
        END IF;
        
        IF p_valor_servicio <= 0 THEN
            SET p_mensaje = 'ERROR: El valor del servicio debe ser mayor a 0.';
            LEAVE main_block;
        END IF;
        
-- =========================================
-- VALIDAR COLABORADOR OCUPADO (IGNORANDO LA MISMA CITA)
-- =========================================

IF p_id_colaborador IS NOT NULL THEN

    SELECT COUNT(*)
    INTO v_existe_servicio
    FROM ingresos_servicios i
    INNER JOIN agenda a
        ON a.id = i.id_agenda
    WHERE i.id_colaborador = p_id_colaborador
      AND a.fecha = v_fecha_cita
      AND a.hora = v_hora_cita
      AND a.id_estado NOT IN (4,6)
      AND i.id <> p_id_ingreso
      AND a.id <> p_id_agenda;

    IF v_existe_servicio > 0 THEN
        SET p_mensaje = 'ERROR: Colaborador ocupado en ese horario.';
        LEAVE main_block;
    END IF;

END IF;

-- =========================================
-- VALIDAR VETERINARIO OCUPADO
-- =========================================

IF p_id_veterinario IS NOT NULL THEN

    SELECT COUNT(*)
    INTO v_existe_servicio
    FROM ingresos_servicios i
    INNER JOIN agenda a
        ON a.id = i.id_agenda
    WHERE i.id_veterinario = p_id_veterinario
      AND a.fecha = v_fecha_cita
      AND a.hora = v_hora_cita
      AND a.id_estado NOT IN (4,6)
      AND i.id <> p_id_ingreso
      AND a.id <> p_id_agenda;

    IF v_existe_servicio > 0 THEN
        SET p_mensaje = 'ERROR: Veterinario ocupado en ese horario.';
        LEAVE main_block;
    END IF;

END IF;
-- =========================================
-- VALIDAR SALAS EN ACTUALIZAR
-- =========================================

SELECT requiere_sala
INTO v_requiere_sala
FROM servicios
WHERE id = p_id_servicio;

IF v_requiere_sala = 1 THEN

    SELECT s.id
    INTO v_sala_libre
    FROM salas s
    WHERE s.activo = 1
      AND s.id NOT IN (
            SELECT a.id_sala
            FROM agenda a
            WHERE a.fecha = v_fecha_cita
              AND a.hora = v_hora_cita
              AND a.id_sala IS NOT NULL
              AND a.id_estado NOT IN (4,6)

              -- IMPORTANTE:
              -- Ignorar la misma cita
              AND a.id <> p_id_agenda
      )
    LIMIT 1;

    IF v_sala_libre IS NULL THEN
        SET p_mensaje = 'ERROR: No existen salas disponibles.';
        LEAVE main_block;
    END IF;

    UPDATE agenda
    SET id_sala = v_sala_libre
    WHERE id = p_id_agenda;

END IF;
        
        UPDATE ingresos_servicios SET
    id_servicio = p_id_servicio,
    id_colaborador = p_id_colaborador,
    id_veterinario = p_id_veterinario,
    cantidad = p_cantidad,
    duracion_min = p_duracion_min,
    valor_servicio = p_valor_servicio,
    observaciones = p_observaciones
WHERE id = p_id_ingreso;
        
        SELECT codigo INTO p_codigo FROM ingresos_servicios WHERE id = p_id_ingreso;
        SET p_id_resultado = p_id_ingreso;
        
        -- Actualizar total de la cita
        UPDATE agenda SET
            total_cita = (
                SELECT COALESCE(SUM(cantidad * valor_servicio), 0)
                FROM ingresos_servicios
                WHERE id_agenda = p_id_agenda
            )
        WHERE id = p_id_agenda;
        
        SELECT total_cita INTO p_nuevo_total_cita FROM agenda WHERE id = p_id_agenda;
        SET p_mensaje = CONCAT('Servicio ', p_codigo, ' actualizado exitosamente.');
    
    -- ========================================
    -- ELIMINAR SERVICIO
    -- ========================================
    ELSEIF p_accion = 'ELIMINAR' THEN
        
        IF p_id_ingreso IS NULL THEN
            SET p_mensaje = 'ERROR: Debe proporcionar el ID del servicio a eliminar.';
            LEAVE main_block;
        END IF;
        
        IF NOT EXISTS (SELECT 1 FROM ingresos_servicios WHERE id = p_id_ingreso) THEN
            SET p_mensaje = 'ERROR: Servicio no existe.';
            LEAVE main_block;
        END IF;
        
        SELECT codigo INTO p_codigo FROM ingresos_servicios WHERE id = p_id_ingreso;
        
        DELETE FROM ingresos_servicios WHERE id = p_id_ingreso;
        SET p_id_resultado = p_id_ingreso;
        
        -- Actualizar total de la cita
        UPDATE agenda SET
            total_cita = (
                SELECT COALESCE(SUM(cantidad * valor_servicio), 0)
                FROM ingresos_servicios
                WHERE id_agenda = p_id_agenda
            )
        WHERE id = p_id_agenda;
        
        SELECT total_cita INTO p_nuevo_total_cita FROM agenda WHERE id = p_id_agenda;
        SET p_mensaje = CONCAT('Servicio ', p_codigo, ' eliminado exitosamente.');
    
    END IF;
    
END$$
DELIMITER ;
-- ========================================
-- SP 3: REGISTRAR PAGO AGENDA (Crear/Eliminar)
-- ========================================
DROP PROCEDURE IF EXISTS sp_gestionar_pago_agenda;
DELIMITER $$

CREATE PROCEDURE sp_gestionar_pago_agenda(
    IN p_accion VARCHAR(10),
    IN p_id_pago BIGINT,
    IN p_id_agenda BIGINT,
    IN p_id_medio_pago INT,
    IN p_id_usuario INT,
    IN p_monto DECIMAL(10,2),
    IN p_observaciones VARCHAR(128),
    OUT p_id_resultado BIGINT,
    OUT p_codigo VARCHAR(16),
    OUT p_total_abonado DECIMAL(10,2),
    OUT p_saldo_pendiente DECIMAL(10,2),
    OUT p_mensaje VARCHAR(255)
)
main_block: BEGIN
    DECLARE v_nuevo_codigo VARCHAR(16);
    DECLARE v_total_cita DECIMAL(10,2);
    DECLARE v_abono_actual DECIMAL(10,2);
    DECLARE v_nuevo_abono DECIMAL(10,2);
    
    SET p_accion = UPPER(TRIM(p_accion));
    
    -- ========================================
    -- VALIDACIONES GENERALES
    -- ========================================
    IF p_accion NOT IN ('CREAR', 'ELIMINAR') THEN
        SET p_mensaje = 'ERROR: Acción no válida. Use "CREAR" o "ELIMINAR".';
        LEAVE main_block;
    END IF;
    
    IF NOT EXISTS (SELECT 1 FROM agenda WHERE id = p_id_agenda) THEN
        SET p_mensaje = 'ERROR: Cita no existe.';
        LEAVE main_block;
    END IF;
    
    -- ========================================
    -- CREAR NUEVO PAGO
    -- ========================================
    IF p_accion = 'CREAR' THEN
        
        IF NOT EXISTS (SELECT 1 FROM medios_pago WHERE id = p_id_medio_pago) THEN
            SET p_mensaje = 'ERROR: Medio de pago no existe.';
            LEAVE main_block;
        END IF;
        
        IF p_id_usuario IS NOT NULL AND NOT EXISTS (SELECT 1 FROM usuarios WHERE id = p_id_usuario) THEN
            SET p_mensaje = 'ERROR: Usuario no existe.';
            LEAVE main_block;
        END IF;
        
        IF p_monto <= 0 THEN
            SET p_mensaje = 'ERROR: El monto debe ser mayor a 0.';
            LEAVE main_block;
        END IF;
        
        -- Obtener total y abono actual de la cita
        SELECT total_cita, abono_inicial INTO v_total_cita, v_abono_actual
        FROM agenda WHERE id = p_id_agenda;
        
        -- Calcular nuevo abono
        SET v_nuevo_abono = v_abono_actual + p_monto;
        
        -- Validar que no se pague más del total
        IF v_nuevo_abono > v_total_cita THEN
            SET p_mensaje = CONCAT('ERROR: El monto excede el total. Total: S/ ', v_total_cita, ', Ya abonado: S/ ', v_abono_actual);
            LEAVE main_block;
        END IF;
        
        -- Generar código único
        SET v_nuevo_codigo = CONCAT('PA-', LPAD(FLOOR(1 + RAND() * 999999), 6, '0'));
        
        WHILE EXISTS (SELECT 1 FROM agenda_pagos WHERE codigo = v_nuevo_codigo) DO
            SET v_nuevo_codigo = CONCAT('PA-', LPAD(FLOOR(1 + RAND() * 999999), 6, '0'));
        END WHILE;
        
        INSERT INTO agenda_pagos (
            codigo,
            id_agenda,
            id_medio_pago,
            id_usuario,
            monto,
            fecha_pago,
            observaciones
        ) VALUES (
            v_nuevo_codigo,
            p_id_agenda,
            p_id_medio_pago,
            p_id_usuario,
            p_monto,
            NOW(),
            p_observaciones
        );
        
        SET p_id_resultado = LAST_INSERT_ID();
        SET p_codigo = v_nuevo_codigo;
        
        -- Actualizar abono en la agenda
        UPDATE agenda SET
            abono_inicial = v_nuevo_abono
        WHERE id = p_id_agenda;
        
        SET p_total_abonado = v_nuevo_abono;
        SET p_saldo_pendiente = v_total_cita - v_nuevo_abono;
        
        SET p_mensaje = CONCAT('Pago ', v_nuevo_codigo, ' registrado exitosamente.');
    
    -- ========================================
    -- ELIMINAR PAGO
    -- ========================================
    ELSEIF p_accion = 'ELIMINAR' THEN
        
        IF p_id_pago IS NULL THEN
            SET p_mensaje = 'ERROR: Debe proporcionar el ID del pago a eliminar.';
            LEAVE main_block;
        END IF;
        
        IF NOT EXISTS (SELECT 1 FROM agenda_pagos WHERE id = p_id_pago) THEN
            SET p_mensaje = 'ERROR: Pago no existe.';
            LEAVE main_block;
        END IF;
        
        SELECT codigo, monto INTO p_codigo, p_monto FROM agenda_pagos WHERE id = p_id_pago;
        
        DELETE FROM agenda_pagos WHERE id = p_id_pago;
        
        SET p_id_resultado = p_id_pago;
        
        -- Recalcular abono total
        SELECT COALESCE(SUM(monto), 0) INTO v_nuevo_abono
        FROM agenda_pagos
        WHERE id_agenda = p_id_agenda;
        
        UPDATE agenda SET
            abono_inicial = v_nuevo_abono
        WHERE id = p_id_agenda;
        
        SELECT total_cita INTO v_total_cita FROM agenda WHERE id = p_id_agenda;
        
        SET p_total_abonado = v_nuevo_abono;
        SET p_saldo_pendiente = v_total_cita - v_nuevo_abono;
        
        SET p_mensaje = CONCAT('Pago ', p_codigo, ' eliminado exitosamente.');
    
    END IF;
    
END$$
DELIMITER ;

-- ========================================
-- SP 1: CREAR HISTORIA CLÍNICA (una vez por mascota)
-- ========================================
DROP PROCEDURE IF EXISTS sp_crear_historia_clinica;
DELIMITER $$

CREATE PROCEDURE sp_crear_historia_clinica(
    IN p_id_mascota BIGINT,
    IN p_observaciones_generales TEXT,
    OUT p_id_historia BIGINT,
    OUT p_codigo VARCHAR(16),
    OUT p_mensaje VARCHAR(255)
)
main_block: BEGIN
    DECLARE v_nuevo_codigo VARCHAR(16);

    -- Validar que la mascota existe
    IF NOT EXISTS (SELECT 1 FROM mascotas WHERE id = p_id_mascota) THEN
        SET p_mensaje = 'ERROR: Mascota no existe.';
        LEAVE main_block;
    END IF;

    -- Validar que la mascota no tenga ya una historia clínica
    IF EXISTS (SELECT 1 FROM historia_clinica WHERE id_mascota = p_id_mascota) THEN
        SELECT id, codigo
        INTO p_id_historia, p_codigo
        FROM historia_clinica
        WHERE id_mascota = p_id_mascota;

        SET p_mensaje = CONCAT('ADVERTENCIA: La mascota ya tiene historia clínica: ', p_codigo);
        LEAVE main_block;
    END IF;

    -- Generar código único
    SET v_nuevo_codigo = CONCAT('HIS-', LPAD(FLOOR(1 + RAND() * 999999), 6, '0'));

    WHILE EXISTS (
        SELECT 1
        FROM historia_clinica
        WHERE codigo = v_nuevo_codigo
    ) DO
        SET v_nuevo_codigo = CONCAT('HIS-', LPAD(FLOOR(1 + RAND() * 999999), 6, '0'));
    END WHILE;

    -- Insertar historia clínica
    INSERT INTO historia_clinica (
        codigo,
        id_mascota,
        fecha_apertura,
        observaciones_generales,
        activo
    ) VALUES (
        v_nuevo_codigo,
        p_id_mascota,
        CURDATE(),
        p_observaciones_generales,
        1
    );

    SET p_id_historia = LAST_INSERT_ID();
    SET p_codigo = v_nuevo_codigo;
    SET p_mensaje = CONCAT('Historia clínica ', v_nuevo_codigo, ' creada exitosamente.');

END$$
DELIMITER ;

-- ========================================
-- SP 2: REGISTRAR ATENCIÓN MÉDICA (cada consulta)
-- ========================================
DROP PROCEDURE IF EXISTS sp_registrar_atencion_medica;
DELIMITER $$

CREATE PROCEDURE sp_registrar_atencion_medica(
    IN p_id_historia_clinica BIGINT,
    IN p_id_agenda BIGINT,
    IN p_id_veterinario BIGINT,
    IN p_id_colaborador BIGINT,
    IN p_fecha_atencion DATE,
    IN p_hora_inicio TIME,
    IN p_hora_fin TIME,
    IN p_motivo_consulta VARCHAR(256),
    IN p_anamnesis TEXT,
    IN p_examen_fisico TEXT,
    IN p_signos_vitales VARCHAR(256),
    IN p_peso_kg DECIMAL(6,2),
    IN p_temperatura_c DECIMAL(4,2),
    IN p_diagnostico TEXT,
    IN p_tratamiento TEXT,
    IN p_observaciones TEXT,
    IN p_proximo_control DATE,
    OUT p_id_registro BIGINT,
    OUT p_codigo VARCHAR(16),
    OUT p_mensaje VARCHAR(255)
)
main_block: BEGIN
    DECLARE v_nuevo_codigo VARCHAR(16);
    DECLARE v_estado_abierta INT;
    
    -- Validar que la historia existe
    IF NOT EXISTS (SELECT 1 FROM historia_clinica WHERE id = p_id_historia_clinica) THEN
        SET p_mensaje = 'ERROR: Historia clínica no existe.';
        LEAVE main_block;
    END IF;
    
    -- Validar que la historia está activa
    IF NOT EXISTS (SELECT 1 FROM historia_clinica WHERE id = p_id_historia_clinica AND activo = 1) THEN
        SET p_mensaje = 'ERROR: Historia clínica no está activa.';
        LEAVE main_block;
    END IF;
    
    -- Validar agenda si se proporciona
    IF p_id_agenda IS NOT NULL AND NOT EXISTS (SELECT 1 FROM agenda WHERE id = p_id_agenda) THEN
        SET p_mensaje = 'ERROR: Agenda no existe.';
        LEAVE main_block;
    END IF;
    
    -- Validar veterinario si se proporciona
    IF p_id_veterinario IS NOT NULL AND NOT EXISTS (SELECT 1 FROM veterinarios WHERE id = p_id_veterinario) THEN
        SET p_mensaje = 'ERROR: Veterinario no existe.';
        LEAVE main_block;
    END IF;
    
    -- Validar colaborador si se proporciona
    IF p_id_colaborador IS NOT NULL AND NOT EXISTS (SELECT 1 FROM colaboradores WHERE id = p_id_colaborador) THEN
        SET p_mensaje = 'ERROR: Colaborador no existe.';
        LEAVE main_block;
    END IF;
    
    -- Validar fecha
    IF p_fecha_atencion IS NULL THEN
        SET p_mensaje = 'ERROR: Fecha de atención es obligatoria.';
        LEAVE main_block;
    END IF;
    
    -- Obtener estado "ABIERTA"
    SELECT id INTO v_estado_abierta 
    FROM estado_historia_clinica 
    WHERE nombre LIKE 'ABIERTA%' 
    LIMIT 1;
    
    IF v_estado_abierta IS NULL THEN
        SET v_estado_abierta = 1; -- Fallback al ID 1
    END IF;
    
    -- Generar código único
    SET v_nuevo_codigo = CONCAT('REG-', LPAD(FLOOR(1 + RAND() * 999999), 6, '0'));
    
    WHILE EXISTS (SELECT 1 FROM historia_clinica_registros WHERE codigo = v_nuevo_codigo) DO
        SET v_nuevo_codigo = CONCAT('REG-', LPAD(FLOOR(1 + RAND() * 999999), 6, '0'));
    END WHILE;
    
    -- Insertar registro de atención
    INSERT INTO historia_clinica_registros (
        codigo,
        id_historia_clinica,
        id_agenda,
        id_veterinario,
        id_colaborador,
        fecha_atencion,
        hora_inicio,
        hora_fin,
        motivo_consulta,
        anamnesis,
        examen_fisico,
        signos_vitales,
        peso_kg,
        temperatura_c,
        diagnostico,
        tratamiento,
        observaciones,
        proximo_control,
        id_estado
    ) VALUES (
        v_nuevo_codigo,
        p_id_historia_clinica,
        p_id_agenda,
        p_id_veterinario,
        p_id_colaborador,
        p_fecha_atencion,
        p_hora_inicio,
        p_hora_fin,
        p_motivo_consulta,
        p_anamnesis,
        p_examen_fisico,
        p_signos_vitales,
        p_peso_kg,
        p_temperatura_c,
        p_diagnostico,
        p_tratamiento,
        p_observaciones,
        p_proximo_control,
        v_estado_abierta
    );
    
    SET p_id_registro = LAST_INSERT_ID();
    SET p_codigo = v_nuevo_codigo;
    SET p_mensaje = CONCAT('Registro de atención ', v_nuevo_codigo, ' creado exitosamente.');
    
END$$
DELIMITER ;

-- ========================================
-- SP 3: ACTUALIZAR ATENCIÓN MÉDICA
-- ========================================
DROP PROCEDURE IF EXISTS sp_actualizar_atencion_medica;
DELIMITER $$

CREATE PROCEDURE sp_actualizar_atencion_medica(
    IN p_id_registro BIGINT,
    IN p_id_veterinario BIGINT,
    IN p_id_colaborador BIGINT,
    IN p_hora_fin TIME,
    IN p_motivo_consulta VARCHAR(256),
    IN p_anamnesis TEXT,
    IN p_examen_fisico TEXT,
    IN p_signos_vitales VARCHAR(256),
    IN p_peso_kg DECIMAL(6,2),
    IN p_temperatura_c DECIMAL(4,2),
    IN p_diagnostico TEXT,
    IN p_tratamiento TEXT,
    IN p_observaciones TEXT,
    IN p_proximo_control DATE,
    IN p_id_estado INT,
    OUT p_codigo VARCHAR(16),
    OUT p_mensaje VARCHAR(255)
)
main_block: BEGIN
    DECLARE v_estado_actual INT;
    
    -- Validar que el registro existe
    IF NOT EXISTS (SELECT 1 FROM historia_clinica_registros WHERE id = p_id_registro) THEN
        SET p_mensaje = 'ERROR: Registro de atención no existe.';
        LEAVE main_block;
    END IF;
    
    -- Obtener estado actual y código
    SELECT id_estado, codigo INTO v_estado_actual, p_codigo
    FROM historia_clinica_registros 
    WHERE id = p_id_registro;
    
    -- Evitar modificar si está cerrado o anulado
    IF v_estado_actual IN (
        SELECT id FROM estado_historia_clinica 
        WHERE nombre IN ('CERRADA', 'ANULADA')
    ) THEN
        SET p_mensaje = CONCAT('ERROR: Registro ', p_codigo, ' no puede modificarse (estado cerrado/anulado).');
        LEAVE main_block;
    END IF;
    
    -- Validar veterinario si se proporciona
    IF p_id_veterinario IS NOT NULL AND NOT EXISTS (SELECT 1 FROM veterinarios WHERE id = p_id_veterinario) THEN
        SET p_mensaje = 'ERROR: Veterinario no existe.';
        LEAVE main_block;
    END IF;
    
    -- Validar estado si se proporciona
    IF p_id_estado IS NOT NULL AND NOT EXISTS (SELECT 1 FROM estado_historia_clinica WHERE id = p_id_estado) THEN
        SET p_mensaje = 'ERROR: Estado no válido.';
        LEAVE main_block;
    END IF;
    
    -- Actualizar registro
    UPDATE historia_clinica_registros SET
        id_veterinario = COALESCE(p_id_veterinario, id_veterinario),
        id_colaborador = COALESCE(p_id_colaborador, id_colaborador),
        hora_fin = COALESCE(p_hora_fin, hora_fin),
        motivo_consulta = COALESCE(p_motivo_consulta, motivo_consulta),
        anamnesis = COALESCE(p_anamnesis, anamnesis),
        examen_fisico = COALESCE(p_examen_fisico, examen_fisico),
        signos_vitales = COALESCE(p_signos_vitales, signos_vitales),
        peso_kg = COALESCE(p_peso_kg, peso_kg),
        temperatura_c = COALESCE(p_temperatura_c, temperatura_c),
        diagnostico = COALESCE(p_diagnostico, diagnostico),
        tratamiento = COALESCE(p_tratamiento, tratamiento),
        observaciones = COALESCE(p_observaciones, observaciones),
        proximo_control = COALESCE(p_proximo_control, proximo_control),
        id_estado = COALESCE(p_id_estado, id_estado)
    WHERE id = p_id_registro;
    
    SET p_mensaje = CONCAT('Registro ', p_codigo, ' actualizado exitosamente.');
    
END$$
DELIMITER ;

-- ========================================
-- SP 4: SUBIR ARCHIVO CLÍNICO
-- ========================================
DROP PROCEDURE IF EXISTS sp_subir_archivo_clinico;
DELIMITER $$

CREATE PROCEDURE sp_subir_archivo_clinico(
    IN p_id_registro_atencion BIGINT,
    IN p_id_tipo_archivo INT,
    IN p_nombre_archivo VARCHAR(128),
    IN p_extension_archivo VARCHAR(32),
    IN p_descripcion VARCHAR(256),
    OUT p_id_archivo BIGINT,
    OUT p_codigo VARCHAR(16),
    OUT p_mensaje VARCHAR(255)
)
main_block: BEGIN
    DECLARE v_nuevo_codigo VARCHAR(16);
    
    -- Validar que el registro existe
    IF NOT EXISTS (SELECT 1 FROM historia_clinica_registros WHERE id = p_id_registro_atencion) THEN
        SET p_mensaje = 'ERROR: Registro de atención no existe.';
        LEAVE main_block;
    END IF;
    
    -- Validar tipo de archivo si se proporciona
    IF p_id_tipo_archivo IS NOT NULL AND NOT EXISTS (SELECT 1 FROM tipos_archivo_clinico WHERE id = p_id_tipo_archivo) THEN
        SET p_mensaje = 'ERROR: Tipo de archivo no existe.';
        LEAVE main_block;
    END IF;
    
    -- Validar nombre de archivo
    IF p_nombre_archivo IS NULL OR TRIM(p_nombre_archivo) = '' THEN
        SET p_mensaje = 'ERROR: Nombre de archivo es obligatorio.';
        LEAVE main_block;
    END IF;
    
    -- Generar código único
    SET v_nuevo_codigo = CONCAT('ARC-', LPAD(FLOOR(1 + RAND() * 999999), 6, '0'));
    
    WHILE EXISTS (SELECT 1 FROM historia_clinica_archivos WHERE codigo = v_nuevo_codigo) DO
        SET v_nuevo_codigo = CONCAT('ARC-', LPAD(FLOOR(1 + RAND() * 999999), 6, '0'));
    END WHILE;
    
    -- Insertar archivo
    INSERT INTO historia_clinica_archivos (
        codigo,
        id_registro_atencion,
        id_tipo_archivo,
        nombre_archivo,
        extension_archivo,
        descripcion,
        fecha_subida
    ) VALUES (
        v_nuevo_codigo,
        p_id_registro_atencion,
        p_id_tipo_archivo,
        p_nombre_archivo,
        p_extension_archivo,
        p_descripcion,
        NOW()
    );
    
    SET p_id_archivo = LAST_INSERT_ID();
    SET p_codigo = v_nuevo_codigo;
    SET p_mensaje = CONCAT('Archivo ', v_nuevo_codigo, ' subido exitosamente.');
    
END$$
DELIMITER ;

-- ========================================
-- SP 5: CONSULTAR HISTORIAL COMPLETO DE MASCOTA
-- ========================================
DROP PROCEDURE IF EXISTS sp_consultar_historial_mascota;
DELIMITER $$

CREATE PROCEDURE sp_consultar_historial_mascota(
    IN p_id_mascota BIGINT,
    OUT p_mensaje VARCHAR(255)
)
BEGIN
    DECLARE v_id_historia BIGINT;

    IF NOT EXISTS (
        SELECT 1
        FROM mascotas
        WHERE id = p_id_mascota
    ) THEN

        SET p_mensaje = 'ERROR: Mascota no existe.';

    ELSE

        SELECT id
        INTO v_id_historia
        FROM historia_clinica
        WHERE id_mascota = p_id_mascota
        LIMIT 1;

        IF v_id_historia IS NULL THEN

            SET p_mensaje = 'ADVERTENCIA: Mascota no tiene historia clínica creada.';

        ELSE

            SET p_mensaje = 'Consulta exitosa.';

            -- ========================================
            -- RESULTADO 1: INFO GENERAL MASCOTA + HISTORIA
            -- ========================================
            SELECT
                m.id,                       -- 0
                m.codigo,                   -- 1
                m.nombre,                   -- 2
                m.sexo,                     -- 3
                m.fecha_nacimiento,         -- 4
                m.pelaje,                   -- 5
                m.peso,                     -- 6
                m.esterilizado,             -- 7
                m.alergias,                 -- 8
                m.chip,                     -- 9
                m.pedigree,                 -- 10
                m.factor_dea,               -- 11
                m.agresividad,              -- 12
                m.foto,                     -- 13

                e.nombre,                   -- 14 especie
                r.nombre,                   -- 15 raza
                t.descripcion,              -- 16 tamaño
                ev.descripcion,             -- 17 etapa vida
                em.nombre,                  -- 18 estado

                c.id,                       -- 19 idCliente
                c.codigo,                   -- 20 codigoCliente

                ent.nombre,                 -- 21 nombreCliente
                ent.telefono,               -- 22 telefono
                ent.correo,                 -- 23 correo

                hc.id,                      -- 24 idHistorial
                hc.codigo,                  -- 25 codigoHistorial
                hc.fecha_apertura,          -- 26 fechaHistorial

                hc.observaciones_generales, -- 27 extra

                hc.activo,                  -- 28 activo

                m.fecha_modificacion        -- 29 fechaModificacion

            FROM mascotas m

            INNER JOIN historia_clinica hc
                ON hc.id_mascota = m.id

            LEFT JOIN especies e
                ON e.id = m.id_especie

            LEFT JOIN razas r
                ON r.id = m.id_raza

            LEFT JOIN tamanos t
                ON t.id = m.id_tamano

            LEFT JOIN etapas_vida ev
                ON ev.id = m.id_etapa

            LEFT JOIN estado_mascota em
                ON em.id = m.id_estado

            LEFT JOIN clientes c
                ON c.id = m.id_cliente

            LEFT JOIN entidades ent
                ON ent.id = c.id_entidad

            WHERE m.id = p_id_mascota;

            -- ========================================
            -- RESULTADO 2: REGISTROS DE ATENCIÓN
            -- ========================================
            SELECT
                reg.id AS registro_id,
                reg.codigo AS registro_codigo,
                reg.fecha_atencion,
                reg.hora_inicio,
                reg.hora_fin,
                reg.motivo_consulta,
                reg.anamnesis,
                reg.examen_fisico,
                reg.signos_vitales,
                reg.peso_kg,
                reg.temperatura_c,
                reg.diagnostico,
                reg.tratamiento,
                reg.observaciones,
                reg.proximo_control,
                reg.fecha_registro,

                a.codigo AS agenda_codigo,
                a.fecha AS fecha_cita,
                a.hora AS hora_cita,

                ent_vet.nombre AS veterinario_nombre,
                vet.cmp AS veterinario_cmp,

                ent_col.nombre AS colaborador_nombre,

                ehc.nombre AS estado,

                (
                    SELECT GROUP_CONCAT(s.nombre SEPARATOR ', ')
                    FROM ingresos_servicios ins
                    INNER JOIN servicios s
                        ON s.id = ins.id_servicio
                    WHERE ins.id_agenda = reg.id_agenda
                ) AS servicios_realizados,

                (
                    SELECT a2.total_cita
                    FROM agenda a2
                    WHERE a2.id = reg.id_agenda
                ) AS total_cita,

                (
                    SELECT COALESCE(SUM(ap.monto), 0)
                    FROM agenda_pagos ap
                    WHERE ap.id_agenda = reg.id_agenda
                ) AS total_pagado,

                (
                    SELECT COUNT(*)
                    FROM historia_clinica_archivos hca
                    WHERE hca.id_registro_atencion = reg.id
                ) AS total_archivos

            FROM historia_clinica_registros reg

            LEFT JOIN agenda a
                ON reg.id_agenda = a.id

            LEFT JOIN veterinarios vet
                ON reg.id_veterinario = vet.id

            LEFT JOIN colaboradores col_vet
                ON vet.id_colaborador = col_vet.id

            LEFT JOIN entidades ent_vet
                ON col_vet.id_entidad = ent_vet.id

            LEFT JOIN colaboradores col
                ON reg.id_colaborador = col.id

            LEFT JOIN entidades ent_col
                ON col.id_entidad = ent_col.id

            LEFT JOIN estado_historia_clinica ehc
                ON reg.id_estado = ehc.id

            WHERE reg.id_historia_clinica = v_id_historia
            ORDER BY reg.fecha_atencion DESC, reg.hora_inicio DESC;

            -- ========================================
            -- RESULTADO 3: ARCHIVOS MÉDICOS
            -- ========================================
            SELECT
                hca.id AS archivo_id,
                hca.codigo AS archivo_codigo,
                hca.nombre_archivo,
                hca.extension_archivo,
                hca.descripcion,
                hca.fecha_subida,

                tac.nombre AS tipo_archivo,
                tac.descripcion AS tipo_descripcion,

                reg.codigo AS registro_codigo,
                reg.fecha_atencion,
                reg.motivo_consulta

            FROM historia_clinica_archivos hca

            INNER JOIN historia_clinica_registros reg
                ON hca.id_registro_atencion = reg.id

            LEFT JOIN tipos_archivo_clinico tac
                ON tac.id = hca.id_tipo_archivo

            WHERE reg.id_historia_clinica = v_id_historia

            ORDER BY hca.fecha_subida DESC;

        END IF;

    END IF;

END$$
DELIMITER ;

-- ========================================
-- SP 6: CONSULTAR UN REGISTRO ESPECÍFICO
-- ========================================
DROP PROCEDURE IF EXISTS sp_consultar_registro_atencion;
DELIMITER $$

CREATE PROCEDURE sp_consultar_registro_atencion(
    IN p_id_registro BIGINT,
    OUT p_mensaje VARCHAR(255)
)
BEGIN
    
    IF NOT EXISTS (SELECT 1 FROM historia_clinica_registros WHERE id = p_id_registro) THEN
        SET p_mensaje = 'ERROR: Registro de atención no existe.';
    ELSE
        SET p_mensaje = 'Consulta exitosa.';
        
        -- RESULTADO 1: Datos del registro
        SELECT 
            reg.id,
            reg.codigo,
            reg.fecha_atencion,
            reg.hora_inicio,
            reg.hora_fin,
            reg.motivo_consulta,
            reg.anamnesis,
            reg.examen_fisico,
            reg.signos_vitales,
            reg.peso_kg,
            reg.temperatura_c,
            reg.diagnostico,
            reg.tratamiento,
            reg.observaciones,
            reg.proximo_control,
            reg.fecha_registro,
            
            hc.codigo AS historia_codigo,
            
            m.id AS mascota_id,
            m.nombre AS mascota_nombre,
            e.nombre AS especie,
            r.nombre AS raza,

            ent.nombre AS cliente_nombre,
            ent.telefono AS cliente_telefono,

            a.codigo AS agenda_codigo,

            ent_vet.nombre AS veterinario_nombre,

            ehc.nombre AS estado

        FROM historia_clinica_registros reg
        INNER JOIN historia_clinica hc ON reg.id_historia_clinica = hc.id
        INNER JOIN mascotas m ON hc.id_mascota = m.id
        LEFT JOIN especies e ON e.id = m.id_especie
        LEFT JOIN razas r ON r.id = m.id_raza
        INNER JOIN clientes c ON m.id_cliente = c.id
        INNER JOIN entidades ent ON ent.id = c.id_entidad
        LEFT JOIN agenda a ON reg.id_agenda = a.id
        LEFT JOIN veterinarios vet ON reg.id_veterinario = vet.id
        LEFT JOIN colaboradores col_vet ON vet.id_colaborador = col_vet.id
        LEFT JOIN entidades ent_vet ON col_vet.id_entidad = ent_vet.id
        LEFT JOIN estado_historia_clinica ehc ON reg.id_estado = ehc.id
        WHERE reg.id = p_id_registro;
        
        -- RESULTADO 2: Archivos de este registro
        SELECT 
            hca.id,
            hca.codigo,
            hca.nombre_archivo,
            hca.extension_archivo,
            hca.descripcion,
            hca.fecha_subida,
            
            tac.nombre AS tipo_archivo
            
        FROM historia_clinica_archivos hca
        LEFT JOIN tipos_archivo_clinico tac ON hca.id_tipo_archivo = tac.id
        WHERE hca.id_registro_atencion = p_id_registro
        ORDER BY hca.fecha_subida;
    END IF;
    
END$$
DELIMITER ;

-- ========================================
-- SP 7: ELIMINAR ARCHIVO CLÍNICO
-- ========================================
DROP PROCEDURE IF EXISTS sp_eliminar_archivo_clinico;
DELIMITER $$

CREATE PROCEDURE sp_eliminar_archivo_clinico(
    IN p_id_archivo BIGINT,
    OUT p_codigo VARCHAR(16),
    OUT p_mensaje VARCHAR(255)
)
main_block: BEGIN
    
    IF NOT EXISTS (SELECT 1 FROM historia_clinica_archivos WHERE id = p_id_archivo) THEN
        SET p_mensaje = 'ERROR: Archivo no existe.';
        LEAVE main_block;
    END IF;
    
    SELECT codigo INTO p_codigo FROM historia_clinica_archivos WHERE id = p_id_archivo;
    
    DELETE FROM historia_clinica_archivos WHERE id = p_id_archivo;
    
    SET p_mensaje = CONCAT('Archivo ', p_codigo, ' eliminado exitosamente.');
    
END$$
DELIMITER ;

DROP PROCEDURE IF EXISTS sp_get_comprobantes_por_tipo;
DELIMITER //
CREATE PROCEDURE sp_get_comprobantes_por_tipo(IN p_tipo INT)
BEGIN
    SELECT *
    FROM comprobantes
    WHERE tipo_comprobante_id = p_tipo;
END //
DELIMITER ;

DELIMITER $$
CREATE PROCEDURE sp_listar_monedas()
BEGIN
    SELECT *
    FROM monedas;
END $$
DELIMITER ;

DELIMITER $$
CREATE PROCEDURE sp_listar_tipos_comprobantes()
BEGIN
    SELECT *
    FROM tipos_comprobantes;
END $$
DELIMITER ;

DELIMITER $$
CREATE PROCEDURE sp_listar_tipos_percepciones()
BEGIN
    SELECT *
    FROM tipos_percepciones;
END $$
DELIMITER ;

DELIMITER $$
CREATE PROCEDURE sp_listar_tipos_igv()
BEGIN
    SELECT *
    FROM tipos_igv;
END $$
DELIMITER ;

DELIMITER $$
CREATE PROCEDURE sp_obtener_comprobantes_por_cliente(
    IN p_cliente_id BIGINT
)
BEGIN
    SELECT *
    FROM comprobantes
    WHERE cliente_id = p_cliente_id
    ORDER BY fecha_emision DESC, id DESC;
END $$
DELIMITER ;

DELIMITER $$

CREATE PROCEDURE sp_insertar_comprobante(
    IN p_agenda_id BIGINT,
    IN p_tipo_comprobante_id INT,
    IN p_serie VARCHAR(4),
    IN p_fecha_emision DATE,
    IN p_fecha_vencimiento DATE,
    IN p_tipo_moneda_id INT,

    IN p_total_gravada DECIMAL(14,2),
    IN p_total_inafecta DECIMAL(14,2),
    IN p_total_exonerada DECIMAL(14,2),
    IN p_total_igv DECIMAL(14,2),

    IN p_total_gratuita DECIMAL(14,2),
    IN p_total_otros_cargos DECIMAL(14,2),

    IN p_total DECIMAL(14,2),

    IN p_tipo_percepcion_id INT,
    IN p_percepcion_base_imponible DECIMAL(14,2),
    IN p_total_percepcion DECIMAL(14,2),
    IN p_total_incluido_percepcion DECIMAL(14,2),

    IN p_observaciones VARCHAR(1000),
    IN p_codigo_unico VARCHAR(20),
    IN p_condiciones_pago VARCHAR(250),
    IN p_nubecont_tipo_venta_codigo VARCHAR(5),

    IN p_cliente_id BIGINT,

    IN p_total_anticipio DECIMAL(14,2),
    IN p_medio_pago_id INT,

    OUT p_id_comprobante BIGINT,
    OUT p_numero INT,
    OUT p_mensaje VARCHAR(255)
)
BEGIN

    DECLARE v_numero INT;
    DECLARE CONTINUE HANDLER FOR NOT FOUND SET v_numero = NULL;

    SET v_numero = NULL;

    SELECT ultimo_numero
    INTO v_numero
    FROM correlativos
    WHERE tipo_comprobante_id = p_tipo_comprobante_id
      AND serie = p_serie
    LIMIT 1
    FOR UPDATE;

    IF v_numero IS NULL THEN

        SET v_numero = 1;

        INSERT INTO correlativos(
            tipo_comprobante_id,
            serie,
            ultimo_numero
        )
        VALUES(
            p_tipo_comprobante_id,
            p_serie,
            v_numero
        );

    ELSE

        SET v_numero = v_numero + 1;

        UPDATE correlativos
        SET ultimo_numero = v_numero
        WHERE tipo_comprobante_id = p_tipo_comprobante_id
          AND serie = p_serie;

    END IF;

    INSERT INTO comprobantes(
        agenda_id,
        tipo_comprobante_id,
        serie,
        numero,
        fecha_emision,
        fecha_vencimiento,
        tipo_moneda_id,

        total_gravada,
        total_inafecta,
        total_exonerada,
        total_igv,
        total_gratuita,
        total_otros_cargos,
        total,

        tipo_percepcion_id,
        percepcion_base_imponible,
        total_percepcion,
        total_incluido_percepcion,

        observaciones,
        codigo_unico,
        condiciones_pago,
        nubecont_tipo_venta_codigo,

        cliente_id,

        total_anticipio,
        medio_pago_id
    )
    VALUES(
        p_agenda_id,
        p_tipo_comprobante_id,
        p_serie,
        v_numero,
        p_fecha_emision,
        p_fecha_vencimiento,
        p_tipo_moneda_id,

        IFNULL(p_total_gravada, 0),
        IFNULL(p_total_inafecta, 0),
        IFNULL(p_total_exonerada, 0),
        IFNULL(p_total_igv, 0),
        IFNULL(p_total_gratuita, 0),
        IFNULL(p_total_otros_cargos, 0),
        p_total,

        p_tipo_percepcion_id,
        IFNULL(p_percepcion_base_imponible, 0),
        IFNULL(p_total_percepcion, 0),
        IFNULL(p_total_incluido_percepcion, 0),

        p_observaciones,
        p_codigo_unico,
        p_condiciones_pago,
        p_nubecont_tipo_venta_codigo,

        p_cliente_id,

        IFNULL(p_total_anticipio, 0),
        p_medio_pago_id
    );

    SET p_id_comprobante = LAST_INSERT_ID();
    SET p_numero = v_numero;
    SET p_mensaje = 'Comprobante registrado correctamente';

END $$

DELIMITER ;

DELIMITER $$

CREATE PROCEDURE sp_insertar_comprobante_detalle(
    IN p_comprobante_id BIGINT,

    IN p_tipo_unidad_medida_id INT,
    IN p_item_id INT,
    IN p_descripcion VARCHAR(250),

    IN p_cantidad DECIMAL(22,10),
    IN p_valor_unitario DECIMAL(22,10),
    IN p_precio_unitario DECIMAL(22,10),

    IN p_descuento DECIMAL(14,2),
    IN p_subtotal DECIMAL(14,2),

    IN p_tipo_igv_id INT,
    IN p_igv DECIMAL(14,2),

    IN p_impuestos_bolsas DECIMAL(14,2),
    IN p_total DECIMAL(14,2),

    IN p_anticipio_regularizacion BOOL,
    IN p_anticipio_documento_serie VARCHAR(4),
    IN p_anticipio_documento_numero INT,
    IN p_codigo_producto_sunat VARCHAR(8)
)
BEGIN

    INSERT INTO comprobante_detalles(
        comprobante_id,
        tipo_unidad_medida_id,
        item_id,
        descripcion,
        cantidad,
        valor_unitario,
        precio_unitario,
        descuento,
        subtotal,
        tipo_igv_id,
        igv,
        impuestos_bolsas,
        total,
        anticipio_regularizacion,
        anticipio_documento_serie,
        anticipio_documento_numero,
        codigo_producto_sunat
    )
    VALUES(
        p_comprobante_id,
        p_tipo_unidad_medida_id,
        p_item_id,
        p_descripcion,
        p_cantidad,
        p_valor_unitario,
        p_precio_unitario,
        IFNULL(p_descuento, 0),
        p_subtotal,
        p_tipo_igv_id,
        p_igv,
        IFNULL(p_impuestos_bolsas, 0),
        p_total,
        p_anticipio_regularizacion,
        p_anticipio_documento_serie,
        p_anticipio_documento_numero,
        p_codigo_producto_sunat
    );

END $$

DELIMITER ;

DROP PROCEDURE IF EXISTS sp_horarios_listar_todos;
DELIMITER $$
CREATE PROCEDURE sp_horarios_listar_todos()
BEGIN
    SELECT
        h.id,
        h.trabajador_id,
        e.nombre      AS nombre_colaborador,
        h.dia_id,
        d.nombre      AS nombre_dia,
        h.trabaja,
        h.hora_inicio,
        h.hora_fin
    FROM horarios h
    INNER JOIN colaboradores c ON h.trabajador_id = c.id
    INNER JOIN entidades     e ON c.id_entidad    = e.id
    INNER JOIN dias_semana   d ON h.dia_id        = d.id
    ORDER BY e.nombre, d.orden;
END $$
DELIMITER ;

-- ============================================================
-- 2. SELECT POR DÍA: colaboradores que trabajan en un día dado
-- ============================================================
DROP PROCEDURE IF EXISTS sp_horarios_listar_por_dia;
DELIMITER $$
CREATE PROCEDURE sp_horarios_listar_por_dia(IN p_dia_id INT)
BEGIN
    SELECT
        h.id,
        h.trabajador_id,
        e.nombre      AS nombre_colaborador,
        h.dia_id,
        d.nombre      AS nombre_dia,
        h.trabaja,
        h.hora_inicio,
        h.hora_fin
    FROM horarios h
    INNER JOIN colaboradores c ON h.trabajador_id = c.id
    INNER JOIN entidades     e ON c.id_entidad    = e.id
    INNER JOIN dias_semana   d ON h.dia_id        = d.id
    WHERE h.dia_id = p_dia_id
      AND h.trabaja = TRUE
    ORDER BY e.nombre;
END $$
DELIMITER ;

-- ============================================================
-- 3. INSERT: asignar horario a un colaborador en un día
-- ============================================================
DROP PROCEDURE IF EXISTS sp_horarios_insertar;
DELIMITER $$
CREATE PROCEDURE sp_horarios_insertar(
    IN  p_trabajador_id BIGINT,
    IN  p_dia_id        INT,
    IN  p_trabaja       BOOLEAN,
    IN  p_hora_inicio   TIME,
    IN  p_hora_fin      TIME,
    OUT p_id            BIGINT
)
BEGIN
    -- Validar que no exista ya ese colaborador+día
    IF EXISTS (
        SELECT 1 FROM horarios
        WHERE trabajador_id = p_trabajador_id AND dia_id = p_dia_id
    ) THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Ya existe un horario para este colaborador en ese día';
    END IF;

    INSERT INTO horarios (trabajador_id, dia_id, trabaja, hora_inicio, hora_fin)
    VALUES (p_trabajador_id, p_dia_id, p_trabaja, p_hora_inicio, p_hora_fin);

    SET p_id = LAST_INSERT_ID();
END $$
DELIMITER ;

-- ============================================================
-- 4. UPDATE: editar un horario existente por su id
-- ============================================================
DROP PROCEDURE IF EXISTS sp_horarios_actualizar;
DELIMITER $$
CREATE PROCEDURE sp_horarios_actualizar(
    IN p_id           BIGINT,
    IN p_trabajador_id BIGINT,
    IN p_dia_id       INT,
    IN p_trabaja      BOOLEAN,
    IN p_hora_inicio  TIME,
    IN p_hora_fin     TIME
)
BEGIN
    IF NOT EXISTS (SELECT 1 FROM horarios WHERE id = p_id) THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Horario no encontrado';
    END IF;

    UPDATE horarios
    SET trabajador_id = p_trabajador_id,
        dia_id        = p_dia_id,
        trabaja       = p_trabaja,
        hora_inicio   = p_hora_inicio,
        hora_fin      = p_hora_fin
    WHERE id = p_id;
END $$
DELIMITER ;

-- ============================================================
-- 5. DELETE: eliminar todos los horarios de un colaborador
-- ============================================================
DROP PROCEDURE IF EXISTS sp_horarios_eliminar_por_colaborador;
DELIMITER $$
CREATE PROCEDURE sp_horarios_eliminar_por_colaborador(
    IN  p_trabajador_id BIGINT,
    OUT p_filas_afectadas INT
)
BEGIN
    IF NOT EXISTS (SELECT 1 FROM colaboradores WHERE id = p_trabajador_id) THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Colaborador no encontrado';
    END IF;

    DELETE FROM horarios WHERE trabajador_id = p_trabajador_id;

    SET p_filas_afectadas = ROW_COUNT();
END $$
DELIMITER ;

-- ============================================================
-- 6. SELECT POR COLABORADOR: horarios de lunes a domingo
-- ============================================================
DROP PROCEDURE IF EXISTS sp_horarios_listar_por_colaborador;
DELIMITER $$
CREATE PROCEDURE sp_horarios_listar_por_colaborador(IN p_trabajador_id BIGINT)
BEGIN
    IF NOT EXISTS (SELECT 1 FROM colaboradores WHERE id = p_trabajador_id) THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Colaborador no encontrado';
    END IF;
 
    SELECT
        h.id,
        h.trabajador_id,
        e.nombre      AS nombre_colaborador,
        h.dia_id,
        d.nombre      AS nombre_dia,
        h.trabaja,
        h.hora_inicio,
        h.hora_fin
    FROM horarios h
    INNER JOIN colaboradores c ON h.trabajador_id = c.id
    INNER JOIN entidades     e ON c.id_entidad    = e.id
    INNER JOIN dias_semana   d ON h.dia_id        = d.id
    WHERE h.trabajador_id = p_trabajador_id
    ORDER BY d.orden;
END $$
DELIMITER ;

-- ============================================================
-- SP 1: Obtener todos los productos
-- ============================================================
-- SP 1: listar
DROP PROCEDURE IF EXISTS sp_productos_listar;
DELIMITER $$
CREATE PROCEDURE sp_productos_listar(
    IN  p_pagina          INT,
    IN  p_tamanio         INT,
    IN  p_busqueda        VARCHAR(128),
    IN  p_solo_activos    BOOLEAN,
    OUT p_total_registros INT
)
BEGIN
    DECLARE v_offset   INT;
    DECLARE v_busqueda VARCHAR(140);

    IF p_pagina  IS NULL OR p_pagina  < 0 THEN SET p_pagina  = 0;  END IF;
    IF p_tamanio IS NULL OR p_tamanio < 1 THEN SET p_tamanio = 10; END IF;

    SET v_offset   = p_pagina * p_tamanio;
    SET v_busqueda = CONCAT('%', IFNULL(TRIM(p_busqueda), ''), '%');

    SELECT COUNT(*) INTO p_total_registros
    FROM productos p
    INNER JOIN proveedores pv ON p.proveedor_id = pv.id
    INNER JOIN entidades   e  ON pv.id_entidad  = e.id
    WHERE (IFNULL(p_solo_activos, FALSE) = FALSE OR p.activo = TRUE)
      AND (p.nombre LIKE v_busqueda
           OR IFNULL(p.marca, '')  LIKE v_busqueda
           OR IFNULL(p.codigo, '') LIKE v_busqueda);

    SELECT
        p.id, p.codigo, p.nombre, p.descripcion, p.marca, p.precio, p.stock,
        p.proveedor_id,
        pv.codigo AS codigo_proveedor,
        e.nombre  AS nombre_proveedor,
        p.foto, p.activo,
        p.categoria_id,
        c.nombre  AS nombre_categoria
    FROM productos p
    INNER JOIN proveedores pv ON p.proveedor_id = pv.id
    INNER JOIN entidades   e  ON pv.id_entidad  = e.id
    LEFT  JOIN categorias  c  ON p.categoria_id = c.id
    WHERE (IFNULL(p_solo_activos, FALSE) = FALSE OR p.activo = TRUE)
      AND (p.nombre LIKE v_busqueda
           OR IFNULL(p.marca, '')  LIKE v_busqueda
           OR IFNULL(p.codigo, '') LIKE v_busqueda)
    ORDER BY p.nombre, p.id
    LIMIT p_tamanio OFFSET v_offset;
END $$
DELIMITER ;

-- SP 2: listar por proveedor
DROP PROCEDURE IF EXISTS sp_productos_listar_por_proveedor;
DELIMITER $$
CREATE PROCEDURE sp_productos_listar_por_proveedor(IN p_proveedor_id BIGINT)
BEGIN
    IF NOT EXISTS (SELECT 1 FROM proveedores WHERE id = p_proveedor_id) THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Proveedor no encontrado';
    END IF;

    SELECT
        p.id, p.codigo, p.nombre, p.descripcion, p.marca, p.precio, p.stock,
        p.proveedor_id,
        pv.codigo AS codigo_proveedor,
        e.nombre  AS nombre_proveedor,
        p.foto, p.activo,
        p.categoria_id,
        c.nombre  AS nombre_categoria
    FROM productos p
    INNER JOIN proveedores pv ON p.proveedor_id = pv.id
    INNER JOIN entidades   e  ON pv.id_entidad  = e.id
    LEFT  JOIN categorias  c  ON p.categoria_id = c.id
    WHERE p.proveedor_id = p_proveedor_id
    ORDER BY p.nombre;
END $$
DELIMITER ;

-- ============================================================
-- SP 3: Registrar nuevo producto
-- ============================================================
DROP PROCEDURE IF EXISTS sp_productos_registrar;
DELIMITER $$
CREATE PROCEDURE sp_productos_registrar(
    IN  p_nombre       VARCHAR(128),
    IN  p_descripcion  VARCHAR(512),
    IN  p_marca        VARCHAR(64),
    IN  p_precio       DECIMAL(10, 2),
    IN  p_stock        INT,
    IN  p_proveedor_id BIGINT,
    IN  p_foto         VARCHAR(512),
    IN  p_categoria_id INT,
    OUT p_id           BIGINT,
    OUT p_codigo       VARCHAR(32),
    OUT p_mensaje      VARCHAR(255)
)
BEGIN
    DECLARE v_codigo VARCHAR(32);

    validacion: BEGIN

        IF p_nombre IS NULL OR TRIM(p_nombre) = '' THEN
            SET p_mensaje = 'ERROR: El nombre del producto es obligatorio';
            LEAVE validacion;
        END IF;

        IF p_precio < 0 THEN
            SET p_mensaje = 'ERROR: El precio no puede ser negativo';
            LEAVE validacion;
        END IF;

        IF p_stock < 0 THEN
            SET p_mensaje = 'ERROR: El stock no puede ser negativo';
            LEAVE validacion;
        END IF;

        IF NOT EXISTS (SELECT 1 FROM proveedores WHERE id = p_proveedor_id) THEN
            SET p_mensaje = 'ERROR: Proveedor no encontrado';
            LEAVE validacion;
        END IF;

        IF p_categoria_id IS NULL OR NOT EXISTS (SELECT 1 FROM categorias WHERE id = p_categoria_id) THEN
            SET p_mensaje = 'ERROR: Categoría no válida';
            LEAVE validacion;
        END IF;

        SET v_codigo = CONCAT('PROD-', LPAD((SELECT IFNULL(MAX(id), 0) + 1 FROM productos), 6, '0'));

        INSERT INTO productos (codigo, nombre, descripcion, marca, precio, stock, proveedor_id, categoria_id, foto, activo)
        VALUES (v_codigo, p_nombre, p_descripcion, p_marca, p_precio, p_stock, p_proveedor_id, p_categoria_id, p_foto, TRUE);

        SET p_id      = LAST_INSERT_ID();
        SET p_codigo  = v_codigo;
        SET p_mensaje = 'Producto registrado correctamente';

    END validacion;
END $$
DELIMITER ;

-- SP 4: actualizar (p_categoria_id después de p_foto)
DROP PROCEDURE IF EXISTS sp_productos_actualizar;
DELIMITER $$
CREATE PROCEDURE sp_productos_actualizar(
    IN  p_id           BIGINT,
    IN  p_nombre       VARCHAR(128),
    IN  p_descripcion  VARCHAR(512),
    IN  p_marca        VARCHAR(64),
    IN  p_precio       DECIMAL(10, 2),
    IN  p_stock        INT,
    IN  p_proveedor_id BIGINT,
    IN  p_foto         VARCHAR(512),
    IN  p_categoria_id INT,
    IN  p_activo       BOOLEAN,
    OUT p_mensaje      VARCHAR(255)
)
BEGIN
    validacion: BEGIN
        IF NOT EXISTS (SELECT 1 FROM productos WHERE id = p_id) THEN
            SET p_mensaje = 'ERROR: Producto no encontrado';
            LEAVE validacion;
        END IF;

        IF p_nombre IS NULL OR TRIM(p_nombre) = '' THEN
            SET p_mensaje = 'ERROR: El nombre del producto es obligatorio';
            LEAVE validacion;
        END IF;

        IF p_precio < 0 THEN
            SET p_mensaje = 'ERROR: El precio no puede ser negativo';
            LEAVE validacion;
        END IF;

        IF p_stock < 0 THEN
            SET p_mensaje = 'ERROR: El stock no puede ser negativo';
            LEAVE validacion;
        END IF;

        IF NOT EXISTS (SELECT 1 FROM proveedores WHERE id = p_proveedor_id) THEN
            SET p_mensaje = 'ERROR: Proveedor no encontrado';
            LEAVE validacion;
        END IF;

        IF p_categoria_id IS NULL OR NOT EXISTS (SELECT 1 FROM categorias WHERE id = p_categoria_id) THEN
            SET p_mensaje = 'ERROR: Categoría no válida';
            LEAVE validacion;
        END IF;

        UPDATE productos
        SET nombre       = p_nombre,
            descripcion  = p_descripcion,
            marca        = p_marca,
            precio       = p_precio,
            stock        = p_stock,
            proveedor_id = p_proveedor_id,
            foto         = p_foto,
            categoria_id = p_categoria_id,
            activo       = p_activo
        WHERE id = p_id;

        SET p_mensaje = 'Producto actualizado correctamente';
    END validacion;
END $$
DELIMITER ;

-- ============================================================
-- SP 5: Eliminación lógica de producto (activo = FALSE)
-- ============================================================
DROP PROCEDURE IF EXISTS sp_productos_eliminar;
DELIMITER $$
CREATE PROCEDURE sp_productos_eliminar(
    IN  p_id      BIGINT,
    OUT p_mensaje VARCHAR(255)
)
BEGIN
	validacion: BEGIN
		IF NOT EXISTS (SELECT 1 FROM productos WHERE id = p_id) THEN
			SET p_mensaje = 'ERROR: Producto no encontrado';
			LEAVE validacion;
		END IF;

		UPDATE productos
		SET activo = FALSE
		WHERE id = p_id;

		SET p_mensaje = 'Producto desactivado correctamente';
	END validacion;
END $$
DELIMITER ;

DROP PROCEDURE IF EXISTS sp_insertar_nota_credito;
DELIMITER $$
CREATE PROCEDURE sp_insertar_nota_credito(
    IN p_agenda_id BIGINT,               -- agenda del comprobante origen
    IN p_comprobante_origen_id BIGINT,   -- id del comprobante que modifica
    IN p_doc_modifica_tipo INT,          -- 1=factura, 2=boleta
    IN p_doc_modifica_serie VARCHAR(4),  -- serie del origen (ej. FFF1)
    IN p_doc_modifica_numero INT,        -- numero del origen
    IN p_nc_tipo INT,                    -- tipo de NC (1-13)
    IN p_nc_motivo VARCHAR(500),         -- motivo o sustento
    IN p_serie VARCHAR(4),               -- serie de la NC (FCC1 o BCC1)

    IN p_fecha_emision DATE,
    IN p_fecha_vencimiento DATE,
    IN p_tipo_moneda_id INT,

    IN p_total_gravada DECIMAL(14,2),
    IN p_total_inafecta DECIMAL(14,2),
    IN p_total_exonerada DECIMAL(14,2),
    IN p_total_igv DECIMAL(14,2),

    IN p_total_gratuita DECIMAL(14,2),
    IN p_total_otros_cargos DECIMAL(14,2),

    IN p_total DECIMAL(14,2),

    IN p_observaciones VARCHAR(1000),
    IN p_codigo_unico VARCHAR(20),
    IN p_condiciones_pago VARCHAR(250),
    IN p_nubecont_tipo_venta_codigo VARCHAR(5),

    IN p_cliente_id BIGINT,

    IN p_total_anticipio DECIMAL(14,2),
    IN p_medio_pago_id INT,

    OUT p_id_comprobante BIGINT,
    OUT p_numero INT,
    OUT p_mensaje VARCHAR(255)
)
BEGIN

    DECLARE v_numero INT;
    DECLARE CONTINUE HANDLER FOR NOT FOUND SET v_numero = NULL;

    SET v_numero = NULL;

    -- correlativo propio de las NC: (tipo 3, serie FCC1 o BCC1)
    SELECT ultimo_numero
    INTO v_numero
    FROM correlativos
    WHERE tipo_comprobante_id = 3
      AND serie = p_serie
    LIMIT 1
    FOR UPDATE;

    IF v_numero IS NULL THEN

        SET v_numero = 1;

        INSERT INTO correlativos(
            tipo_comprobante_id,
            serie,
            ultimo_numero
        )
        VALUES(
            3,
            p_serie,
            v_numero
        );

    ELSE

        SET v_numero = v_numero + 1;

        UPDATE correlativos
        SET ultimo_numero = v_numero
        WHERE tipo_comprobante_id = 3
          AND serie = p_serie;

    END IF;

    INSERT INTO comprobantes(
        agenda_id,
        tipo_comprobante_id,
        serie,
        numero,
        fecha_emision,
        fecha_vencimiento,
        tipo_moneda_id,

        total_gravada,
        total_inafecta,
        total_exonerada,
        total_igv,
        total_gratuita,
        total_otros_cargos,
        total,

        observaciones,
        codigo_unico,
        condiciones_pago,
        nubecont_tipo_venta_codigo,

        cliente_id,

        total_anticipio,
        medio_pago_id,

        doc_modifica_tipo,
        doc_modifica_serie,
        doc_modifica_numero,
        nc_tipo,
        nc_motivo,
        comprobante_origen_id
    )
    VALUES(
        p_agenda_id,
        3,                    -- NOTA DE CREDITO
        p_serie,
        v_numero,
        p_fecha_emision,
        p_fecha_vencimiento,
        p_tipo_moneda_id,

        IFNULL(p_total_gravada, 0),
        IFNULL(p_total_inafecta, 0),
        IFNULL(p_total_exonerada, 0),
        IFNULL(p_total_igv, 0),
        IFNULL(p_total_gratuita, 0),
        IFNULL(p_total_otros_cargos, 0),
        p_total,

        p_observaciones,
        p_codigo_unico,
        p_condiciones_pago,
        p_nubecont_tipo_venta_codigo,

        p_cliente_id,

        IFNULL(p_total_anticipio, 0),
        p_medio_pago_id,

        p_doc_modifica_tipo,
        p_doc_modifica_serie,
        p_doc_modifica_numero,
        p_nc_tipo,
        p_nc_motivo,
        p_comprobante_origen_id
    );

    SET p_id_comprobante = LAST_INSERT_ID();
    SET p_numero = v_numero;
    SET p_mensaje = 'Nota de credito registrada correctamente';

END $$

DELIMITER ;

DROP PROCEDURE IF EXISTS sp_revertir_comprobante;
DELIMITER $$
CREATE PROCEDURE sp_revertir_comprobante(
    IN p_id_comprobante BIGINT,
    OUT p_mensaje VARCHAR(255)
)
BEGIN

    DECLARE v_tipo INT;
    DECLARE v_serie VARCHAR(4);
    DECLARE v_numero INT;
    DECLARE v_ultimo INT;

    SELECT tipo_comprobante_id, serie, numero
    INTO v_tipo, v_serie, v_numero
    FROM comprobantes
    WHERE id = p_id_comprobante
    LIMIT 1
    FOR UPDATE;

    IF v_tipo IS NULL THEN

        SET p_mensaje = 'Comprobante no encontrado (nada que revertir)';

    ELSE

        DELETE FROM comprobante_detalles WHERE comprobante_id = p_id_comprobante;
        DELETE FROM comprobantes WHERE id = p_id_comprobante;

        SELECT ultimo_numero INTO v_ultimo
        FROM correlativos
        WHERE tipo_comprobante_id = v_tipo
          AND serie = v_serie;

        IF v_numero = v_ultimo THEN
            UPDATE correlativos
            SET ultimo_numero = ultimo_numero - 1
            WHERE tipo_comprobante_id = v_tipo
              AND serie = v_serie;
        END IF;

        SET p_mensaje = 'Comprobante revertido y correlativo devuelto';

    END IF;

END $$

DELIMITER ;

-- ============================================================
-- PROCEDIMIENTOS DEL MODULO CAJA DIARIA (archivo complementario)
-- ============================================================

-- Abrir la caja del día. Si existe un cierre anterior,
-- el saldo de apertura debe coincidir con el efectivo contado.
DROP PROCEDURE IF EXISTS sp_caja_abrir_dia;
DELIMITER $$

CREATE PROCEDURE sp_caja_abrir_dia(
    IN p_saldo_apertura DECIMAL(12,2),
    IN p_id_usuario INT,
    OUT p_caja_diaria_id BIGINT,
    OUT p_mensaje VARCHAR(255)
)
BEGIN
    DECLARE v_cantidad INT DEFAULT 0;
    DECLARE v_estado VARCHAR(12);
    DECLARE v_saldo_previo DECIMAL(12,2) DEFAULT 0.00;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    SET p_caja_diaria_id = NULL;
    SET p_mensaje = NULL;

    IF p_saldo_apertura IS NULL OR p_saldo_apertura < 0 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'El saldo de apertura debe ser igual o mayor que cero.';
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM usuarios
        WHERE id = p_id_usuario AND activo = 1
    ) THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'El usuario no existe o está inactivo.';
    END IF;

    START TRANSACTION;

    SELECT COUNT(*) INTO v_cantidad
    FROM caja_diaria
    WHERE fecha = CURDATE();

    IF v_cantidad > 0 THEN
        SELECT id, estado
        INTO p_caja_diaria_id, v_estado
        FROM caja_diaria
        WHERE fecha = CURDATE()
        LIMIT 1 FOR UPDATE;

        IF v_estado = 'CERRADA' THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'La caja de hoy ya está cerrada.';
        END IF;

        SET p_mensaje = 'La caja de hoy ya estaba abierta.';
        COMMIT;
    ELSE
        SELECT COUNT(*) INTO v_cantidad
        FROM caja_diaria
        WHERE fecha < CURDATE() AND estado = 'ABIERTA';

        IF v_cantidad > 0 THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'Primero debe cerrar una caja de un día anterior.';
        END IF;

        SELECT COUNT(*) INTO v_cantidad
        FROM caja_cierres cc
        INNER JOIN caja_diaria cd ON cd.id = cc.caja_diaria_id
        WHERE cd.fecha < CURDATE();

        IF v_cantidad > 0 THEN
            SELECT cc.saldo_efectivo_contado
            INTO v_saldo_previo
            FROM caja_cierres cc
            INNER JOIN caja_diaria cd ON cd.id = cc.caja_diaria_id
            WHERE cd.fecha < CURDATE()
            ORDER BY cd.fecha DESC
            LIMIT 1;

            IF p_saldo_apertura <> v_saldo_previo THEN
                SIGNAL SQLSTATE '45000'
                    SET MESSAGE_TEXT = 'La apertura debe coincidir con el efectivo contado en el cierre anterior.';
            END IF;
        ELSE
            SET v_saldo_previo = p_saldo_apertura;
        END IF;

        INSERT INTO caja_diaria (
            fecha,
            saldo_apertura_efectivo,
            estado,
            id_usuario_apertura,
            fecha_apertura
        ) VALUES (
            CURDATE(),
            v_saldo_previo,
            'ABIERTA',
            p_id_usuario,
            NOW()
        );

        SET p_caja_diaria_id = LAST_INSERT_ID();
        SET p_mensaje = 'Caja diaria abierta correctamente.';
        COMMIT;
    END IF;
END $$

DELIMITER ;

-- Registrar un movimiento de caja y validar el saldo antes de un egreso.
DROP PROCEDURE IF EXISTS sp_caja_registrar_movimiento;
DELIMITER $$

CREATE PROCEDURE sp_caja_registrar_movimiento(
    IN p_tipo VARCHAR(16),
    IN p_concepto VARCHAR(180),
    IN p_monto DECIMAL(12,2),
    IN p_medio_pago_id INT,
    IN p_id_usuario INT,
    IN p_id_cliente BIGINT,
    IN p_id_producto BIGINT,
    IN p_cantidad_producto INT,
    IN p_id_servicio INT,
    IN p_id_agenda BIGINT,
    IN p_origen VARCHAR(32),
    IN p_referencia_id BIGINT,
    OUT p_movimiento_id BIGINT,
    OUT p_mensaje VARCHAR(255)
)
BEGIN
    DECLARE v_tipo VARCHAR(16);
    DECLARE v_origen VARCHAR(32);
    DECLARE v_caja_id BIGINT;
    DECLARE v_estado VARCHAR(12);
    DECLARE v_apertura DECIMAL(12,2) DEFAULT 0.00;
    DECLARE v_disponible DECIMAL(12,2) DEFAULT 0.00;
    DECLARE v_medio_nombre VARCHAR(32);
    DECLARE v_cliente_id BIGINT;
    DECLARE v_abono DECIMAL(10,2) DEFAULT 0.00;
    DECLARE v_total_cita DECIMAL(10,2) DEFAULT 0.00;
    DECLARE v_stock INT DEFAULT 0;
    DECLARE v_cantidad INT DEFAULT 0;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    SET p_movimiento_id = NULL;
    SET p_mensaje = NULL;
    SET v_tipo = UPPER(TRIM(IFNULL(p_tipo, '')));
    SET v_origen = UPPER(TRIM(IFNULL(p_origen, 'MANUAL')));

    IF v_origen = '' THEN
        SET v_origen = 'MANUAL';
    END IF;

    IF v_tipo NOT IN ('INGRESO', 'EGRESO', 'REPOSICION') THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Tipo de movimiento no válido.';
    END IF;

    IF p_concepto IS NULL OR TRIM(p_concepto) = '' THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'El concepto es obligatorio.';
    END IF;

    IF p_monto IS NULL OR p_monto <= 0 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'El monto debe ser mayor que cero.';
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM usuarios
        WHERE id = p_id_usuario AND activo = 1
    ) THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'El usuario no existe o está inactivo.';
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM medios_pago WHERE id = p_medio_pago_id
    ) THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'El medio de pago no existe.';
    END IF;

    IF p_id_producto IS NULL AND p_cantidad_producto IS NOT NULL THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Seleccione un producto para indicar cantidad.';
    END IF;

    IF p_id_producto IS NOT NULL
       AND (p_cantidad_producto IS NULL OR p_cantidad_producto <= 0) THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'La cantidad del producto debe ser mayor que cero.';
    END IF;

    START TRANSACTION;

    SELECT COUNT(*) INTO v_cantidad
    FROM caja_diaria
    WHERE fecha = CURDATE() AND estado = 'ABIERTA';

    IF v_cantidad = 0 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Primero debe abrir la caja del día.';
    END IF;

    SELECT id, estado, saldo_apertura_efectivo
    INTO v_caja_id, v_estado, v_apertura
    FROM caja_diaria
    WHERE fecha = CURDATE()
    LIMIT 1 FOR UPDATE;

    SELECT nombre INTO v_medio_nombre
    FROM medios_pago
    WHERE id = p_medio_pago_id;

    IF v_tipo = 'REPOSICION'
       AND UPPER(TRIM(v_medio_nombre)) <> 'EFECTIVO' THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'La reposición debe registrarse en efectivo.';
    END IF;

    -- Evita volver a registrar un pago automatizado ya asociado a su referencia.
    IF p_referencia_id IS NOT NULL THEN
        SELECT COUNT(*) INTO v_cantidad
        FROM caja_movimientos
        WHERE origen = v_origen AND referencia_id = p_referencia_id;

        IF v_cantidad > 0 THEN
            SELECT id INTO p_movimiento_id
            FROM caja_movimientos
            WHERE origen = v_origen AND referencia_id = p_referencia_id
            LIMIT 1;

            SET p_mensaje = 'El movimiento ya estaba registrado.';
            COMMIT;
        END IF;
    END IF;

    IF p_movimiento_id IS NULL THEN
        IF v_tipo = 'EGRESO' THEN
            IF UPPER(TRIM(v_medio_nombre)) = 'EFECTIVO' THEN
                SELECT v_apertura + COALESCE(SUM(
                    CASE
                        WHEN tipo IN ('INGRESO', 'REPOSICION') THEN monto
                        WHEN tipo = 'EGRESO' THEN -monto
                        ELSE 0
                    END
                ), 0.00)
                INTO v_disponible
                FROM caja_movimientos
                WHERE caja_diaria_id = v_caja_id
                  AND medio_pago_id = p_medio_pago_id;
            ELSE
                SELECT COALESCE(SUM(
                    CASE
                        WHEN tipo IN ('INGRESO', 'REPOSICION') THEN monto
                        WHEN tipo = 'EGRESO' THEN -monto
                        ELSE 0
                    END
                ), 0.00)
                INTO v_disponible
                FROM caja_movimientos
                WHERE medio_pago_id = p_medio_pago_id;
            END IF;

            IF p_monto > v_disponible THEN
                SIGNAL SQLSTATE '45000'
                    SET MESSAGE_TEXT = 'El gasto supera el saldo disponible para ese medio de pago.';
            END IF;
        END IF;

        SET v_cliente_id = p_id_cliente;

        IF p_id_agenda IS NOT NULL THEN
            SELECT COUNT(*) INTO v_cantidad
            FROM agenda WHERE id = p_id_agenda;

            IF v_cantidad = 0 THEN
                SIGNAL SQLSTATE '45000'
                    SET MESSAGE_TEXT = 'La cita indicada no existe.';
            END IF;

            SELECT id_cliente, COALESCE(abono_inicial, 0), COALESCE(total_cita, 0)
            INTO v_cliente_id, v_abono, v_total_cita
            FROM agenda
            WHERE id = p_id_agenda
            LIMIT 1 FOR UPDATE;

            IF p_id_cliente IS NOT NULL THEN
                SET v_cliente_id = p_id_cliente;
            END IF;

            IF v_tipo = 'INGRESO'
               AND v_total_cita > 0
               AND v_abono + p_monto > v_total_cita THEN
                SIGNAL SQLSTATE '45000'
                    SET MESSAGE_TEXT = 'El pago supera el saldo pendiente de la cita.';
            END IF;
        END IF;

        IF p_id_producto IS NOT NULL THEN
            SELECT COUNT(*) INTO v_cantidad
            FROM productos WHERE id = p_id_producto;

            IF v_cantidad = 0 THEN
                SIGNAL SQLSTATE '45000'
                    SET MESSAGE_TEXT = 'El producto indicado no existe.';
            END IF;

            SELECT stock INTO v_stock
            FROM productos
            WHERE id = p_id_producto
            LIMIT 1 FOR UPDATE;

            IF v_tipo = 'INGRESO' AND p_cantidad_producto > v_stock THEN
                SIGNAL SQLSTATE '45000'
                    SET MESSAGE_TEXT = 'No hay suficiente stock para registrar la venta.';
            END IF;

            IF v_tipo = 'REPOSICION' THEN
                SIGNAL SQLSTATE '45000'
                    SET MESSAGE_TEXT = 'Una reposición no puede modificar el inventario.';
            END IF;
        END IF;

        INSERT INTO caja_movimientos (
            caja_diaria_id, tipo, concepto, monto, medio_pago_id, id_usuario,
            id_cliente, id_producto, cantidad_producto, id_servicio, id_agenda,
            origen, referencia_id, fecha_hora
        ) VALUES (
            v_caja_id, v_tipo, TRIM(p_concepto), p_monto, p_medio_pago_id, p_id_usuario,
            v_cliente_id, p_id_producto, p_cantidad_producto, p_id_servicio, p_id_agenda,
            v_origen, p_referencia_id, NOW()
        );

        SET p_movimiento_id = LAST_INSERT_ID();

        IF p_id_producto IS NOT NULL THEN
            IF v_tipo = 'INGRESO' THEN
                UPDATE productos
                SET stock = stock - p_cantidad_producto
                WHERE id = p_id_producto;
            ELSEIF v_tipo = 'EGRESO' THEN
                UPDATE productos
                SET stock = stock + p_cantidad_producto
                WHERE id = p_id_producto;
            END IF;
        END IF;

        IF p_id_agenda IS NOT NULL AND v_tipo = 'INGRESO' THEN
            UPDATE agenda
            SET abono_inicial = COALESCE(abono_inicial, 0) + p_monto
            WHERE id = p_id_agenda;
        END IF;

        SET p_mensaje = 'Movimiento de caja registrado correctamente.';
        COMMIT;
    END IF;
END $$

DELIMITER ;

-- Registrar arqueo y cierre. Si hay descuadre, exige observaciones.
DROP PROCEDURE IF EXISTS sp_caja_cerrar_dia;
DELIMITER $$

CREATE PROCEDURE sp_caja_cerrar_dia(
    IN p_saldo_efectivo_contado DECIMAL(12,2),
    IN p_observaciones TEXT,
    IN p_id_usuario_cierre INT,
    OUT p_cierre_id BIGINT,
    OUT p_diferencia DECIMAL(12,2),
    OUT p_mensaje VARCHAR(255)
)
BEGIN
    DECLARE v_caja_id BIGINT;
    DECLARE v_estado VARCHAR(12);
    DECLARE v_apertura DECIMAL(12,2) DEFAULT 0.00;
    DECLARE v_efectivo_id INT;
    DECLARE v_esperado DECIMAL(12,2) DEFAULT 0.00;
    DECLARE v_cantidad INT DEFAULT 0;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    IF p_saldo_efectivo_contado IS NULL OR p_saldo_efectivo_contado < 0 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'El efectivo contado debe ser igual o mayor que cero.';
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM usuarios
        WHERE id = p_id_usuario_cierre AND activo = 1
    ) THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'El usuario no existe o está inactivo.';
    END IF;

    SET p_cierre_id = NULL;
    SET p_diferencia = NULL;
    SET p_mensaje = NULL;

    START TRANSACTION;

    SELECT COUNT(*) INTO v_cantidad
    FROM caja_diaria
    WHERE fecha = CURDATE() AND estado = 'ABIERTA';

    IF v_cantidad = 0 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'No hay una caja abierta para cerrar hoy.';
    END IF;

    SELECT id, estado, saldo_apertura_efectivo
    INTO v_caja_id, v_estado, v_apertura
    FROM caja_diaria
    WHERE fecha = CURDATE()
    LIMIT 1 FOR UPDATE;

    SELECT COUNT(*) INTO v_cantidad
    FROM caja_cierres
    WHERE caja_diaria_id = v_caja_id;

    IF v_cantidad > 0 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'La caja ya tiene un cierre registrado.';
    END IF;

    SELECT id INTO v_efectivo_id
    FROM medios_pago
    WHERE UPPER(TRIM(nombre)) = 'EFECTIVO'
    LIMIT 1;

    SELECT v_apertura + COALESCE(SUM(
        CASE
            WHEN cm.tipo IN ('INGRESO', 'REPOSICION') THEN cm.monto
            WHEN cm.tipo = 'EGRESO' THEN -cm.monto
            ELSE 0
        END
    ), 0.00)
    INTO v_esperado
    FROM caja_movimientos cm
    WHERE cm.caja_diaria_id = v_caja_id
      AND cm.medio_pago_id = v_efectivo_id;

    SET p_diferencia = p_saldo_efectivo_contado - v_esperado;

    IF p_diferencia <> 0
       AND (p_observaciones IS NULL OR TRIM(p_observaciones) = '') THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Debe explicar el motivo del descuadre antes de cerrar.';
    END IF;

    INSERT INTO caja_cierres (
        caja_diaria_id, saldo_efectivo_esperado, saldo_efectivo_contado,
        diferencia, observaciones, id_usuario_cierre, fecha_cierre
    ) VALUES (
        v_caja_id, v_esperado, p_saldo_efectivo_contado,
        p_diferencia, p_observaciones, p_id_usuario_cierre, NOW()
    );

    SET p_cierre_id = LAST_INSERT_ID();

    UPDATE caja_diaria
    SET estado = 'CERRADA'
    WHERE id = v_caja_id;

    SET p_mensaje = 'Arqueo y cierre registrados correctamente.';
    COMMIT;
END $$

DELIMITER ;

-- Historial con filtros por fecha, medio de pago y tipo.
DROP PROCEDURE IF EXISTS sp_caja_listar_movimientos;
DELIMITER $$

CREATE PROCEDURE sp_caja_listar_movimientos(
    IN p_fecha_desde DATE,
    IN p_fecha_hasta DATE,
    IN p_medio_pago_id INT,
    IN p_tipo VARCHAR(16)
)
BEGIN
    DECLARE v_desde DATE;
    DECLARE v_hasta DATE;
    DECLARE v_tipo VARCHAR(16);

    SET v_desde = COALESCE(p_fecha_desde, CURDATE());
    SET v_hasta = COALESCE(p_fecha_hasta, CURDATE());
    SET v_tipo = NULLIF(UPPER(TRIM(IFNULL(p_tipo, ''))), '');

    IF v_desde > v_hasta THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'La fecha desde no puede ser posterior a la fecha hasta.';
    END IF;

    IF v_tipo IS NOT NULL
       AND v_tipo NOT IN ('INGRESO', 'EGRESO', 'REPOSICION') THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'El filtro de tipo no es válido.';
    END IF;

    SELECT cm.id, cd.fecha AS fecha_caja, cm.fecha_hora,
           cm.tipo, cm.concepto, cm.monto,
           mp.id AS medio_pago_id, mp.nombre AS medio_pago,
           u.username AS usuario, cm.id_cliente,
           cm.id_producto, cm.cantidad_producto,
           cm.id_servicio, cm.id_agenda, cm.origen,
           cm.comprobante_nombre, cm.comprobante_tipo
    FROM caja_movimientos cm
    INNER JOIN caja_diaria cd ON cd.id = cm.caja_diaria_id
    INNER JOIN medios_pago mp ON mp.id = cm.medio_pago_id
    INNER JOIN usuarios u ON u.id = cm.id_usuario
    WHERE cd.fecha BETWEEN v_desde AND v_hasta
      AND (p_medio_pago_id IS NULL OR cm.medio_pago_id = p_medio_pago_id)
      AND (v_tipo IS NULL OR cm.tipo = v_tipo)
    ORDER BY cm.fecha_hora DESC, cm.id DESC;
END $$

DELIMITER ;

-- Resumen diario de ingresos, reposiciones y egresos por medio de pago.
DROP PROCEDURE IF EXISTS sp_caja_resumen_por_medio;
DELIMITER $$

CREATE PROCEDURE sp_caja_resumen_por_medio(IN p_fecha DATE)
BEGIN
    SELECT mp.id AS medio_pago_id,
           mp.nombre AS medio_pago,
           COALESCE(SUM(CASE WHEN r.tipo = 'INGRESO' THEN r.monto ELSE 0 END), 0.00) AS ingresos,
           COALESCE(SUM(CASE WHEN r.tipo = 'REPOSICION' THEN r.monto ELSE 0 END), 0.00) AS reposiciones,
           COALESCE(SUM(CASE WHEN r.tipo = 'EGRESO' THEN r.monto ELSE 0 END), 0.00) AS egresos,
           COALESCE(SUM(
               CASE
                   WHEN r.tipo IN ('INGRESO', 'REPOSICION') THEN r.monto
                   WHEN r.tipo = 'EGRESO' THEN -r.monto
                   ELSE 0
               END
           ), 0.00) AS neto
    FROM medios_pago mp
    LEFT JOIN (
        SELECT cm.medio_pago_id, cm.tipo, cm.monto
        FROM caja_movimientos cm
        INNER JOIN caja_diaria cd ON cd.id = cm.caja_diaria_id
        WHERE cd.fecha = COALESCE(p_fecha, CURDATE())
    ) r ON r.medio_pago_id = mp.id
    GROUP BY mp.id, mp.nombre
    ORDER BY mp.nombre;
END $$

DELIMITER ;

-- PROCEDIMIENTO: REGISTRAR RESPALDO

DROP PROCEDURE IF EXISTS sp_registrar_respaldo;
DELIMITER $$

CREATE PROCEDURE sp_registrar_respaldo(
    IN p_fecha_inicio DATETIME,
    IN p_fecha_fin DATETIME,
    IN p_duracion_segundos INT,
    IN p_modo VARCHAR(20),
    IN p_host_mysql VARCHAR(255),
    IN p_base_datos VARCHAR(100),
    IN p_nombre_archivo VARCHAR(255),
    IN p_ruta_local VARCHAR(500),
    IN p_ruta_nube VARCHAR(500),
    IN p_tamano_bytes BIGINT,
    IN p_hash_sha256 CHAR(64),
    IN p_estado VARCHAR(20),
    IN p_observacion VARCHAR(1000),
    OUT p_id BIGINT,
    OUT p_codigo VARCHAR(16),
    OUT p_mensaje VARCHAR(255)
)
BEGIN
    DECLARE v_codigo VARCHAR(16);

    validacion: BEGIN

        IF p_modo IS NULL OR p_modo NOT IN ('LOCAL', 'REMOTO') THEN
            SET p_mensaje = 'ERROR: El modo debe ser LOCAL o REMOTO';
            LEAVE validacion;
        END IF;

        IF p_estado IS NULL OR p_estado NOT IN ('EN_PROCESO', 'EXITOSO', 'FALLIDO') THEN
            SET p_mensaje = 'ERROR: El estado debe ser EN_PROCESO, EXITOSO o FALLIDO';
            LEAVE validacion;
        END IF;

        IF p_nombre_archivo IS NULL OR TRIM(p_nombre_archivo) = '' THEN
            SET p_mensaje = 'ERROR: El nombre del archivo es obligatorio';
            LEAVE validacion;
        END IF;

        SET v_codigo = CONCAT('RES-', LPAD(
            (SELECT IFNULL(MAX(id), 0) + 1 FROM respaldo_bd), 6, '0'
        ));

        INSERT INTO respaldo_bd (
            codigo,
            fecha_inicio,
            fecha_fin,
            duracion_segundos,
            modo,
            host_mysql,
            base_datos,
            nombre_archivo,
            ruta_local,
            ruta_nube,
            tamano_bytes,
            hash_sha256,
            estado,
            observacion
        )
        VALUES (
            v_codigo,
            p_fecha_inicio,
            p_fecha_fin,
            p_duracion_segundos,
            p_modo,
            p_host_mysql,
            p_base_datos,
            p_nombre_archivo,
            p_ruta_local,
            p_ruta_nube,
            p_tamano_bytes,
            p_hash_sha256,
            p_estado,
            p_observacion
        );

        SET p_id = LAST_INSERT_ID();
        SET p_codigo = v_codigo;
        SET p_mensaje = 'Respaldo registrado correctamente';

    END validacion;
END $$

DELIMITER ;

-- PROCEDIMIENTO: LISTAR RESPALDOS

DROP PROCEDURE IF EXISTS sp_listar_respaldos;
DELIMITER $$

CREATE PROCEDURE sp_listar_respaldos(
    IN p_limite INT
)
BEGIN
    IF p_limite IS NULL OR p_limite <= 0 THEN
        SET p_limite = 100;
    END IF;

    SELECT
        id,
        codigo,
        fecha_inicio,
        fecha_fin,
        duracion_segundos,
        modo,
        host_mysql,
        base_datos,
        nombre_archivo,
        ruta_local,
        ruta_nube,
        tamano_bytes,
        hash_sha256,
        estado,
        observacion,
        fecha_registro
    FROM respaldo_bd
    ORDER BY fecha_inicio DESC, id DESC
    LIMIT p_limite;
END $$

DELIMITER ;
