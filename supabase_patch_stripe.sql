-- Stripe Checkout para membresías online.
-- Ejecutar en Supabase → SQL Editor.
-- No borra cobros ni facturas.

CREATE TABLE IF NOT EXISTS public.stripe_pagos (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  stripe_session_id TEXT NOT NULL UNIQUE,
  perfil_id UUID NOT NULL REFERENCES public.perfiles(id),
  tipo_bono_id UUID NOT NULL REFERENCES public.tipos_bono(id),
  importe NUMERIC(10,2) NOT NULL,
  estado TEXT NOT NULL DEFAULT 'pendiente' CHECK (estado IN ('pendiente', 'pagado', 'cancelado')),
  cobro_id UUID,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  pagado_at TIMESTAMPTZ
);

ALTER TABLE public.stripe_pagos ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Clienta ve sus pagos Stripe" ON public.stripe_pagos;
CREATE POLICY "Clienta ve sus pagos Stripe" ON public.stripe_pagos
  FOR SELECT USING (perfil_id = auth.uid());

GRANT SELECT ON public.stripe_pagos TO authenticated;

CREATE OR REPLACE FUNCTION public.stripe_cumplir_pago(
  p_session_id TEXT,
  p_importe_centimos INTEGER
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_pago RECORD;
  v_tipo RECORD;
  v_actual RECORD;
  v_bono_id UUID;
  v_cobro_id UUID := gen_random_uuid();
  v_tx_id UUID;
  v_fecha_inicio DATE := CURRENT_DATE;
  v_dias INT;
  v_es_diario BOOLEAN;
  v_anio INT := EXTRACT(YEAR FROM NOW())::int;
  v_secuencia INT;
  v_numero TEXT;
  v_iva_pct NUMERIC(5,2) := 21;
  v_base NUMERIC(12,2);
  v_iva NUMERIC(12,2);
  v_cliente RECORD;
  v_factura_id UUID;
BEGIN
  IF auth.role() IS DISTINCT FROM 'service_role' THEN
    RAISE EXCEPTION 'Solo el servidor puede confirmar un pago de Stripe.';
  END IF;
  IF p_session_id IS NULL OR btrim(p_session_id) = '' THEN
    RAISE EXCEPTION 'Falta la sesión de Stripe.';
  END IF;

  SELECT * INTO v_pago
  FROM public.stripe_pagos
  WHERE stripe_session_id = p_session_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Pago de Stripe no encontrado.';
  END IF;
  IF v_pago.estado = 'pagado' THEN
    RETURN jsonb_build_object('ok', true, 'ya_cumplido', true, 'cobro_id', v_pago.cobro_id);
  END IF;

  IF p_importe_centimos IS NULL OR p_importe_centimos <> round(v_pago.importe * 100)::int THEN
    RAISE EXCEPTION 'El importe cobrado no coincide con la membresía.';
  END IF;

  SELECT id, nombre, sesiones, duracion_dias, precio, activo
    INTO v_tipo
  FROM public.tipos_bono
  WHERE id = v_pago.tipo_bono_id;
  IF NOT FOUND OR v_tipo.activo IS NOT TRUE THEN
    RAISE EXCEPTION 'La membresía ya no está disponible.';
  END IF;
  IF round(coalesce(v_tipo.precio, 0), 2) <> round(v_pago.importe, 2) THEN
    RAISE EXCEPTION 'El precio de la membresía ha cambiado.';
  END IF;

  v_dias := greatest(1, coalesce(v_tipo.duracion_dias, 28));
  v_es_diario := public.bono_es_diario(v_tipo.id);

  IF v_es_diario IS NOT TRUE THEN
    SELECT b.id, b.tipo_bono_id, b.fecha_fin
      INTO v_actual
    FROM public.bonos_activos b
    WHERE b.perfil_id = v_pago.perfil_id
      AND b.activo = TRUE
      AND b.fecha_fin >= CURRENT_DATE
      AND public.bono_es_diario(b.tipo_bono_id) IS NOT TRUE
    ORDER BY b.fecha_fin DESC
    LIMIT 1;

    IF FOUND AND v_actual.tipo_bono_id = v_tipo.id THEN
      v_fecha_inicio := v_actual.fecha_fin + 1;
    ELSIF FOUND THEN
      UPDATE public.bonos_activos
      SET activo = FALSE
      WHERE perfil_id = v_pago.perfil_id
        AND activo = TRUE
        AND public.bono_es_diario(tipo_bono_id) IS NOT TRUE;
    END IF;
  END IF;

  INSERT INTO public.bonos_activos (
    perfil_id, tipo_bono_id, sesiones_totales, sesiones_usadas,
    fecha_inicio, fecha_fin, activo, asignado_por, notas
  ) VALUES (
    v_pago.perfil_id, v_tipo.id, v_tipo.sesiones, 0,
    v_fecha_inicio, v_fecha_inicio + v_dias, TRUE, v_pago.perfil_id,
    'Stripe'
  ) RETURNING id INTO v_bono_id;

  INSERT INTO public.transacciones (
    perfil_id, bono_activo_id, tipo_bono_id, importe, metodo_pago, nota,
    registrado_por, cobro_id, detalle
  ) VALUES (
    v_pago.perfil_id, v_bono_id, v_tipo.id, v_pago.importe, 'tarjeta',
    'Stripe · ' || v_tipo.nombre, v_pago.perfil_id, v_cobro_id,
    jsonb_build_object('lineas', jsonb_build_array(jsonb_build_object(
      'kind', 'bono', 'nombre', v_tipo.nombre, 'qty', 1,
      'unit', v_pago.importe, 'sesiones', v_tipo.sesiones, 'stripe', true
    )))
  ) RETURNING id INTO v_tx_id;

  SELECT coalesce(iva_porcentaje, 21) INTO v_iva_pct
  FROM public.facturacion_config WHERE id = 1;
  v_iva_pct := coalesce(v_iva_pct, 21);
  v_base := round(v_pago.importe / (1 + v_iva_pct / 100), 2);
  v_iva := round(v_pago.importe - v_base, 2);

  PERFORM pg_advisory_xact_lock(hashtext('nova_factura_' || v_anio::text));
  SELECT COALESCE(MAX(secuencia), 0) + 1 INTO v_secuencia
  FROM public.facturas WHERE anio = v_anio;
  v_numero := 'F-' || v_anio::text || '-' || lpad(v_secuencia::text, 6, '0');

  SELECT p.id AS perfil_id,
         COALESCE(p.nombre || ' ' || coalesce(p.apellidos, ''), p.email) AS cliente_nombre,
         p.email AS cliente_email
    INTO v_cliente
  FROM public.perfiles p
  WHERE p.id = v_pago.perfil_id;

  INSERT INTO public.facturas (
    numero, anio, secuencia, cobro_id, perfil_id, cliente_nombre, cliente_email,
    importe_base, iva_porcentaje, importe_iva, importe_total,
    metodo_pago, nota, lineas, emitida_por, estado
  ) VALUES (
    v_numero, v_anio, v_secuencia, v_cobro_id, v_cliente.perfil_id,
    v_cliente.cliente_nombre, v_cliente.cliente_email,
    v_base, v_iva_pct, v_iva, v_pago.importe,
    'tarjeta', 'Stripe · ' || v_tipo.nombre,
    jsonb_build_array(jsonb_build_object(
      'kind', 'bono', 'nombre', v_tipo.nombre, 'qty', 1, 'unit', v_pago.importe
    )),
    NULL, 'emitida'
  ) RETURNING id INTO v_factura_id;

  UPDATE public.stripe_pagos
  SET estado = 'pagado', cobro_id = v_cobro_id, pagado_at = NOW()
  WHERE id = v_pago.id;

  RETURN jsonb_build_object(
    'ok', true,
    'cobro_id', v_cobro_id,
    'bono_id', v_bono_id,
    'factura_id', v_factura_id,
    'transaccion_id', v_tx_id
  );
END;
$$;

REVOKE ALL ON FUNCTION public.stripe_cumplir_pago(TEXT, INTEGER) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.stripe_cumplir_pago(TEXT, INTEGER) TO service_role;
