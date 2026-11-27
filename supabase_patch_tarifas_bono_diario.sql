-- Tarifas nov 2026: Bono Diario 14 €, Essential y Priority. Morning queda fuera del catálogo.

UPDATE public.tipos_bono
SET activo = false, visible_web = false
WHERE nombre = 'NŌVA MORNING';

INSERT INTO public.tipos_bono (
  nombre, descripcion, sesiones, ilimitado, periodicidad, duracion_dias, precio,
  activo, orden, color_hex, visible_web, web_tag, web_meta
)
VALUES (
  'BONO DIARIO',
  'Acceso a una clase de la disciplina que elijas. Sin restricción de horarios, sujeto a disponibilidad. Reserva para una fecha y hora determinadas. Se puede modificar con 24 h de antelación. Sin compromiso ni renovación automática. Si no asistes, el bono queda consumido.',
  1, false, 'mensual', 14, 14.00, true, 5, '#A3968D', true,
  'CLASE SUELTA', '14 € / clase'
)
ON CONFLICT (nombre) DO UPDATE SET
  descripcion = EXCLUDED.descripcion,
  sesiones = 1,
  ilimitado = false,
  duracion_dias = 14,
  precio = 14.00,
  activo = true,
  orden = 5,
  visible_web = true,
  web_tag = EXCLUDED.web_tag,
  web_meta = EXCLUDED.web_meta;

UPDATE public.tipos_bono SET orden = 20, activo = true, visible_web = true WHERE nombre = 'NŌVA ESSENTIAL';
UPDATE public.tipos_bono SET orden = 30, activo = true, visible_web = true WHERE nombre = 'PRIORITY MEMBERSHIP';
