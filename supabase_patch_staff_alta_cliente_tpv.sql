-- El equipo de recepción (empleado) puede dar de alta clientas desde el TPV.
-- No puede crear empleados ni admin.

CREATE OR REPLACE FUNCTION public.admin_crear_usuario(
  p_email text,
  p_password text,
  p_nombre text,
  p_rol text DEFAULT 'cliente'::text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'auth', 'extensions'
AS $function$
DECLARE
  v_new_user_id UUID := gen_random_uuid();
  v_now TIMESTAMPTZ := NOW();
  v_rol public.rol_usuario;
  v_password TEXT;
  v_debe_definir BOOLEAN := FALSE;
  v_staff TEXT;
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Debes iniciar sesión.'; END IF;
  v_staff := public.mi_rol();
  IF v_staff IS NULL OR v_staff NOT IN ('admin', 'empleado') THEN
    RAISE EXCEPTION 'No autorizado.';
  END IF;
  IF v_staff = 'empleado' THEN
    p_rol := 'cliente';
  END IF;

  IF p_email IS NULL OR btrim(p_email) = '' THEN RAISE EXCEPTION 'El email es obligatorio.'; END IF;
  IF p_nombre IS NULL OR btrim(p_nombre) = '' THEN RAISE EXCEPTION 'El nombre es obligatorio.'; END IF;

  IF p_rol IS NULL OR btrim(p_rol) = '' THEN p_rol := 'cliente'; END IF;
  IF p_rol NOT IN ('cliente', 'empleado', 'admin') THEN
    RAISE EXCEPTION 'Rol no válido. Usa cliente, empleado o admin.';
  END IF;
  v_rol := p_rol::public.rol_usuario;

  IF p_password IS NULL OR btrim(p_password) = '' THEN
    IF v_rol <> 'cliente' THEN
      RAISE EXCEPTION 'Empleado/admin necesitan contraseña (mínimo 8 caracteres).';
    END IF;
    v_password := encode(gen_random_bytes(24), 'hex');
    v_debe_definir := TRUE;
  ELSE
    IF length(p_password) < 8 THEN
      RAISE EXCEPTION 'La contraseña debe tener al menos 8 caracteres.';
    END IF;
    v_password := p_password;
    v_debe_definir := FALSE;
  END IF;

  IF EXISTS (SELECT 1 FROM auth.users WHERE email = lower(btrim(p_email))) THEN
    RAISE EXCEPTION 'Ya existe un usuario con ese email.';
  END IF;

  INSERT INTO auth.users (
    id, instance_id, aud, role, email, encrypted_password, email_confirmed_at,
    confirmation_token, recovery_token, email_change_token_new, email_change,
    phone, phone_change, phone_change_token, email_change_token_current,
    reauthentication_token, raw_app_meta_data, raw_user_meta_data,
    is_sso_user, is_anonymous, created_at, updated_at
  ) VALUES (
    v_new_user_id, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated',
    lower(btrim(p_email)), crypt(v_password, gen_salt('bf')), v_now,
    '', '', '', '',
    NULL, '', '', '',
    '', jsonb_build_object('provider', 'email', 'providers', ARRAY['email'], 'rol', v_rol::text), jsonb_build_object('nombre', p_nombre),
    FALSE, FALSE, v_now, v_now
  );

  INSERT INTO auth.identities (
    id, user_id, identity_data, provider, provider_id, last_sign_in_at, created_at, updated_at
  ) VALUES (
    gen_random_uuid(), v_new_user_id,
    jsonb_build_object('sub', v_new_user_id::text, 'email', lower(btrim(p_email)), 'email_verified', true, 'phone_verified', false),
    'email', lower(btrim(p_email)), v_now, v_now, v_now
  );

  INSERT INTO public.perfiles (id, email, nombre, rol, activo, debe_definir_password, created_at, updated_at)
  VALUES (v_new_user_id, lower(btrim(p_email)), p_nombre, v_rol, TRUE, v_debe_definir, v_now, v_now)
  ON CONFLICT (id) DO UPDATE
  SET email = EXCLUDED.email,
      nombre = EXCLUDED.nombre,
      rol = EXCLUDED.rol,
      activo = TRUE,
      debe_definir_password = EXCLUDED.debe_definir_password,
      updated_at = v_now;

  RETURN v_new_user_id;
END;
$function$;

REVOKE ALL ON FUNCTION public.admin_crear_usuario(text, text, text, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.admin_crear_usuario(text, text, text, text) FROM anon;
GRANT EXECUTE ON FUNCTION public.admin_crear_usuario(text, text, text, text) TO authenticated;
