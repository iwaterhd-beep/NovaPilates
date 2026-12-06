-- Recepción puede apuntar a una clienta a una clase (hoy / en curso),
-- saltando el margen de antelación del portal. Consume bono y respeta aforo.

CREATE OR REPLACE FUNCTION public.staff_crear_reserva(
  p_cliente_id uuid,
  p_clase_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_staff TEXT;
  v_user_id UUID := p_cliente_id;
  v_clase RECORD;
  v_bono RECORD;
  v_tipo RECORD;
  v_reserva RECORD;
  v_reserva_id UUID;
  v_ocupacion INTEGER;
  v_pos_espera INTEGER := 0;
  v_en_espera BOOLEAN := FALSE;
  v_semana INTEGER := 0;
  v_tope_semana INTEGER := 0;
  v_fin TIMESTAMPTZ;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Debes iniciar sesión.';
  END IF;
  v_staff := public.mi_rol();
  IF v_staff IS NULL OR v_staff NOT IN ('admin', 'empleado') THEN
    RAISE EXCEPTION 'No autorizado.';
  END IF;
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Falta la clienta.';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.perfiles p
    WHERE p.id = v_user_id AND (p.activo IS FALSE OR p.rol <> 'cliente')
  ) THEN
    RAISE EXCEPTION 'La ficha no está activa o no es una clienta.';
  END IF;

  SELECT id, aforo_max, cancelada, fecha_hora, COALESCE(duracion_min, 55) AS duracion_min
  INTO v_clase
  FROM public.clases
  WHERE id = p_clase_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'La clase no existe.';
  END IF;
  IF v_clase.cancelada THEN
    RAISE EXCEPTION 'La clase está cancelada.';
  END IF;

  v_fin := v_clase.fecha_hora + make_interval(mins => v_clase.duracion_min);
  IF v_fin <= NOW() THEN
    RAISE EXCEPTION 'Esa clase ya ha terminado.';
  END IF;

  SELECT id, estado, lista_espera, bono_activo_id
  INTO v_reserva
  FROM public.reservas
  WHERE perfil_id = v_user_id
    AND clase_id = p_clase_id
  FOR UPDATE;

  IF FOUND THEN
    IF v_reserva.estado IN ('confirmada', 'asistida') THEN
      IF COALESCE(v_reserva.lista_espera, FALSE) THEN
        RAISE EXCEPTION 'Ya está en lista de espera para esta clase.';
      END IF;
      RAISE EXCEPTION 'Ya tiene plaza en esta clase.';
    END IF;
    IF v_reserva.estado <> 'cancelada' THEN
      RAISE EXCEPTION 'Ya existe una reserva para esta clase.';
    END IF;
  END IF;

  SELECT COUNT(*)::INTEGER
  INTO v_ocupacion
  FROM public.reservas
  WHERE clase_id = p_clase_id
    AND estado IN ('confirmada', 'asistida')
    AND COALESCE(lista_espera, FALSE) = FALSE;

  IF v_ocupacion >= v_clase.aforo_max THEN
    SELECT COALESCE(MAX(posicion_espera), 0) + 1
    INTO v_pos_espera
    FROM public.reservas
    WHERE clase_id = p_clase_id
      AND estado = 'confirmada'
      AND COALESCE(lista_espera, FALSE) = TRUE;

    IF v_reserva.id IS NOT NULL THEN
      UPDATE public.reservas
      SET estado = 'confirmada',
          fecha_reserva = NOW(),
          fecha_cancelacion = NULL,
          motivo_cancelacion = NULL,
          lista_espera = TRUE,
          posicion_espera = v_pos_espera,
          bono_activo_id = NULL
      WHERE id = v_reserva.id
      RETURNING id INTO v_reserva_id;
    ELSE
      INSERT INTO public.reservas (perfil_id, clase_id, estado, lista_espera, posicion_espera)
      VALUES (v_user_id, p_clase_id, 'confirmada', TRUE, v_pos_espera)
      RETURNING id INTO v_reserva_id;
    END IF;

    v_en_espera := TRUE;
  ELSE
    SELECT id, sesiones_totales, sesiones_usadas, tipo_bono_id
    INTO v_bono
    FROM public.bonos_activos
    WHERE perfil_id = v_user_id
      AND activo = TRUE
      AND fecha_fin >= CURRENT_DATE
    ORDER BY fecha_inicio DESC
    LIMIT 1
    FOR UPDATE;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'La clienta no tiene membresía activa.';
    END IF;
    IF v_bono.sesiones_totales IS NOT NULL AND v_bono.sesiones_usadas >= v_bono.sesiones_totales THEN
      RAISE EXCEPTION 'No le quedan sesiones en la membresía.';
    END IF;

    SELECT nombre, periodicidad, sesiones, duracion_dias, COALESCE(ilimitado, FALSE) AS ilimitado
    INTO v_tipo
    FROM public.tipos_bono
    WHERE id = v_bono.tipo_bono_id;

    IF FOUND AND v_tipo.ilimitado IS NOT TRUE AND COALESCE(v_tipo.sesiones, 0) > 0 THEN
      IF v_tipo.nombre ILIKE '%priority%' THEN
        v_tope_semana := 5;
      ELSIF v_tipo.nombre ILIKE '%essential%' THEN
        v_tope_semana := 2;
      ELSIF v_tipo.periodicidad::text = 'semanal' THEN
        v_tope_semana := v_tipo.sesiones;
      ELSIF COALESCE(v_tipo.duracion_dias, 0) >= 7 THEN
        v_tope_semana := CEIL(v_tipo.sesiones::numeric * 7 / v_tipo.duracion_dias)::integer;
      END IF;

      IF v_tope_semana > 0 THEN
        SELECT COUNT(*)::INTEGER
        INTO v_semana
        FROM public.reservas r
        JOIN public.clases c ON c.id = r.clase_id
        WHERE r.perfil_id = v_user_id
          AND r.estado IN ('confirmada', 'asistida')
          AND COALESCE(r.lista_espera, FALSE) = FALSE
          AND date_trunc('week', c.fecha_hora AT TIME ZONE 'Europe/Madrid')
            = date_trunc('week', v_clase.fecha_hora AT TIME ZONE 'Europe/Madrid');

        IF v_semana >= v_tope_semana THEN
          RAISE EXCEPTION 'Esta membresía permite % clases por semana.', v_tope_semana;
        END IF;
      END IF;
    END IF;

    IF v_reserva.id IS NOT NULL THEN
      UPDATE public.reservas
      SET estado = 'confirmada',
          fecha_reserva = NOW(),
          fecha_cancelacion = NULL,
          motivo_cancelacion = NULL,
          lista_espera = FALSE,
          posicion_espera = NULL,
          bono_activo_id = v_bono.id
      WHERE id = v_reserva.id
      RETURNING id INTO v_reserva_id;
    ELSE
      INSERT INTO public.reservas (perfil_id, clase_id, bono_activo_id, estado, lista_espera, posicion_espera)
      VALUES (v_user_id, p_clase_id, v_bono.id, 'confirmada', FALSE, NULL)
      RETURNING id INTO v_reserva_id;
    END IF;

    UPDATE public.bonos_activos
    SET sesiones_usadas = sesiones_usadas + 1
    WHERE id = v_bono.id;
  END IF;

  RETURN jsonb_build_object(
    'reserva_id', v_reserva_id,
    'en_espera', v_en_espera,
    'posicion_espera', CASE WHEN v_en_espera THEN v_pos_espera ELSE NULL END
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.staff_crear_reserva(uuid, uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.staff_crear_reserva(uuid, uuid) FROM anon;
GRANT EXECUTE ON FUNCTION public.staff_crear_reserva(uuid, uuid) TO authenticated;
