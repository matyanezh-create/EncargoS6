/*
    PRY2206 - Experiencia 3 - Semana 6
    Actividad: Creando procedimientos y funciones almacenadas
    Caso: Proceso de recaudacion mensual Gimnasio Ninosko

    Instrucciones de uso:
    1. Ejecutar primero PRY2206_Exp3_S6_Crea_usuario.sql con SYS, SYSTEM o ADMIN.
    2. Conectarse con el usuario PRY2206_P6.
    3. Ejecutar PRY2206_Exp3_S6_Crea_pobla_tablas.sql.
    4. Ejecutar este script completo en SQL Developer con "Ejecutar script" (F5).
*/

SET SERVEROUTPUT ON;

--------------------------------------------------------------------------------
-- Procedimiento que registra errores del proceso en ERRORES_PROCESO.
--------------------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE sp_registra_error (
    p_msg_oracle     IN errores_proceso.msg_oracle%TYPE,
    p_msg_error      IN errores_proceso.msg_error%TYPE,
    p_nomsubprograma IN errores_proceso.nomsubprograma%TYPE
) IS
BEGIN
    INSERT INTO errores_proceso (
        id_error,
        msg_oracle,
        msg_error,
        nomsubprograma
    ) VALUES (
        seq_error.NEXTVAL,
        SUBSTR(p_msg_oracle, 1, 300),
        SUBSTR(p_msg_error, 1, 300),
        SUBSTR(p_nomsubprograma, 1, 200)
    );
EXCEPTION
    WHEN OTHERS THEN
        DBMS_OUTPUT.PUT_LINE('No fue posible registrar error: ' || SQLERRM);
END sp_registra_error;
/

SHOW ERRORS PROCEDURE sp_registra_error;

--------------------------------------------------------------------------------
-- Funcion que calcula la antiguedad del socio en anios completos.
--------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_calcula_antiguedad (
    p_fecha_ingreso IN socio.fecha_ingreso%TYPE
) RETURN NUMBER IS
    v_antiguedad NUMBER(3);
BEGIN
    -- La antiguedad se calcula con la fecha real de ejecucion, sin fechas fijas.
    v_antiguedad := TRUNC(MONTHS_BETWEEN(TRUNC(SYSDATE), TRUNC(p_fecha_ingreso)) / 12);

    IF v_antiguedad < 0 THEN
        v_antiguedad := 0;
    END IF;

    RETURN v_antiguedad;
EXCEPTION
    WHEN OTHERS THEN
        sp_registra_error(
            SQLERRM,
            'Error al calcular antiguedad del socio',
            'fn_calcula_antiguedad'
        );
        RETURN 0;
END fn_calcula_antiguedad;
/

SHOW ERRORS FUNCTION fn_calcula_antiguedad;

--------------------------------------------------------------------------------
-- Funcion que calcula el descuento por antiguedad.
--------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_calcula_descuento (
    p_fecha_ingreso IN socio.fecha_ingreso%TYPE,
    p_monto_plan    IN plan_gimnasio.valor_mensual%TYPE
) RETURN NUMBER IS
    v_antiguedad NUMBER(3);
    v_porcentaje NUMBER(5,2) := 0;
    v_descuento  NUMBER(10) := 0;
BEGIN
    -- Se reutiliza la funcion de antiguedad para mantener una sola regla de calculo.
    v_antiguedad := fn_calcula_antiguedad(p_fecha_ingreso);

    IF v_antiguedad > 7 THEN
        v_porcentaje := 0.50;
    ELSIF v_antiguedad > 5 THEN
        v_porcentaje := 0.30;
    ELSIF v_antiguedad > 3 THEN
        v_porcentaje := 0.15;
    ELSIF v_antiguedad > 1 THEN
        v_porcentaje := 0.10;
    ELSE
        v_porcentaje := 0;
    END IF;

    -- El descuento se calcula en PL/SQL, no dentro de una sentencia SELECT.
    v_descuento := ROUND(NVL(p_monto_plan, 0) * v_porcentaje);

    RETURN v_descuento;
EXCEPTION
    WHEN OTHERS THEN
        sp_registra_error(
            SQLERRM,
            'Error al calcular descuento por antiguedad',
            'fn_calcula_descuento'
        );
        RETURN 0;
END fn_calcula_descuento;
/

SHOW ERRORS FUNCTION fn_calcula_descuento;

--------------------------------------------------------------------------------
-- Procedimiento auxiliar con parametro IN OUT para evidenciar uso real del modo
-- IN OUT y centralizar la acumulacion del resumen mensual por plan.
--------------------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE sp_acumula_resumen (
    p_monto_final       IN     NUMBER,
    p_socios_procesados IN OUT NUMBER,
    p_total_recaudacion IN OUT NUMBER
) IS
BEGIN
    -- Los acumuladores entran con su valor actual y salen actualizados.
    p_socios_procesados := NVL(p_socios_procesados, 0) + 1;
    p_total_recaudacion := NVL(p_total_recaudacion, 0) + NVL(p_monto_final, 0);
EXCEPTION
    WHEN OTHERS THEN
        sp_registra_error(
            SQLERRM,
            'Error al acumular resumen mensual',
            'sp_acumula_resumen'
        );
END sp_acumula_resumen;
/

SHOW ERRORS PROCEDURE sp_acumula_resumen;

--------------------------------------------------------------------------------
-- Procedimiento que consulta el pago mensual de un socio para un plan y periodo.
--------------------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE sp_consulta_pago_mensual (
    p_id_socio     IN  socio.id_socio%TYPE,
    p_id_plan      IN  plan_gimnasio.id_plan%TYPE,
    p_periodo      IN  pago_mensual.periodo%TYPE,
    p_monto_pagado OUT NUMBER,
    p_estado_socio OUT socio.estado%TYPE,
    p_observacion  OUT detalle_recaudacion_mensual.observacion_pago%TYPE
) IS
    TYPE t_observaciones IS VARRAY(4) OF VARCHAR2(100);
    v_observaciones t_observaciones := t_observaciones(
        'PAGO AL DIA',
        'PENDIENTE DE PAGO',
        'SUSPENDIDO CON PAGO AL DIA',
        'SOCIO SUSPENDIDO'
    );
BEGIN
    -- Se consulta el estado del socio una sola vez para decidir la observacion.
    SELECT estado
    INTO p_estado_socio
    FROM socio
    WHERE id_socio = p_id_socio;

    -- Se intenta recuperar el pago del periodo, socio y plan indicado.
    SELECT monto_final
    INTO p_monto_pagado
    FROM pago_mensual
    WHERE id_socio = p_id_socio
      AND id_plan = p_id_plan
      AND periodo = p_periodo;

    IF p_estado_socio = 'ACTIVO' AND NVL(p_monto_pagado, 0) > 0 THEN
        p_observacion := v_observaciones(1);
    ELSIF p_estado_socio = 'ACTIVO' THEN
        p_observacion := v_observaciones(2);
    ELSIF p_estado_socio = 'SUSPENDIDO' AND NVL(p_monto_pagado, 0) > 0 THEN
        p_observacion := v_observaciones(3);
    ELSE
        p_observacion := v_observaciones(4);
    END IF;
EXCEPTION
    WHEN NO_DATA_FOUND THEN
        -- Si no existe pago, se considera monto cero y se asigna observacion.
        p_monto_pagado := 0;

        BEGIN
            SELECT estado
            INTO p_estado_socio
            FROM socio
            WHERE id_socio = p_id_socio;
        EXCEPTION
            WHEN NO_DATA_FOUND THEN
                p_estado_socio := 'SIN ESTADO';
        END;

        IF p_estado_socio = 'ACTIVO' THEN
            p_observacion := v_observaciones(2);
        ELSIF p_estado_socio = 'SUSPENDIDO' THEN
            p_observacion := v_observaciones(4);
        ELSE
            p_observacion := 'SOCIO NO ENCONTRADO';
        END IF;

        sp_registra_error(
            SQLERRM,
            'No existe pago registrado para socio ' || p_id_socio ||
            ', plan ' || p_id_plan || ', periodo ' || p_periodo,
            'sp_consulta_pago_mensual'
        );
    WHEN TOO_MANY_ROWS THEN
        p_monto_pagado := 0;
        p_observacion := 'PAGO DUPLICADO';
        sp_registra_error(
            SQLERRM,
            'Existe mas de un pago para socio ' || p_id_socio ||
            ', plan ' || p_id_plan || ', periodo ' || p_periodo,
            'sp_consulta_pago_mensual'
        );
    WHEN OTHERS THEN
        p_monto_pagado := 0;
        p_observacion := 'ERROR AL CONSULTAR PAGO';
        sp_registra_error(
            SQLERRM,
            'Error general al consultar pago de socio ' || p_id_socio,
            'sp_consulta_pago_mensual'
        );
END sp_consulta_pago_mensual;
/

SHOW ERRORS PROCEDURE sp_consulta_pago_mensual;

--------------------------------------------------------------------------------
-- Procedimiento principal de recaudacion mensual.
--------------------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE sp_procesa_recaudacion_mensual (
    p_periodo IN pago_mensual.periodo%TYPE
) IS
    CURSOR cur_planes IS
        SELECT id_plan,
               nombre_plan,
               valor_mensual,
               estado
        FROM plan_gimnasio
        ORDER BY id_plan ASC;

    CURSOR cur_socios_plan (p_id_plan plan_gimnasio.id_plan%TYPE) IS
        SELECT su.id_suscripcion,
               su.estado AS estado_suscripcion,
               so.id_socio,
               so.rut_socio,
               so.dvrun,
               so.pnombre_soc,
               so.snombre_soc,
               so.appaterno_soc,
               so.apmaterno_soc,
               so.fecha_ingreso
        FROM suscripcion su
        JOIN socio so
          ON so.id_socio = su.id_socio
        WHERE su.id_plan = p_id_plan
        ORDER BY so.rut_socio ASC;

    e_plan_inactivo        EXCEPTION;
    e_suscripcion_inactiva EXCEPTION;
    e_periodo_procesado    EXCEPTION;

    v_periodos_previos NUMBER := 0;
    v_estado_socio     socio.estado%TYPE;
    v_observacion      detalle_recaudacion_mensual.observacion_pago%TYPE;
    v_monto_pago       NUMBER(10) := 0;
    v_antiguedad       NUMBER(3) := 0;
    v_monto_descuento  NUMBER(10) := 0;
    v_monto_final      NUMBER(10) := 0;
    v_socios_plan      NUMBER := 0;
    v_total_plan       NUMBER := 0;
    v_nombre_socio     detalle_recaudacion_mensual.socio%TYPE;
BEGIN
    -- Limpieza de tablas de trabajo en tiempo de ejecucion.
    -- Esto permite ejecutar el procedimiento principal todas las veces requeridas.
    EXECUTE IMMEDIATE 'TRUNCATE TABLE detalle_recaudacion_mensual';
    EXECUTE IMMEDIATE 'TRUNCATE TABLE resumen_recaudacion_mensual';
    EXECUTE IMMEDIATE 'TRUNCATE TABLE errores_proceso';

    -- Validacion solicitada antes del procesamiento del periodo.
    SELECT COUNT(*)
    INTO v_periodos_previos
    FROM resumen_recaudacion_mensual
    WHERE periodo = p_periodo;

    IF v_periodos_previos > 0 THEN
        RAISE e_periodo_procesado;
    END IF;

    -- Cursor explicito de planes: se recorren todos para registrar inactivos.
    FOR reg_plan IN cur_planes LOOP
        BEGIN
            v_socios_plan := 0;
            v_total_plan := 0;

            IF reg_plan.estado <> 'ACTIVO' THEN
                RAISE e_plan_inactivo;
            END IF;

            -- Cursor explicito con parametro: socios/suscripciones del plan.
            FOR reg_socio IN cur_socios_plan(reg_plan.id_plan) LOOP
                BEGIN
                    IF reg_socio.estado_suscripcion <> 'ACTIVO' THEN
                        RAISE e_suscripcion_inactiva;
                    END IF;

                    -- Recupera pago y observacion con parametros OUT.
                    sp_consulta_pago_mensual(
                        reg_socio.id_socio,
                        reg_plan.id_plan,
                        p_periodo,
                        v_monto_pago,
                        v_estado_socio,
                        v_observacion
                    );

                    -- Calculos de negocio realizados en PL/SQL.
                    v_antiguedad := fn_calcula_antiguedad(reg_socio.fecha_ingreso);
                    v_monto_descuento := fn_calcula_descuento(
                        reg_socio.fecha_ingreso,
                        reg_plan.valor_mensual
                    );
                    -- Si existe pago registrado, se respeta el monto pagado real.
                    -- Si no existe pago, la recaudacion efectiva del socio es cero.
                    IF NVL(v_monto_pago, 0) > 0 THEN
                        v_monto_final := v_monto_pago;
                    ELSE
                        v_monto_final := 0;
                    END IF;

                    v_nombre_socio := TRIM(
                        reg_socio.pnombre_soc || ' ' ||
                        NVL(reg_socio.snombre_soc || ' ', '') ||
                        reg_socio.appaterno_soc || ' ' ||
                        NVL(reg_socio.apmaterno_soc, '')
                    );

                    -- Registro del detalle solicitado por socio.
                    INSERT INTO detalle_recaudacion_mensual (
                        periodo,
                        plan,
                        rut_socio,
                        socio,
                        estado_socio,
                        monto_pago,
                        antiguedad,
                        monto_descuento,
                        monto_final,
                        observacion_pago
                    ) VALUES (
                        p_periodo,
                        reg_plan.nombre_plan,
                        TO_CHAR(reg_socio.rut_socio) || '-' || reg_socio.dvrun,
                        v_nombre_socio,
                        v_estado_socio,
                        TO_CHAR(v_monto_pago),
                        v_antiguedad,
                        TO_CHAR(v_monto_descuento),
                        TO_CHAR(v_monto_final),
                        v_observacion
                    );

                    -- Acumula resumen mediante parametros IN OUT.
                    sp_acumula_resumen(v_monto_final, v_socios_plan, v_total_plan);
                EXCEPTION
                    WHEN e_suscripcion_inactiva THEN
                        sp_registra_error(
                            'SUSCRIPCION_INACTIVA',
                            'Suscripcion inactiva id ' || reg_socio.id_suscripcion ||
                            ' del socio ' || reg_socio.id_socio ||
                            ' en plan ' || reg_plan.id_plan,
                            'sp_procesa_recaudacion_mensual'
                        );
                    WHEN DUP_VAL_ON_INDEX THEN
                        sp_registra_error(
                            SQLERRM,
                            'Detalle duplicado para periodo ' || p_periodo ||
                            ', plan ' || reg_plan.nombre_plan ||
                            ', socio ' || reg_socio.rut_socio,
                            'sp_procesa_recaudacion_mensual'
                        );
                    WHEN OTHERS THEN
                        sp_registra_error(
                            SQLERRM,
                            'Error al procesar socio ' || reg_socio.id_socio ||
                            ' del plan ' || reg_plan.id_plan,
                            'sp_procesa_recaudacion_mensual'
                        );
                END;
            END LOOP;

            -- Resumen por plan activo, insertado en orden ascendente de id_plan.
            INSERT INTO resumen_recaudacion_mensual (
                periodo,
                plan,
                socios_procesados,
                total_recaudacion
            ) VALUES (
                p_periodo,
                reg_plan.nombre_plan,
                v_socios_plan,
                v_total_plan
            );
        EXCEPTION
            WHEN e_plan_inactivo THEN
                sp_registra_error(
                    'PLAN_INACTIVO',
                    'Plan inactivo no procesado: ' || reg_plan.id_plan ||
                    ' - ' || reg_plan.nombre_plan,
                    'sp_procesa_recaudacion_mensual'
                );
            WHEN OTHERS THEN
                sp_registra_error(
                    SQLERRM,
                    'Error al procesar plan ' || reg_plan.id_plan,
                    'sp_procesa_recaudacion_mensual'
                );
        END;
    END LOOP;

    COMMIT;
    DBMS_OUTPUT.PUT_LINE('Proceso finalizado correctamente para periodo ' || p_periodo);
EXCEPTION
    WHEN e_periodo_procesado THEN
        sp_registra_error(
            'PERIODO_PROCESADO',
            'El periodo ' || p_periodo || ' ya existe en RESUMEN_RECAUDACION_MENSUAL',
            'sp_procesa_recaudacion_mensual'
        );
        COMMIT;
        RAISE_APPLICATION_ERROR(-20001, 'El periodo ' || p_periodo || ' ya fue procesado.');
    WHEN OTHERS THEN
        ROLLBACK;
        sp_registra_error(
            SQLERRM,
            'Error general no controlado en el proceso mensual',
            'sp_procesa_recaudacion_mensual'
        );
        COMMIT;
        RAISE;
END sp_procesa_recaudacion_mensual;
/

SHOW ERRORS PROCEDURE sp_procesa_recaudacion_mensual;

--------------------------------------------------------------------------------
-- Bloque de prueba: procesa dinamicamente el mes anterior a la ejecucion.
--------------------------------------------------------------------------------
DECLARE
    v_periodo pago_mensual.periodo%TYPE;
BEGIN
    -- Periodo dinamico en formato YYYYMM, sin usar fechas fijas.
    v_periodo := TO_NUMBER(TO_CHAR(ADD_MONTHS(SYSDATE, -1), 'YYYYMM'));
    sp_procesa_recaudacion_mensual(v_periodo);
END;
/

--------------------------------------------------------------------------------
-- Consultas de evidencia para revisar resultados despues de ejecutar el proceso.
--------------------------------------------------------------------------------
PROMPT ===== DETALLE_RECAUDACION_MENSUAL =====;
SELECT periodo,
       plan,
       rut_socio,
       socio,
       estado_socio,
       monto_pago,
       antiguedad,
       monto_descuento,
       monto_final,
       observacion_pago
FROM detalle_recaudacion_mensual
ORDER BY TO_NUMBER(SUBSTR(rut_socio, 1, INSTR(rut_socio, '-') - 1)), plan;

PROMPT ===== RESUMEN_RECAUDACION_MENSUAL =====;
SELECT periodo,
       plan,
       socios_procesados,
       total_recaudacion
FROM resumen_recaudacion_mensual
ORDER BY plan;

PROMPT ===== ERRORES_PROCESO =====;
SELECT id_error,
       msg_oracle,
       msg_error,
       nomsubprograma
FROM errores_proceso
ORDER BY id_error;
