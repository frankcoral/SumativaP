/* =========================================================
   PRY2206 - SUMATIVA S8
   HOTEL “LA ÚLTIMA OPORTUNIDAD”
   Caso 1: Trigger TOTAL_CONSUMOS
   Caso 2: Package + Funciones + Procedimiento
   ========================================================= */
SET SERVEROUTPUT ON;

------------------------------------------------------------
-- 0) Limpieza
------------------------------------------------------------
BEGIN EXECUTE IMMEDIATE 'DROP TRIGGER trg_upd_total_consumos'; EXCEPTION WHEN OTHERS THEN NULL; END;
/
BEGIN EXECUTE IMMEDIATE 'DROP PACKAGE pkg_cobranza_hotel';     EXCEPTION WHEN OTHERS THEN NULL; END;
/
BEGIN EXECUTE IMMEDIATE 'DROP FUNCTION fn_agencia_huesped';    EXCEPTION WHEN OTHERS THEN NULL; END;
/
BEGIN EXECUTE IMMEDIATE 'DROP FUNCTION fn_consumos_huesped_usd'; EXCEPTION WHEN OTHERS THEN NULL; END;
/
BEGIN EXECUTE IMMEDIATE 'DROP PROCEDURE sp_genera_detalle_diario'; EXCEPTION WHEN OTHERS THEN NULL; END;
/

------------------------------------------------------------
-- CASO 1) TRIGGER: Mantiene TOTAL_CONSUMOS al I/U/D en CONSUMO
------------------------------------------------------------
CREATE OR REPLACE TRIGGER trg_upd_total_consumos
AFTER INSERT OR UPDATE OR DELETE ON consumo
FOR EACH ROW
DECLARE
    v_existe NUMBER;
BEGIN
    IF INSERTING THEN
        SELECT COUNT(*)
          INTO v_existe
          FROM total_consumos
         WHERE id_huesped = :NEW.id_huesped;

        IF v_existe = 0 THEN
            INSERT INTO total_consumos (id_huesped, monto_consumos)
            VALUES (:NEW.id_huesped, :NEW.monto);
        ELSE
            UPDATE total_consumos
               SET monto_consumos = NVL(monto_consumos,0) + :NEW.monto
             WHERE id_huesped = :NEW.id_huesped;
        END IF;

    ELSIF UPDATING THEN
        UPDATE total_consumos
           SET monto_consumos = NVL(monto_consumos,0) + (:NEW.monto - :OLD.monto)
         WHERE id_huesped = :NEW.id_huesped;

    ELSIF DELETING THEN
        UPDATE total_consumos
           SET monto_consumos = NVL(monto_consumos,0) - :OLD.monto
         WHERE id_huesped = :OLD.id_huesped;
    END IF;
END;
/

SHOW ERRORS;

------------------------------------------------------------
-- Prueba trigger 
------------------------------------------------------------

BEGIN
    -- Borra consumos de prueba anteriores
    DELETE FROM consumo
     WHERE id_reserva = 1587
       AND id_huesped = 340006
       AND monto = 150;

    COMMIT;
END;
/


DECLARE
    v_new_id NUMBER;
BEGIN
    SELECT NVL(MAX(id_consumo),0) + 1 INTO v_new_id FROM consumo;

    INSERT INTO consumo (id_consumo, id_reserva, id_huesped, monto)
    VALUES (v_new_id, 1587, 340006, 150);

    DELETE FROM consumo WHERE id_consumo = 11473;

    UPDATE consumo SET monto = 95 WHERE id_consumo = 10688;

    COMMIT;
    DBMS_OUTPUT.PUT_LINE('Prueba trigger OK. Nuevo ID_CONSUMO='||v_new_id);
END;
/
-- Capturas sugeridas
SELECT * FROM consumo
 WHERE id_huesped IN (340003,340004,340006,340008,340009)
 ORDER BY id_consumo;

SELECT * FROM total_consumos
 WHERE id_huesped IN (340003,340004,340006,340008,340009)
 ORDER BY id_huesped;

------------------------------------------------------------
-- CASO 2) PACKAGE: Tours en USD (si no hay tours -> 0)
------------------------------------------------------------
CREATE OR REPLACE PACKAGE pkg_cobranza_hotel IS
    g_monto_tours_usd NUMBER; -- opcional

    FUNCTION fn_tours_huesped_usd(p_id_huesped IN NUMBER) RETURN NUMBER;
END pkg_cobranza_hotel;
/
SHOW ERRORS;

CREATE OR REPLACE PACKAGE BODY pkg_cobranza_hotel IS
    FUNCTION fn_tours_huesped_usd(p_id_huesped IN NUMBER) RETURN NUMBER IS
        v_total NUMBER;
    BEGIN
        SELECT NVL(SUM(t.valor_tour * NVL(ht.num_personas,1)),0)
          INTO v_total
          FROM huesped_tour ht
          JOIN tour t ON t.id_tour = ht.id_tour
         WHERE ht.id_huesped = p_id_huesped;

        g_monto_tours_usd := NVL(v_total,0);
        RETURN NVL(v_total,0);
    EXCEPTION
        WHEN OTHERS THEN
            g_monto_tours_usd := 0;
            RETURN 0;
    END;
END pkg_cobranza_hotel;
/
SHOW ERRORS;

------------------------------------------------------------
-- FUNCIÓN: Agencia del huésped (log en REG_ERRORES si falla)
------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_agencia_huesped(p_id_huesped IN NUMBER)
RETURN VARCHAR2
IS
    v_agencia agencia.nom_agencia%TYPE;
    v_msg     VARCHAR2(300);
BEGIN
    -- JOIN (no LEFT): si no hay agencia, cae en NO_DATA_FOUND
    SELECT a.nom_agencia
      INTO v_agencia
      FROM huesped h
      JOIN agencia a ON a.id_agencia = h.id_agencia
     WHERE h.id_huesped = p_id_huesped;

    RETURN v_agencia;

EXCEPTION
    WHEN NO_DATA_FOUND THEN
        v_msg := 'Error en la función FN_AGENCIA al recuperar la agencia del huesped con Id '
                 || p_id_huesped || ' ' || SQLERRM;

        INSERT INTO reg_errores (id_error, nomsubprograma, msg_error)
        VALUES (sq_error.NEXTVAL, 'FN_AGENCIA_HUESPED', SUBSTR(v_msg,1,300));

        RETURN 'NO REGISTRA AGENCIA';

    WHEN OTHERS THEN
        v_msg := 'Error en la función FN_AGENCIA al recuperar la agencia del huesped con Id '
                 || p_id_huesped || ' ' || SQLERRM;

        INSERT INTO reg_errores (id_error, nomsubprograma, msg_error)
        VALUES (sq_error.NEXTVAL, 'FN_AGENCIA_HUESPED', SUBSTR(v_msg,1,300));

        RETURN 'NO REGISTRA AGENCIA';
END;
/
SHOW ERRORS;

------------------------------------------------------------
-- FUNCIÓN: Consumos del huésped (TOTAL_CONSUMOS). Si no hay -> 0
------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_consumos_huesped_usd(p_id_huesped IN NUMBER)
RETURN NUMBER
IS
    v_consumos NUMBER;
    v_msg      VARCHAR2(300);
BEGIN
    SELECT monto_consumos
      INTO v_consumos
      FROM total_consumos
     WHERE id_huesped = p_id_huesped;

    RETURN NVL(v_consumos,0);

EXCEPTION
    WHEN NO_DATA_FOUND THEN
        v_msg := 'Error en la función FN_CONSUMOS al recuperar los consumos del cliente con Id '
                 || p_id_huesped || ' ' || SQLERRM;

        INSERT INTO reg_errores (id_error, nomsubprograma, msg_error)
        VALUES (sq_error.NEXTVAL, 'FN_CONSUMOS_HUESPED_USD', SUBSTR(v_msg,1,300));

        RETURN 0;

    WHEN OTHERS THEN
        v_msg := 'Error en la función FN_CONSUMOS al recuperar los consumos del cliente con Id '
                 || p_id_huesped || ' ' || SQLERRM;

        INSERT INTO reg_errores (id_error, nomsubprograma, msg_error)
        VALUES (sq_error.NEXTVAL, 'FN_CONSUMOS_HUESPED_USD', SUBSTR(v_msg,1,300));

        RETURN 0;
END;
/
SHOW ERRORS;

------------------------------------------------------------
-- PROCEDIMIENTO: Genera DETALLE_DIARIO_HUESPEDES (en CLP)
------------------------------------------------------------
CREATE OR REPLACE PROCEDURE sp_genera_detalle_diario(
    p_fecha_proceso IN DATE,
    p_tipo_cambio   IN NUMBER
)
IS
    CURSOR c_salidas IS
        SELECT r.id_reserva,
               r.id_huesped,
               r.estadia,
               h.nom_huesped,
               h.appat_huesped,
               h.apmat_huesped
          FROM reserva r
          JOIN huesped h ON h.id_huesped = r.id_huesped
         WHERE TRUNC(r.ingreso) + r.estadia = TRUNC(p_fecha_proceso)
         ORDER BY h.appat_huesped, h.apmat_huesped, h.nom_huesped;

    v_nombre        VARCHAR2(60);
    v_agencia       VARCHAR2(40);

    v_aloj_usd      NUMBER;
    v_cons_usd      NUMBER;
    v_tours_usd     NUMBER;

    v_personas      NUMBER := 1;
    v_personas_usd  NUMBER;

    v_sub_usd       NUMBER;
    v_pct_cons      NUMBER;
    v_desc_cons_usd NUMBER;

    v_desc_age_usd  NUMBER;
    v_total_usd     NUMBER;
BEGIN
    EXECUTE IMMEDIATE 'TRUNCATE TABLE detalle_diario_huespedes';
    EXECUTE IMMEDIATE 'TRUNCATE TABLE reg_errores';

    FOR r IN c_salidas LOOP
        v_nombre := TRIM(r.nom_huesped || ' ' || r.appat_huesped || ' ' || r.apmat_huesped);

        v_agencia   := fn_agencia_huesped(r.id_huesped);
        v_cons_usd  := fn_consumos_huesped_usd(r.id_huesped);
        v_tours_usd := pkg_cobranza_hotel.fn_tours_huesped_usd(r.id_huesped);

        -- Alojamiento: (habitación + minibar) * días
        SELECT NVL(SUM((hb.valor_habitacion + hb.valor_minibar) * r.estadia),0)
          INTO v_aloj_usd
          FROM detalle_reserva dr
          JOIN habitacion hb ON hb.id_habitacion = dr.id_habitacion
         WHERE dr.id_reserva = r.id_reserva;

        -- 35.000 CLP por persona -> USD
        v_personas_usd := (35000 * v_personas) / p_tipo_cambio;

        -- Subtotal USD
        v_sub_usd := v_aloj_usd + v_cons_usd + v_tours_usd + v_personas_usd;

        -- % descuento consumos por tramo
        BEGIN
            SELECT NVL(pct,0)
              INTO v_pct_cons
              FROM tramos_consumos
             WHERE v_cons_usd BETWEEN NVL(vmin_tramo,0) AND NVL(vmax_tramo,999999999);
        EXCEPTION
            WHEN NO_DATA_FOUND THEN v_pct_cons := 0;
        END;

        v_desc_cons_usd := v_cons_usd * (v_pct_cons/100);

        -- Descuento agencia (solo Viajes Alberti 12%)
        IF UPPER(TRIM(v_agencia)) = 'VIAJES ALBERTI' THEN
            v_desc_age_usd := v_sub_usd * 0.12;
        ELSE
            v_desc_age_usd := 0;
        END IF;

        v_total_usd := v_sub_usd - v_desc_cons_usd - v_desc_age_usd;

        INSERT INTO detalle_diario_huespedes
            (id_huesped, nombre, agencia, alojamiento, consumos, tours,
             subtotal_pago, descuento_consumos, descuentos_agencia, total)
        VALUES
            (r.id_huesped,
             v_nombre,
             v_agencia,
             ROUND(v_aloj_usd * p_tipo_cambio),
             ROUND(v_cons_usd * p_tipo_cambio),
             ROUND(v_tours_usd * p_tipo_cambio),
             ROUND(v_sub_usd * p_tipo_cambio),
             ROUND(v_desc_cons_usd * p_tipo_cambio),
             ROUND(v_desc_age_usd * p_tipo_cambio),
             ROUND(v_total_usd * p_tipo_cambio));
    END LOOP;

    COMMIT;
END;
/
SHOW ERRORS;

------------------------------------------------------------
-- Prueba procedimiento (enunciado)
------------------------------------------------------------
BEGIN
    sp_genera_detalle_diario(
        p_fecha_proceso => TO_DATE('18/08/2021','DD/MM/YYYY'),
        p_tipo_cambio   => 915
    );
END;
/
-- Capturas sugeridas
SELECT * FROM detalle_diario_huespedes ORDER BY agencia, nombre;
SELECT * FROM reg_errores ORDER BY id_error;

