-- ============================================================
-- ACTIVIDAD B: Control de Asistencia de Empleados
-- Solución
-- ============================================================

-- 1. Function: fn_horas_trabajadas
-- Calcula el total de horas trabajadas por un empleado en un mes y año específicos.
-- Decisión: Se utiliza EXTRACT(EPOCH FROM ...) para convertir el intervalo devuelto por la 
-- suma (SUM(salida - entrada)) a segundos y luego dividirlo entre 3600 para obtener las horas.
-- Se filtra para que solo se consideren los registros con entrada y salida completos.
CREATE OR REPLACE FUNCTION fn_horas_trabajadas(
    p_empleado_id INT,
    p_mes INT,
    p_anio INT
)
RETURNS NUMERIC AS $$
DECLARE
    v_total_horas NUMERIC;
BEGIN
    SELECT 
        COALESCE(EXTRACT(EPOCH FROM SUM(salida - entrada)) / 3600.0, 0) INTO v_total_horas
    FROM 
        registros_asistencia
    WHERE 
        empleado_id = p_empleado_id
        AND EXTRACT(MONTH FROM fecha) = p_mes
        AND EXTRACT(YEAR FROM fecha) = p_anio
        AND entrada IS NOT NULL 
        AND salida IS NOT NULL;
        
    RETURN ROUND(v_total_horas, 2);
END;
$$ LANGUAGE plpgsql;

-- 2. Trigger: trg_validar_entrada 
-- Evita que se registre una nueva entrada si el empleado ya tiene un registro abierto (sin salida) hoy.
-- Decisión: Se utiliza una función que retorna un TRIGGER (tf_validar_entrada). 
-- Dentro de ella la validación se hace con la cláusula EXISTS, tal como se pide 
-- para buscar si hay algún registro en la tabla con el mismo empleado, la misma fecha ("hoy" o NEW.fecha) 
-- y donde la salida sea NULL. Si existe, lanza la excepción con RAISE EXCEPTION.
CREATE OR REPLACE FUNCTION tf_validar_entrada()
RETURNS TRIGGER AS $$
BEGIN
    -- Validamos con EXISTS si ya hay un registro abierto para el mismo empleado el mismo dia
    IF EXISTS (
        SELECT 1 
        FROM registros_asistencia 
        WHERE empleado_id = NEW.empleado_id 
          AND fecha = NEW.fecha 
          AND entrada IS NOT NULL 
          AND salida IS NULL
    ) THEN
        RAISE EXCEPTION 'El empleado ya tiene un registro abierto para este día. Debe registrar la salida primero.';
    END IF;
    
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_validar_entrada ON registros_asistencia;
CREATE TRIGGER trg_validar_entrada
BEFORE INSERT ON registros_asistencia
FOR EACH ROW
EXECUTE FUNCTION tf_validar_entrada();

-- 3. Stored Procedure: sp_cerrar_dia
-- Cierra automáticamente los registros abiertos del día anterior asignando salida a las 18:00.
-- Decisión: Se utiliza un PROCEDURE para tener control manual de transacciones.
-- Utilizamos un JOIN en el ciclo FOR para obtener el nombre del empleado junto con el registro abierto
-- evitando así hacer múltiples consultas (N+1 queries).
-- Agrupamos las actualizaciones y aplicamos la regla transaccional:
-- Si se procesan registros (p_cerrados > 0) hacemos COMMIT para asegurar los cambios juntos
-- Si no hay registros abiertos, aplicamos un ROLLBACK preventivo para liberar memoria/transacciones sueltas
CREATE OR REPLACE PROCEDURE sp_cerrar_dia(INOUT p_cerrados INT DEFAULT 0)
LANGUAGE plpgsql AS $$
DECLARE
    v_registro RECORD;
BEGIN
    p_cerrados := 0;
    
    -- Recorremos todos los registros de asistencia de ayer que no tienen salida,
    -- haciendo JOIN con empleados para traer su nombre de inmediato
    FOR v_registro IN 
        SELECT r.id, r.fecha, e.nombre 
        FROM registros_asistencia r
        JOIN empleados e ON r.empleado_id = e.id
        WHERE r.fecha = CURRENT_DATE - 1
          AND r.entrada IS NOT NULL 
          AND r.salida IS NULL
    LOOP
        -- Actualizamos el registro asignando la salida a las 18:00
        UPDATE registros_asistencia
        SET salida = v_registro.fecha + TIME '18:00:00'
        WHERE id = v_registro.id;
        
        -- Emitimos el mensaje notificando el nombre
        RAISE NOTICE 'Registro cerrado automáticamente: Empleado %, Fecha %', v_registro.nombre, v_registro.fecha;
        
        p_cerrados := p_cerrados + 1;
    END LOOP;

    -- Lógica de negocio de la transacción
    IF p_cerrados = 0 THEN
        -- No hay nada que guardar, abortamos preventivamente
        ROLLBACK;
        RAISE NOTICE 'Operación cancelada (ROLLBACK): No se encontraron registros abiertos que procesar.';
    ELSE
        -- Efectuamos un solo guardado transaccional en lote
        COMMIT;
        RAISE NOTICE 'Transacción exitosa (COMMIT). Total de registros cerrados en lote: %', p_cerrados;
    END IF;
END;
$$;

-- 4. View: v_ranking_asistencia
-- Muestra el ranking de asistencia promedio por departamento.
-- Decisión: Se divide la consulta en dos partes usando un CTE (WITH) llamado horas_diarias.
-- El CTE calcula el promedio de las horas diarias de cada empleado (exluyendo aquellos registros incompletos)
-- para lo cual se convierte nuevamente el intervalo de la diferencia entre salida y entrada en horas decimales (usando EXTRACT).
-- Luego la consulta principal agrupa por departamento cruzándolo con la vista temporal y usando funciones agregadas COUNT y AVG.
-- Y al ultimo se ordena por el promedio de mayor a menor.
CREATE OR REPLACE VIEW v_ranking_asistencia AS
WITH horas_diarias AS (
    SELECT 
        e.id AS empleado_id,
        e.departamento_id,
        AVG(EXTRACT(EPOCH FROM (r.salida - r.entrada)) / 3600.0) AS promedio_horas_diarias
    FROM 
        empleados e
    JOIN 
        registros_asistencia r ON e.id = r.empleado_id
    WHERE 
        r.entrada IS NOT NULL AND r.salida IS NOT NULL
    GROUP BY 
        e.id, e.departamento_id
)
SELECT 
    d.nombre AS nombre_departamento,
    COUNT(h.empleado_id) AS cantidad_empleados,
    ROUND(AVG(h.promedio_horas_diarias)::numeric, 2) AS promedio_horas_diarias
FROM 
    departamentos d
JOIN 
    horas_diarias h ON d.id = h.departamento_id
GROUP BY 
    d.id, d.nombre
ORDER BY 
    promedio_horas_diarias DESC;
