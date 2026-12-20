-- ============================================================
-- VARIAS IMPRESORAS + IMPRIMIR CUALQUIER ARCHIVO (agente v8)
-- Proyecto: Hospital de Laredo — app Wichanzao
-- Aplicar con: node tools/aplicar-sql.mjs sql/040-impresoras-multiples.sql
-- ============================================================
-- Hasta acá había UNA cola y cualquier agente tomaba cualquier trabajo.
-- Ahora puede haber agentes en varias PCs:
--
--   * Cada agente se anuncia en 'impresoras' cada 30 s (su latido). La app
--     muestra como «conectada» la que latió hace menos de 90 s.
--   * Un trabajo puede llevar 'destino' = la impresora elegida. Sin destino
--     (NULL) lo toma el primer agente que lo vea, como siempre: así los
--     agentes viejos (v7, sin latido) siguen imprimiendo recetas.
--   * La cola ya no es solo de recetas: 'origen' = 'archivo' para lo que se
--     manda desde Laredo Scan / Subir archivo (sin paciente).
--
-- Esta tabla NO se sincroniza a GERESA.
-- ============================================================

BEGIN;

CREATE TABLE IF NOT EXISTS public.impresoras (
  -- Lo genera el agente la primera vez y lo guarda en su config.json.
  id               UUID PRIMARY KEY,
  -- Cómo se ve en la app: «Tópico Gineco», «Jefatura»... (lo pone el instalador)
  nombre           TEXT NOT NULL,
  impresora        TEXT,          -- nombre de la impresora en Windows
  impresora_estado TEXT,          -- 'ok' o el problema ('no encontrada', 'sin conexión'...)
  equipo           TEXT,          -- nombre de la PC en Windows
  usuario          TEXT,          -- cuenta de la app con la que entra el agente
  version          TEXT,
  modo             TEXT,          -- 'siempre' (arranca sin iniciar sesión) | 'sesion'
  activa           BOOLEAN NOT NULL DEFAULT TRUE,   -- FALSE = no ofrecerla en la app
  visto_at         TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  creado_at        TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- El latido usa la hora del servidor, no la de la PC (que puede estar mal).
CREATE OR REPLACE FUNCTION public.impresoras_latido()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
BEGIN
  NEW.visto_at := NOW();
  IF TG_OP = 'UPDATE' THEN NEW.creado_at := OLD.creado_at; END IF;
  RETURN NEW;
END $$;

DROP TRIGGER IF EXISTS trg_impresoras_latido ON public.impresoras;
CREATE TRIGGER trg_impresoras_latido
  BEFORE INSERT OR UPDATE ON public.impresoras
  FOR EACH ROW EXECUTE FUNCTION public.impresoras_latido();

ALTER TABLE public.impresoras ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.impresoras FROM anon;

DROP POLICY IF EXISTS "impresoras_select" ON public.impresoras;
DROP POLICY IF EXISTS "impresoras_insert" ON public.impresoras;
DROP POLICY IF EXISTS "impresoras_update" ON public.impresoras;
DROP POLICY IF EXISTS "impresoras_delete" ON public.impresoras;
CREATE POLICY "impresoras_select" ON public.impresoras FOR SELECT TO authenticated USING (estoy_aprobado());
CREATE POLICY "impresoras_insert" ON public.impresoras FOR INSERT TO authenticated WITH CHECK (estoy_aprobado());
CREATE POLICY "impresoras_update" ON public.impresoras FOR UPDATE TO authenticated USING (estoy_aprobado());
CREATE POLICY "impresoras_delete" ON public.impresoras FOR DELETE TO authenticated USING (is_admin());

-- Lo que lee la app: «conectada» se calcula con el reloj del servidor.
CREATE OR REPLACE VIEW public.impresoras_disponibles
  WITH (security_invoker = true) AS
SELECT id, nombre, impresora, impresora_estado, equipo, modo, version, activa, visto_at,
       (visto_at > NOW() - INTERVAL '90 seconds')        AS en_linea,
       EXTRACT(EPOCH FROM NOW() - visto_at)::INT         AS hace_seg
  FROM public.impresoras;
REVOKE ALL ON public.impresoras_disponibles FROM anon;
GRANT SELECT ON public.impresoras_disponibles TO authenticated;

-- La cola: destino elegido y trabajos que no son recetas.
ALTER TABLE public.impresiones ALTER COLUMN paciente_id DROP NOT NULL;
ALTER TABLE public.impresiones
  ADD COLUMN IF NOT EXISTS destino UUID REFERENCES public.impresoras(id) ON DELETE SET NULL;
ALTER TABLE public.impresiones
  ADD COLUMN IF NOT EXISTS origen TEXT NOT NULL DEFAULT 'receta';
ALTER TABLE public.impresiones DROP CONSTRAINT IF EXISTS impresiones_origen_check;
ALTER TABLE public.impresiones
  ADD CONSTRAINT impresiones_origen_check CHECK (origen IN ('receta', 'archivo'));

COMMENT ON TABLE public.impresoras IS
  'Agentes de impresión (una fila por PC). Latido cada 30 s; la app ofrece las que latieron hace < 90 s. NO se sincroniza a GERESA.';
COMMENT ON COLUMN public.impresiones.destino IS
  'Impresora elegida en la app. NULL = la toma cualquier agente (compatibilidad con agentes v7).';

COMMIT;

-- Verificación
SELECT column_name, is_nullable, data_type FROM information_schema.columns
 WHERE table_schema = 'public' AND table_name = 'impresiones'
   AND column_name IN ('paciente_id', 'destino', 'origen');
SELECT policyname, cmd FROM pg_policies WHERE tablename = 'impresoras' ORDER BY 1;
