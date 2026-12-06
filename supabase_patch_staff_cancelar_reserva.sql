-- Recepción puede quitar una plaza (hoy / en curso) sin el margen del portal.
-- Devuelve la sesión del bono y, si hay hueco, promociona lista de espera.

CREATE OR REPLACE FUNCTION public.staff_cancelar_reserva(p_reserva_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_staff TEXT;
  v_reserva RECORD;
  v_wait RECORD;
  v_bono_wait RECORD;
  v_clase_titulo TEXT;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Debes iniciar sesión.';
  END IF;
  v_staff := public.mi_rol();
  IF v_staff IS NULL OR v_staff NOT IN ('admin', 'empleado') THEN
    RAISE EXCEPTION 'No autorizado.';
  END IF;
  IF p_reserva_id IS NULL THEN
    RAISE EXCEPTION 'Falta la reserva.';
  END IF;

  SELECT r.id, r.estado, r.bono_activo_id, r.lista_espera, r.clase_id, r.perfil_id,
         c.fecha_hora, c.titulo, COALESCE(c.duracion_min, 55) AS duracion_min
  INTO v_reserva
  FROM public.reservas r
  JOIN public.clases c ON c.id = r.clase_id
  WHERE r.id = p_reserva_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Reserva no encontrada.';
  END IF;
  IF v_reserva.estado = 'cancelada' THEN
    RETURN;
  END IF;
  IF v_reserva.estado = 'asistida' THEN
    RAISE EXCEPTION 'Ya está marcada como asistida. Cámbiala desde Asistencia si hace falta.';
  END IF;

  UPDATE public.reservas
  SET estado = 'cancelada',
      fecha_cancelacion = NOW(),
      motivo_cancelacion = COALESCE(motivo_cancelacion, 'Recepción')
  WHERE id = p_reserva_id;

  IF COALESCE(v_reserva.lista_espera, FALSE) = FALSE AND v_reserva.bono_activo_id IS NOT NULL THEN
    UPDATE public.bonos_activos
    SET sesiones_usadas = GREATEST(sesiones_usadas - 1, 0)
    WHERE id = v_reserva.bono_activo_id;
  END IF;

  IF COALESCE(v_reserva.lista_espera, FALSE) = FALSE THEN
    SELECT *
    INTO v_wait
    FROM public.reservas
    WHERE clase_id = v_reserva.clase_id
      AND estado = 'confirmada'
      AND COALESCE(lista_espera, FALSE) = TRUE
    ORDER BY posicion_espera ASC NULLS LAST, fecha_reserva ASC
    LIMIT 1
    FOR UPDATE;

    IF FOUND THEN
      SELECT id, sesiones_totales, sesiones_usadas
      INTO v_bono_wait
      FROM public.bonos_activos
      WHERE perfil_id = v_wait.perfil_id
        AND activo = TRUE
        AND fecha_fin >= CURRENT_DATE
      ORDER BY fecha_inicio DESC
      LIMIT 1
      FOR UPDATE;

      IF FOUND AND (v_bono_wait.sesiones_totales IS NULL OR v_bono_wait.sesiones_usadas < v_bono_wait.sesiones_totales) THEN
        UPDATE public.reservas
        SET lista_espera = FALSE,
            posicion_espera = NULL,
            bono_activo_id = v_bono_wait.id
        WHERE id = v_wait.id;

        UPDATE public.bonos_activos
        SET sesiones_usadas = sesiones_usadas + 1
        WHERE id = v_bono_wait.id;

        v_clase_titulo := COALESCE(NULLIF(v_reserva.titulo, ''), 'tu clase');

        INSERT INTO public.notificaciones (perfil_id, titulo, mensaje, tipo)
        VALUES (
          v_wait.perfil_id,
          'Plaza confirmada',
          'Se ha liberado una plaza en ' || v_clase_titulo ||
          '. Tu reserva en lista de espera ya está confirmada. ¡Te esperamos!',
          'success'
        );

        WITH ordered AS (
          SELECT id, ROW_NUMBER() OVER (ORDER BY posicion_espera ASC NULLS LAST, fecha_reserva ASC) AS new_pos
          FROM public.reservas
          WHERE clase_id = v_reserva.clase_id
            AND estado = 'confirmada'
            AND COALESCE(lista_espera, FALSE) = TRUE
        )
        UPDATE public.reservas r
        SET posicion_espera = ordered.new_pos
        FROM ordered
        WHERE r.id = ordered.id;
      END IF;
    END IF;
  END IF;
END;
$function$;

REVOKE ALL ON FUNCTION public.staff_cancelar_reserva(uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.staff_cancelar_reserva(uuid) FROM anon;
GRANT EXECUTE ON FUNCTION public.staff_cancelar_reserva(uuid) TO authenticated;
