-- El equipo (admin/empleado) cambia su propia contraseña desde el panel.

CREATE OR REPLACE FUNCTION public.staff_cambiar_mi_password(p_new_password text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, extensions
AS $$
DECLARE
  v_rol text;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Debes iniciar sesión.';
  END IF;
  v_rol := public.mi_rol();
  IF v_rol IS NULL OR v_rol NOT IN ('admin', 'empleado') THEN
    RAISE EXCEPTION 'Solo el equipo del estudio puede cambiar la contraseña aquí.';
  END IF;
  IF p_new_password IS NULL OR length(p_new_password) < 6 THEN
    RAISE EXCEPTION 'La contraseña debe tener al menos 6 caracteres.';
  END IF;
  UPDATE auth.users
  SET encrypted_password = crypt(p_new_password, gen_salt('bf')),
      updated_at = now()
  WHERE id = auth.uid();
  IF NOT FOUND THEN
    RAISE EXCEPTION 'No se encontró la cuenta.';
  END IF;
  UPDATE public.perfiles
  SET debe_definir_password = false,
      updated_at = now()
  WHERE id = auth.uid();
END;
$$;

REVOKE ALL ON FUNCTION public.staff_cambiar_mi_password(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.staff_cambiar_mi_password(text) FROM anon;
GRANT EXECUTE ON FUNCTION public.staff_cambiar_mi_password(text) TO authenticated;
