-- Últimos cambios NŌVA (correo de Paola, 21 dic 2026).
-- Ejecutar en Supabase → SQL Editor DESPUÉS de supabase_patch_devoluciones.sql.
-- No borra cobros, facturas ni numeración.

-- ───────────────────────────────────────────────
-- 1. Disciplinas, aforo y catálogo
-- ───────────────────────────────────────────────
INSERT INTO public.disciplinas (nombre, descripcion, color_hex, activa, orden)
SELECT 'Barre', 'Inspirado en el ballet', '#c9a96e', TRUE, 4
WHERE NOT EXISTS (SELECT 1 FROM public.disciplinas WHERE lower(nombre) = 'barre');

INSERT INTO public.disciplinas (nombre, descripcion, color_hex, activa, orden)
SELECT 'Sculpt', 'Pilates con carga adicional', '#c9a96e', TRUE, 5
WHERE NOT EXISTS (SELECT 1 FROM public.disciplinas WHERE lower(nombre) = 'sculpt');

UPDATE public.disciplinas
SET activa = TRUE
WHERE lower(nombre) IN ('reformer pilates', 'pilates suelo', 'yoga', 'barre', 'sculpt');

UPDATE public.clases
SET aforo_max = 11
WHERE cancelada IS NOT TRUE
  AND fecha_hora >= NOW()
  AND aforo_max IN (12, 15);

ALTER TABLE public.productos_tienda
  ADD COLUMN IF NOT EXISTS descripcion TEXT;

ALTER TABLE public.perfiles
  ADD COLUMN IF NOT EXISTS puesto TEXT;

ALTER TABLE public.perfiles
  ADD COLUMN IF NOT EXISTS permisos JSONB NOT NULL DEFAULT '{}'::jsonb;

-- El editor SQL no tiene auth.uid(). El trigger actual bloquea cualquier UPDATE de perfiles.
CREATE OR REPLACE FUNCTION public.guard_perfiles_sensitive_fields()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN NEW;
  END IF;

  IF public.mi_rol() = 'admin' THEN
    RETURN NEW;
  END IF;

  NEW.rol := OLD.rol;
  NEW.activo := OLD.activo;
  NEW.notas := OLD.notas;
  NEW.email := OLD.email;
  NEW.id := OLD.id;
  NEW.puesto := OLD.puesto;
  NEW.permisos := OLD.permisos;

  IF NOT (NEW.id = auth.uid() AND NEW.debe_definir_password IS FALSE) THEN
    NEW.debe_definir_password := OLD.debe_definir_password;
  END IF;

  RETURN NEW;
END;
$$;

UPDATE public.perfiles
SET puesto = 'propietaria'
WHERE rol = 'admin' AND (puesto IS NULL OR puesto = '');

UPDATE public.perfiles
SET puesto = 'recepcion'
WHERE rol = 'empleado' AND (puesto IS NULL OR puesto = '');

-- ───────────────────────────────────────────────
-- 2. Permisos
-- ───────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.mi_puesto()
RETURNS TEXT
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT COALESCE(
    NULLIF(p.puesto, ''),
    CASE WHEN p.rol = 'admin' THEN 'propietaria' WHEN p.rol = 'empleado' THEN 'recepcion' ELSE 'cliente' END
  )
  FROM public.perfiles p
  WHERE p.id = auth.uid();
$$;

CREATE OR REPLACE FUNCTION public.permiso_staff(p_clave TEXT)
RETURNS BOOLEAN
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_puesto TEXT := public.mi_puesto();
  v_permisos JSONB;
  v_flag BOOLEAN;
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN FALSE;
  END IF;
  SELECT permisos INTO v_permisos FROM public.perfiles WHERE id = auth.uid();
  IF v_permisos ? p_clave THEN
    v_flag := COALESCE((v_permisos ->> p_clave)::boolean, FALSE);
    RETURN v_flag;
  END IF;
  IF v_puesto = 'propietaria' THEN
    RETURN TRUE;
  END IF;
  IF v_puesto = 'gestora' THEN
    RETURN p_clave IN ('finanzas');
  END IF;
  IF v_puesto = 'recepcion' THEN
    RETURN p_clave IN ('cobrar', 'caja', 'clases', 'devolver', 'regalar');
  END IF;
  IF v_puesto = 'profesora' THEN
    RETURN p_clave IN ('clases');
  END IF;
  RETURN public.mi_rol() IN ('admin', 'empleado');
END;
$$;

GRANT EXECUTE ON FUNCTION public.mi_puesto() TO authenticated;
GRANT EXECUTE ON FUNCTION public.permiso_staff(TEXT) TO authenticated;

DROP POLICY IF EXISTS "Staff ve facturas" ON public.facturas;
CREATE POLICY "Staff ve facturas" ON public.facturas
  FOR SELECT USING (public.permiso_staff('finanzas') OR public.mi_rol() = 'admin');

DROP POLICY IF EXISTS "Clienta ve sus facturas" ON public.facturas;
CREATE POLICY "Clienta ve sus facturas" ON public.facturas
  FOR SELECT USING (perfil_id = auth.uid());

DROP POLICY IF EXISTS "Staff ve transacciones" ON public.transacciones;
CREATE POLICY "Staff ve transacciones" ON public.transacciones
  FOR SELECT TO authenticated
  USING (
    public.mi_rol() = 'admin'
    OR public.permiso_staff('finanzas')
    OR (public.mi_rol() = 'empleado' AND registrado_por = auth.uid())
  );

-- ───────────────────────────────────────────────
-- 3. Crédito que se consume al reservar
--    Se usa primero el bono que caduca antes y aún tiene sesión.
--    Un Bono Diario no cuenta para el tope semanal de la membresía.
-- ───────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.bono_es_diario(p_tipo UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SET search_path = public
AS $$
  SELECT COALESCE((
    SELECT (COALESCE(t.sesiones, 0) = 1 AND COALESCE(t.ilimitado, FALSE) IS NOT TRUE)
        OR t.nombre ILIKE '%diario%'
    FROM public.tipos_bono t
    WHERE t.id = p_tipo
  ), FALSE);
$$;

CREATE OR REPLACE FUNCTION public.elegir_bono_reserva(p_perfil UUID, p_fecha_clase TIMESTAMPTZ)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_dia DATE := (p_fecha_clase AT TIME ZONE 'Europe/Madrid')::date;
  v_bono RECORD;
  v_tipo RECORD;
  v_tope INT := 0;
  v_semana INT := 0;
  v_elegido UUID;
BEGIN
  FOR v_bono IN
    SELECT b.id, b.sesiones_totales, b.sesiones_usadas, b.tipo_bono_id, b.fecha_fin
    FROM public.bonos_activos b
    WHERE b.perfil_id = p_perfil
      AND b.activo = TRUE
      AND b.fecha_inicio <= v_dia
      AND b.fecha_fin >= v_dia
      AND (b.sesiones_totales IS NULL OR b.sesiones_usadas < b.sesiones_totales)
    ORDER BY b.fecha_fin ASC, b.fecha_inicio ASC
    FOR UPDATE
  LOOP
    SELECT nombre, periodicidad, sesiones, duracion_dias, COALESCE(ilimitado, FALSE) AS ilimitado
      INTO v_tipo
    FROM public.tipos_bono
    WHERE id = v_bono.tipo_bono_id;

    v_tope := 0;
    IF public.bono_es_diario(v_bono.tipo_bono_id) IS NOT TRUE
       AND v_tipo.ilimitado IS NOT TRUE
       AND COALESCE(v_tipo.sesiones, 0) > 0 THEN
      IF v_tipo.nombre ILIKE '%priority%' THEN
        v_tope := 5;
      ELSIF v_tipo.nombre ILIKE '%essential%' THEN
        v_tope := 2;
      ELSIF v_tipo.periodicidad::text = 'semanal' THEN
        v_tope := v_tipo.sesiones;
      ELSIF COALESCE(v_tipo.duracion_dias, 0) >= 7 THEN
        v_tope := CEIL(v_tipo.sesiones::numeric * 7 / v_tipo.duracion_dias)::integer;
      END IF;
    END IF;

    IF v_tope > 0 THEN
      SELECT COUNT(*)::INTEGER INTO v_semana
      FROM public.reservas r
      JOIN public.clases c ON c.id = r.clase_id
      JOIN public.bonos_activos b2 ON b2.id = r.bono_activo_id
      WHERE r.perfil_id = p_perfil
        AND r.estado IN ('confirmada', 'asistida')
        AND COALESCE(r.lista_espera, FALSE) = FALSE
        AND public.bono_es_diario(b2.tipo_bono_id) IS NOT TRUE
        AND date_trunc('week', c.fecha_hora AT TIME ZONE 'Europe/Madrid')
          = date_trunc('week', p_fecha_clase AT TIME ZONE 'Europe/Madrid');
      IF v_semana >= v_tope THEN
        CONTINUE;
      END IF;
    END IF;

    v_elegido := v_bono.id;
    EXIT;
  END LOOP;

  IF v_elegido IS NULL THEN
    RAISE EXCEPTION 'No hay sesiones disponibles en la membresía ni en un bono adicional.';
  END IF;
  RETURN v_elegido;
END;
$$;

-- Sustituye el bloque de elección de bono dentro de las dos funciones de reserva.
-- Se reescriben completas para que el crédito se descuente al confirmar, no al asistir.

CREATE OR REPLACE FUNCTION public.crear_reserva_segura(p_clase_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_user_id UUID := auth.uid();
  v_clase RECORD;
  v_bono_id UUID;
  v_reserva RECORD;
  v_reserva_id UUID;
  v_ocupacion INTEGER;
  v_margen_reserva_dias INTEGER := 0;
  v_pos_espera INTEGER := 0;
  v_en_espera BOOLEAN := FALSE;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Debes iniciar sesión.';
  END IF;
  IF EXISTS (SELECT 1 FROM public.perfiles p WHERE p.id = v_user_id AND p.activo IS FALSE) THEN
    RAISE EXCEPTION 'La cuenta no está activa.';
  END IF;

  SELECT id, aforo_max, cancelada, fecha_hora
  INTO v_clase
  FROM public.clases
  WHERE id = p_clase_id
  FOR UPDATE;

  IF NOT FOUND THEN RAISE EXCEPTION 'La clase no existe.'; END IF;
  IF v_clase.cancelada THEN RAISE EXCEPTION 'La clase está cancelada.'; END IF;
  IF v_clase.fecha_hora <= NOW() THEN RAISE EXCEPTION 'No se puede reservar una clase pasada.'; END IF;

  SELECT margen_reserva_dias INTO v_margen_reserva_dias FROM public.ajustes_centro WHERE id = 1;
  IF COALESCE(v_margen_reserva_dias, 0) > 0
    AND v_clase.fecha_hora < NOW() + make_interval(days => v_margen_reserva_dias) THEN
    RAISE EXCEPTION 'Debes reservar con al menos % días de antelación.', v_margen_reserva_dias;
  END IF;

  SELECT id, estado, lista_espera, bono_activo_id
  INTO v_reserva
  FROM public.reservas
  WHERE perfil_id = v_user_id AND clase_id = p_clase_id
  FOR UPDATE;

  IF FOUND THEN
    IF v_reserva.estado IN ('confirmada', 'asistida') THEN
      IF COALESCE(v_reserva.lista_espera, FALSE) THEN
        RAISE EXCEPTION 'Ya estás en lista de espera para esta clase.';
      END IF;
      RAISE EXCEPTION 'Ya tienes una reserva activa para esta clase.';
    END IF;
    IF v_reserva.estado <> 'cancelada' THEN
      RAISE EXCEPTION 'Ya existe una reserva para esta clase.';
    END IF;
  END IF;

  SELECT COUNT(*)::INTEGER INTO v_ocupacion
  FROM public.reservas
  WHERE clase_id = p_clase_id
    AND estado IN ('confirmada', 'asistida')
    AND COALESCE(lista_espera, FALSE) = FALSE;

  IF v_ocupacion >= v_clase.aforo_max THEN
    SELECT COALESCE(MAX(posicion_espera), 0) + 1 INTO v_pos_espera
    FROM public.reservas
    WHERE clase_id = p_clase_id AND estado = 'confirmada' AND COALESCE(lista_espera, FALSE) = TRUE;

    IF v_reserva.id IS NOT NULL THEN
      UPDATE public.reservas
      SET estado = 'confirmada', fecha_reserva = NOW(), fecha_cancelacion = NULL,
          motivo_cancelacion = NULL, lista_espera = TRUE, posicion_espera = v_pos_espera, bono_activo_id = NULL
      WHERE id = v_reserva.id
      RETURNING id INTO v_reserva_id;
    ELSE
      INSERT INTO public.reservas (perfil_id, clase_id, estado, lista_espera, posicion_espera)
      VALUES (v_user_id, p_clase_id, 'confirmada', TRUE, v_pos_espera)
      RETURNING id INTO v_reserva_id;
    END IF;
    v_en_espera := TRUE;
  ELSE
    v_bono_id := public.elegir_bono_reserva(v_user_id, v_clase.fecha_hora);
    IF v_reserva.id IS NOT NULL THEN
      UPDATE public.reservas
      SET estado = 'confirmada', fecha_reserva = NOW(), fecha_cancelacion = NULL,
          motivo_cancelacion = NULL, lista_espera = FALSE, posicion_espera = NULL, bono_activo_id = v_bono_id
      WHERE id = v_reserva.id
      RETURNING id INTO v_reserva_id;
    ELSE
      INSERT INTO public.reservas (perfil_id, clase_id, bono_activo_id, estado, lista_espera, posicion_espera)
      VALUES (v_user_id, p_clase_id, v_bono_id, 'confirmada', FALSE, NULL)
      RETURNING id INTO v_reserva_id;
    END IF;
    UPDATE public.bonos_activos SET sesiones_usadas = sesiones_usadas + 1 WHERE id = v_bono_id;
  END IF;

  RETURN jsonb_build_object(
    'reserva_id', v_reserva_id,
    'en_espera', v_en_espera,
    'posicion_espera', CASE WHEN v_en_espera THEN v_pos_espera ELSE NULL END
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.staff_crear_reserva(p_cliente_id uuid, p_clase_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_user_id UUID := p_cliente_id;
  v_clase RECORD;
  v_bono_id UUID;
  v_reserva RECORD;
  v_reserva_id UUID;
  v_ocupacion INTEGER;
  v_pos_espera INTEGER := 0;
  v_en_espera BOOLEAN := FALSE;
  v_fin TIMESTAMPTZ;
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Debes iniciar sesión.'; END IF;
  IF public.mi_rol() NOT IN ('admin', 'empleado') THEN RAISE EXCEPTION 'No autorizado.'; END IF;
  IF public.permiso_staff('clases') IS NOT TRUE AND public.mi_rol() <> 'admin' THEN
    RAISE EXCEPTION 'No autorizado.';
  END IF;
  IF v_user_id IS NULL THEN RAISE EXCEPTION 'Falta la clienta.'; END IF;
  IF EXISTS (
    SELECT 1 FROM public.perfiles p
    WHERE p.id = v_user_id AND (p.activo IS FALSE OR p.rol <> 'cliente')
  ) THEN
    RAISE EXCEPTION 'La ficha no está activa o no es una clienta.';
  END IF;

  SELECT id, aforo_max, cancelada, fecha_hora, COALESCE(duracion_min, 55) AS duracion_min
  INTO v_clase FROM public.clases WHERE id = p_clase_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'La clase no existe.'; END IF;
  IF v_clase.cancelada THEN RAISE EXCEPTION 'La clase está cancelada.'; END IF;
  v_fin := v_clase.fecha_hora + make_interval(mins => v_clase.duracion_min);
  IF v_fin <= NOW() THEN RAISE EXCEPTION 'Esa clase ya ha terminado.'; END IF;

  SELECT id, estado, lista_espera, bono_activo_id INTO v_reserva
  FROM public.reservas WHERE perfil_id = v_user_id AND clase_id = p_clase_id FOR UPDATE;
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

  SELECT COUNT(*)::INTEGER INTO v_ocupacion
  FROM public.reservas
  WHERE clase_id = p_clase_id AND estado IN ('confirmada', 'asistida') AND COALESCE(lista_espera, FALSE) = FALSE;

  IF v_ocupacion >= v_clase.aforo_max THEN
    SELECT COALESCE(MAX(posicion_espera), 0) + 1 INTO v_pos_espera
    FROM public.reservas
    WHERE clase_id = p_clase_id AND estado = 'confirmada' AND COALESCE(lista_espera, FALSE) = TRUE;
    IF v_reserva.id IS NOT NULL THEN
      UPDATE public.reservas
      SET estado = 'confirmada', fecha_reserva = NOW(), fecha_cancelacion = NULL,
          motivo_cancelacion = NULL, lista_espera = TRUE, posicion_espera = v_pos_espera, bono_activo_id = NULL
      WHERE id = v_reserva.id RETURNING id INTO v_reserva_id;
    ELSE
      INSERT INTO public.reservas (perfil_id, clase_id, estado, lista_espera, posicion_espera)
      VALUES (v_user_id, p_clase_id, 'confirmada', TRUE, v_pos_espera)
      RETURNING id INTO v_reserva_id;
    END IF;
    v_en_espera := TRUE;
  ELSE
    v_bono_id := public.elegir_bono_reserva(v_user_id, v_clase.fecha_hora);
    IF v_reserva.id IS NOT NULL THEN
      UPDATE public.reservas
      SET estado = 'confirmada', fecha_reserva = NOW(), fecha_cancelacion = NULL,
          motivo_cancelacion = NULL, lista_espera = FALSE, posicion_espera = NULL, bono_activo_id = v_bono_id
      WHERE id = v_reserva.id RETURNING id INTO v_reserva_id;
    ELSE
      INSERT INTO public.reservas (perfil_id, clase_id, bono_activo_id, estado, lista_espera, posicion_espera)
      VALUES (v_user_id, p_clase_id, v_bono_id, 'confirmada', FALSE, NULL)
      RETURNING id INTO v_reserva_id;
    END IF;
    UPDATE public.bonos_activos SET sesiones_usadas = sesiones_usadas + 1 WHERE id = v_bono_id;
  END IF;

  RETURN jsonb_build_object(
    'reserva_id', v_reserva_id,
    'en_espera', v_en_espera,
    'posicion_espera', CASE WHEN v_en_espera THEN v_pos_espera ELSE NULL END
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.crear_reserva_segura(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.crear_reserva_segura(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.staff_crear_reserva(uuid, uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.staff_crear_reserva(uuid, uuid) TO authenticated;

-- ───────────────────────────────────────────────
-- 4. Cobro: 0 €, cortesía, bono adicional y renovación anticipada
-- ───────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.tpv_cobrar_ticket(
  p_cliente_id UUID,
  p_metodo_pago TEXT,
  p_nota TEXT DEFAULT NULL,
  p_lineas JSONB DEFAULT '[]'::jsonb,
  p_vale_codigo TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_rol TEXT;
  v_cliente RECORD;
  v_metodo TEXT := lower(trim(coalesce(p_metodo_pago, '')));
  v_linea JSONB;
  v_kind TEXT;
  v_idx INT := 0;
  v_bono_count INT := 0;
  v_qty INT;
  v_importe NUMERIC(10,2);
  v_valor NUMERIC(10,2);
  v_nombre TEXT;
  v_tipo RECORD;
  v_prod RECORD;
  v_bono_id UUID;
  v_tx_id UUID;
  v_cobro_id UUID := gen_random_uuid();
  v_fecha_inicio DATE := CURRENT_DATE;
  v_fecha_fin DATE;
  v_dias INT;
  v_nota_linea TEXT;
  v_nota_global TEXT := nullif(trim(coalesce(p_nota, '')), '');
  v_total NUMERIC(10,2) := 0;
  v_resumen TEXT[] := ARRAY[]::TEXT[];
  v_tx_ids UUID[] := ARRAY[]::UUID[];
  v_line_label TEXT;
  v_detalle JSONB;
  v_vale RECORD;
  v_vale_id UUID;
  v_vale_restante NUMERIC(12,2);
  v_actual RECORD;
  v_es_diario BOOLEAN;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'Debes iniciar sesión.'; END IF;
  v_rol := public.mi_rol();
  IF v_rol IS NULL OR v_rol NOT IN ('empleado', 'admin') THEN RAISE EXCEPTION 'No autorizado.'; END IF;
  IF public.permiso_staff('cobrar') IS NOT TRUE AND v_rol <> 'admin' THEN
    RAISE EXCEPTION 'No tienes permiso para cobrar.';
  END IF;
  IF v_metodo NOT IN ('efectivo', 'tarjeta', 'transferencia', 'vale', 'cortesia') THEN
    RAISE EXCEPTION 'Método de pago no válido.';
  END IF;
  IF v_metodo = 'cortesia' AND public.permiso_staff('regalar') IS NOT TRUE AND v_rol <> 'admin' THEN
    RAISE EXCEPTION 'No tienes permiso para registrar una cortesía.';
  END IF;
  IF p_cliente_id IS NULL THEN RAISE EXCEPTION 'Selecciona un cliente.'; END IF;

  SELECT id, email, rol INTO v_cliente FROM public.perfiles WHERE id = p_cliente_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'Cliente no encontrado.'; END IF;
  IF jsonb_typeof(p_lineas) IS DISTINCT FROM 'array' OR jsonb_array_length(p_lineas) = 0 THEN
    RAISE EXCEPTION 'El ticket está vacío.';
  END IF;

  IF v_metodo = 'vale' THEN
    IF p_vale_codigo IS NULL OR btrim(p_vale_codigo) = '' THEN
      RAISE EXCEPTION 'Introduce el código del ticket regalo.';
    END IF;
    SELECT * INTO v_vale FROM public.vales_regalo WHERE upper(codigo) = upper(btrim(p_vale_codigo));
    IF NOT FOUND THEN RAISE EXCEPTION 'El código del ticket regalo no existe.'; END IF;
    IF v_vale.estado = 'anulado' THEN RAISE EXCEPTION 'Este ticket regalo fue anulado.'; END IF;
    IF v_vale.estado = 'canjeado' OR v_vale.saldo <= 0 THEN RAISE EXCEPTION 'Este ticket regalo ya está agotado.'; END IF;
    IF v_vale.valido_hasta < CURRENT_DATE THEN RAISE EXCEPTION 'Este ticket regalo ha caducado.'; END IF;
    v_vale_id := v_vale.id;
  END IF;

  FOR v_linea IN SELECT * FROM jsonb_array_elements(p_lineas) LOOP
    IF lower(coalesce(v_linea->>'kind', '')) = 'bono' THEN
      v_bono_count := v_bono_count + 1;
    END IF;
  END LOOP;
  IF v_bono_count > 1 THEN RAISE EXCEPTION 'Solo puede haber un bono por ticket.'; END IF;

  FOR v_linea IN SELECT * FROM jsonb_array_elements(p_lineas) LOOP
    v_idx := v_idx + 1;
    v_kind := lower(trim(coalesce(v_linea->>'kind', '')));

    IF v_kind = 'producto' THEN
      v_qty := greatest(1, least(99, coalesce((v_linea->>'qty')::int, 1)));
      IF (v_linea->>'producto_id') IS NULL OR (v_linea->>'producto_id') = '' THEN
        RAISE EXCEPTION 'Línea %: falta producto_id.', v_idx;
      END IF;
      SELECT id, nombre, precio_referencia, activo INTO v_prod
      FROM public.productos_tienda WHERE id = (v_linea->>'producto_id')::uuid;
      IF NOT FOUND OR v_prod.activo IS NOT TRUE THEN
        RAISE EXCEPTION 'Línea %: producto no disponible.', v_idx;
      END IF;
      v_valor := round(coalesce(v_prod.precio_referencia, 0) * v_qty, 2);
      IF v_valor < 0 THEN RAISE EXCEPTION 'Línea %: importe inválido.', v_idx; END IF;
      v_importe := CASE WHEN v_metodo = 'cortesia' THEN 0 ELSE v_valor END;
      IF v_metodo <> 'cortesia' AND v_importe = 0 AND v_valor = 0 THEN
        v_importe := 0;
      END IF;
      v_nombre := v_prod.nombre;
      v_nota_linea := CASE WHEN v_metodo = 'cortesia' THEN 'Cortesía · ' ELSE 'Tienda · ' END || v_nombre;
      IF v_qty > 1 THEN v_nota_linea := v_nota_linea || ' × ' || v_qty::text; END IF;
      IF v_metodo = 'cortesia' THEN
        v_nota_linea := v_nota_linea || ' · valor ' || to_char(v_valor, 'FM999999990.00') || ' €';
      END IF;
      IF v_nota_global IS NOT NULL THEN v_nota_linea := v_nota_linea || ' · ' || v_nota_global; END IF;
      v_detalle := jsonb_build_object('lineas', jsonb_build_array(jsonb_build_object(
        'kind', 'producto', 'nombre', v_nombre, 'qty', v_qty,
        'unit', coalesce(v_prod.precio_referencia, 0), 'cortesia', v_metodo = 'cortesia'
      )));
      INSERT INTO public.transacciones (
        perfil_id, bono_activo_id, tipo_bono_id, importe, metodo_pago, nota,
        registrado_por, cobro_id, detalle, vale_regalo_id
      ) VALUES (
        p_cliente_id, NULL, NULL, v_importe, v_metodo, v_nota_linea, v_uid,
        v_cobro_id, v_detalle, v_vale_id
      ) RETURNING id INTO v_tx_id;
      v_tx_ids := array_append(v_tx_ids, v_tx_id);
      v_line_label := v_nombre || CASE WHEN v_qty > 1 THEN ' ×' || v_qty::text ELSE '' END
        || ' (' || to_char(v_importe, 'FM999999990.00') || ' €)';
      v_resumen := array_append(v_resumen, v_line_label);
      v_total := v_total + v_importe;

    ELSIF v_kind = 'bono' THEN
      IF (v_linea->>'tipo_bono_id') IS NULL OR (v_linea->>'tipo_bono_id') = '' THEN
        RAISE EXCEPTION 'Línea %: falta tipo_bono_id.', v_idx;
      END IF;
      SELECT id, nombre, sesiones, duracion_dias, precio, activo, COALESCE(ilimitado, FALSE) AS ilimitado
        INTO v_tipo FROM public.tipos_bono WHERE id = (v_linea->>'tipo_bono_id')::uuid;
      IF NOT FOUND OR v_tipo.activo IS NOT TRUE THEN
        RAISE EXCEPTION 'Línea %: tipo de bono no disponible.', v_idx;
      END IF;
      v_valor := round(coalesce(v_tipo.precio, 0), 2);
      IF v_valor < 0 THEN RAISE EXCEPTION 'Línea %: importe de bono inválido.', v_idx; END IF;
      v_importe := CASE WHEN v_metodo = 'cortesia' THEN 0 ELSE v_valor END;
      v_dias := greatest(1, coalesce(v_tipo.duracion_dias, 30));
      v_es_diario := public.bono_es_diario(v_tipo.id);
      v_fecha_inicio := CURRENT_DATE;

      IF v_es_diario THEN
        -- El diario se suma. No toca la membresía vigente.
        NULL;
      ELSE
        SELECT b.id, b.tipo_bono_id, b.fecha_fin
          INTO v_actual
        FROM public.bonos_activos b
        WHERE b.perfil_id = p_cliente_id
          AND b.activo = TRUE
          AND b.fecha_fin >= CURRENT_DATE
          AND public.bono_es_diario(b.tipo_bono_id) IS NOT TRUE
        ORDER BY b.fecha_fin DESC
        LIMIT 1;

        IF FOUND AND v_actual.tipo_bono_id = v_tipo.id THEN
          -- Renovación anticipada: el ciclo nuevo empieza al día siguiente del vencimiento actual.
          v_fecha_inicio := v_actual.fecha_fin + 1;
        ELSIF FOUND THEN
          UPDATE public.bonos_activos
          SET activo = FALSE
          WHERE perfil_id = p_cliente_id
            AND activo = TRUE
            AND public.bono_es_diario(tipo_bono_id) IS NOT TRUE;
        END IF;
      END IF;

      v_fecha_fin := v_fecha_inicio + v_dias;
      INSERT INTO public.bonos_activos (
        perfil_id, tipo_bono_id, sesiones_totales, sesiones_usadas,
        fecha_inicio, fecha_fin, activo, asignado_por, notas
      ) VALUES (
        p_cliente_id, v_tipo.id, v_tipo.sesiones, 0,
        v_fecha_inicio, v_fecha_fin, TRUE, v_uid,
        CASE WHEN v_metodo = 'cortesia' THEN 'Cortesía TPV' ELSE 'TPV' END
      ) RETURNING id INTO v_bono_id;

      v_detalle := jsonb_build_object('lineas', jsonb_build_array(jsonb_build_object(
        'kind', 'bono', 'nombre', v_tipo.nombre, 'qty', 1,
        'unit', coalesce(v_tipo.precio, 0), 'sesiones', v_tipo.sesiones,
        'cortesia', v_metodo = 'cortesia', 'valor', v_valor
      )));
      INSERT INTO public.transacciones (
        perfil_id, bono_activo_id, tipo_bono_id, importe, metodo_pago, nota,
        registrado_por, cobro_id, detalle, vale_regalo_id
      ) VALUES (
        p_cliente_id, v_bono_id, v_tipo.id, v_importe, v_metodo,
        CASE
          WHEN v_metodo = 'cortesia' THEN trim(both ' ·' from ('Cortesía · valor ' || to_char(v_valor, 'FM999999990.00') || ' €' || coalesce(' · ' || v_nota_global, '')))
          ELSE v_nota_global
        END,
        v_uid, v_cobro_id, v_detalle, v_vale_id
      ) RETURNING id INTO v_tx_id;
      v_tx_ids := array_append(v_tx_ids, v_tx_id);
      v_line_label := v_tipo.nombre || ' (' || to_char(v_importe, 'FM999999990.00') || ' €)';
      v_resumen := array_append(v_resumen, v_line_label);
      v_total := v_total + v_importe;
    ELSE
      RAISE EXCEPTION 'Línea %: tipo no reconocido (usa bono o producto).', v_idx;
    END IF;
  END LOOP;

  IF v_total < 0 THEN RAISE EXCEPTION 'Total del ticket inválido.'; END IF;
  IF v_metodo <> 'cortesia' AND v_total = 0 THEN
    -- Precio 0 de catálogo: se registra, pero debe ir como cortesía para dejar motivo.
    RAISE EXCEPTION 'Un ticket a 0 € se registra como cortesía. Indica el motivo.';
  END IF;

  IF v_metodo = 'vale' THEN
    IF v_total > v_vale.saldo THEN
      RAISE EXCEPTION 'Saldo del ticket regalo insuficiente: % € para un total de % €.',
        to_char(v_vale.saldo, 'FM999999990.00'), to_char(v_total, 'FM999999990.00');
    END IF;
    v_vale_restante := v_vale.saldo - v_total;
    UPDATE public.vales_regalo
    SET saldo = v_vale_restante,
        estado = CASE WHEN v_vale_restante <= 0 THEN 'canjeado' ELSE 'activo' END,
        canjeado_at = CASE WHEN v_vale_restante <= 0 THEN NOW() ELSE canjeado_at END
    WHERE id = v_vale_id;
    INSERT INTO public.vales_regalo_uso (vale_id, cobro_id, monto, usado_en, registrado_por)
    VALUES (v_vale_id, v_cobro_id, v_total, p_cliente_id, v_uid);
    RETURN jsonb_build_object(
      'ok', true, 'cobro_id', v_cobro_id, 'total', v_total, 'metodo_pago', v_metodo,
      'lineas', to_jsonb(v_resumen), 'num_lineas', jsonb_array_length(p_lineas),
      'transaccion_ids', to_jsonb(v_tx_ids), 'vale_codigo', v_vale.codigo, 'vale_restante', v_vale_restante
    );
  END IF;

  RETURN jsonb_build_object(
    'ok', true, 'cobro_id', v_cobro_id, 'total', v_total, 'metodo_pago', v_metodo,
    'lineas', to_jsonb(v_resumen), 'num_lineas', jsonb_array_length(p_lineas),
    'transaccion_ids', to_jsonb(v_tx_ids)
  );
END;
$$;

GRANT EXECUTE ON FUNCTION public.tpv_cobrar_ticket(UUID, TEXT, TEXT, JSONB, TEXT) TO authenticated;

-- Cambio de membresía cobrando solo la diferencia. No devuelve dinero si la nueva es más barata.
CREATE OR REPLACE FUNCTION public.tpv_cambiar_membresia(
  p_cliente_id UUID,
  p_tipo_bono_id UUID,
  p_metodo_pago TEXT,
  p_nota TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_actual RECORD;
  v_nuevo RECORD;
  v_diff NUMERIC(10,2);
  v_bono_id UUID;
  v_tx_id UUID;
  v_cobro_id UUID := gen_random_uuid();
  v_metodo TEXT := lower(trim(coalesce(p_metodo_pago, '')));
  v_dias INT;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'Debes iniciar sesión.'; END IF;
  IF public.mi_rol() NOT IN ('admin', 'empleado') THEN RAISE EXCEPTION 'No autorizado.'; END IF;
  IF public.permiso_staff('cobrar') IS NOT TRUE AND public.mi_rol() <> 'admin' THEN
    RAISE EXCEPTION 'No tienes permiso para cobrar.';
  END IF;
  IF v_metodo NOT IN ('efectivo', 'tarjeta', 'transferencia') THEN
    RAISE EXCEPTION 'Método de pago no válido.';
  END IF;

  SELECT b.id, b.tipo_bono_id, t.nombre, t.precio
    INTO v_actual
  FROM public.bonos_activos b
  JOIN public.tipos_bono t ON t.id = b.tipo_bono_id
  WHERE b.perfil_id = p_cliente_id
    AND b.activo = TRUE
    AND b.fecha_fin >= CURRENT_DATE
    AND public.bono_es_diario(b.tipo_bono_id) IS NOT TRUE
  ORDER BY b.fecha_fin DESC
  LIMIT 1;
  IF NOT FOUND THEN
    SELECT b.id, b.tipo_bono_id, t.nombre, t.precio
      INTO v_actual
    FROM public.bonos_activos b
    JOIN public.tipos_bono t ON t.id = b.tipo_bono_id
    WHERE b.perfil_id = p_cliente_id
      AND b.activo = TRUE
      AND b.fecha_fin >= CURRENT_DATE
      AND public.bono_es_diario(b.tipo_bono_id) IS TRUE
    ORDER BY b.fecha_fin DESC
    LIMIT 1;
  END IF;
  IF NOT FOUND THEN RAISE EXCEPTION 'La clienta no tiene un bono vigente que cambiar.'; END IF;

  SELECT id, nombre, sesiones, duracion_dias, precio, activo
    INTO v_nuevo
  FROM public.tipos_bono WHERE id = p_tipo_bono_id;
  IF NOT FOUND OR v_nuevo.activo IS NOT TRUE THEN RAISE EXCEPTION 'Membresía no disponible.'; END IF;
  IF public.bono_es_diario(v_nuevo.id) THEN
    RAISE EXCEPTION 'Un bono diario se compra aparte y no sustituye la membresía.';
  END IF;
  IF v_nuevo.id = v_actual.tipo_bono_id THEN
    RAISE EXCEPTION 'Esa ya es la membresía vigente. Usa la renovación normal.';
  END IF;

  v_diff := greatest(0, round(coalesce(v_nuevo.precio, 0) - coalesce(v_actual.precio, 0), 2));
  v_dias := greatest(1, coalesce(v_nuevo.duracion_dias, 28));

  UPDATE public.bonos_activos
  SET activo = FALSE
  WHERE id = v_actual.id;

  UPDATE public.bonos_activos
  SET activo = FALSE
  WHERE perfil_id = p_cliente_id
    AND activo = TRUE
    AND id <> v_actual.id
    AND public.bono_es_diario(tipo_bono_id) IS NOT TRUE;

  INSERT INTO public.bonos_activos (
    perfil_id, tipo_bono_id, sesiones_totales, sesiones_usadas,
    fecha_inicio, fecha_fin, activo, asignado_por, notas
  ) VALUES (
    p_cliente_id, v_nuevo.id, v_nuevo.sesiones, 0,
    CURRENT_DATE, CURRENT_DATE + v_dias, TRUE, v_uid,
    'Cambio desde ' || v_actual.nombre
  ) RETURNING id INTO v_bono_id;

  INSERT INTO public.transacciones (
    perfil_id, bono_activo_id, tipo_bono_id, importe, metodo_pago, nota,
    registrado_por, cobro_id, detalle
  ) VALUES (
    p_cliente_id, v_bono_id, v_nuevo.id, v_diff, v_metodo,
    trim(both ' ·' from ('Cambio de membresía · diferencia ' || to_char(v_diff, 'FM999999990.00') || ' €' || coalesce(' · ' || nullif(trim(p_nota), ''), ''))),
    v_uid, v_cobro_id,
    jsonb_build_object('lineas', jsonb_build_array(jsonb_build_object(
      'kind', 'bono', 'nombre', 'Cambio a ' || v_nuevo.nombre, 'qty', 1, 'unit', v_diff,
      'desde', v_actual.nombre, 'precio_nuevo', v_nuevo.precio, 'precio_anterior', v_actual.precio
    )))
  ) RETURNING id INTO v_tx_id;

  RETURN jsonb_build_object(
    'ok', true, 'cobro_id', v_cobro_id, 'total', v_diff, 'metodo_pago', v_metodo,
    'transaccion_ids', jsonb_build_array(v_tx_id), 'bono_id', v_bono_id
  );
END;
$$;

GRANT EXECUTE ON FUNCTION public.tpv_cambiar_membresia(UUID, UUID, TEXT, TEXT) TO authenticated;

-- ───────────────────────────────────────────────
-- 5. Cancelar bono vigente sin borrar la clienta
--    Las reservas futuras de ese bono se cancelan y no se devuelve dinero.
-- ───────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.cancelar_bono_vigente(p_bono_id UUID)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_bono RECORD;
  v_canceladas INT := 0;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'Debes iniciar sesión.'; END IF;
  IF public.mi_rol() <> 'admin' AND public.permiso_staff('regalar') IS NOT TRUE THEN
    RAISE EXCEPTION 'No autorizado.';
  END IF;
  SELECT * INTO v_bono FROM public.bonos_activos WHERE id = p_bono_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Bono no encontrado.'; END IF;

  UPDATE public.reservas r
  SET estado = 'cancelada',
      fecha_cancelacion = NOW(),
      motivo_cancelacion = 'Bono cancelado'
  FROM public.clases c
  WHERE r.clase_id = c.id
    AND r.bono_activo_id = p_bono_id
    AND r.estado = 'confirmada'
    AND c.fecha_hora > NOW();
  GET DIAGNOSTICS v_canceladas = ROW_COUNT;

  UPDATE public.bonos_activos
  SET activo = FALSE,
      notas = trim(both ' ·' from coalesce(notas, '') || ' · Cancelado sin devolución')
  WHERE id = p_bono_id;

  RETURN jsonb_build_object('ok', true, 'reservas_canceladas', v_canceladas);
END;
$$;

GRANT EXECUTE ON FUNCTION public.cancelar_bono_vigente(UUID) TO authenticated;

-- ───────────────────────────────────────────────
-- 6. Reabrir la caja de hoy si se cerró por error
-- ───────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.reabrir_caja_diaria()
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_hoy DATE := (NOW() AT TIME ZONE 'Europe/Madrid')::date;
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Debes iniciar sesión.'; END IF;
  IF public.mi_rol() <> 'admin' THEN
    RAISE EXCEPTION 'Solo la propietaria puede reabrir la caja.';
  END IF;
  UPDATE public.caja_diaria
  SET estado = 'abierta',
      cerrada_por = NULL,
      cerrada_at = NULL,
      notas_cierre = trim(both ' ·' from coalesce(notas_cierre, '') || ' · Reabierta')
  WHERE estado = 'cerrada'
    AND fecha IN (v_hoy, CURRENT_DATE);
  IF NOT FOUND THEN
    RAISE EXCEPTION 'La caja de hoy no está cerrada.';
  END IF;
END;
$$;

GRANT EXECUTE ON FUNCTION public.reabrir_caja_diaria() TO authenticated;

-- Nadie se autoasigna puesto ni permisos desde su propio perfil.
-- El editor SQL (auth.uid() vacío) sí puede actualizar perfiles.
CREATE OR REPLACE FUNCTION public.guard_perfiles_sensitive_fields()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN NEW;
  END IF;

  IF public.mi_rol() = 'admin' THEN
    RETURN NEW;
  END IF;

  NEW.rol := OLD.rol;
  NEW.activo := OLD.activo;
  NEW.notas := OLD.notas;
  NEW.email := OLD.email;
  NEW.id := OLD.id;
  NEW.puesto := OLD.puesto;
  NEW.permisos := OLD.permisos;

  IF NOT (NEW.id = auth.uid() AND NEW.debe_definir_password IS FALSE) THEN
    NEW.debe_definir_password := OLD.debe_definir_password;
  END IF;

  RETURN NEW;
END;
$$;
