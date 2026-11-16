/* ======================================================================
   WICHANZAO — ESQUEMA PARA SQL SERVER (T-SQL)
   Traducción manual de sql/esquema/esquema-actual.sql (PostgreSQL/Supabase).
   Solo estructura, SIN DATOS. Pensado para SQL Server 2016 o superior
   (usa ISJSON y FOR JSON). Ejecutar en una base vacía.

   ESTADO: escrito a mano y NO probado contra una instancia real de SQL Server.
   Ejecutarlo primero en un ambiente de pruebas y corregir lo que haga falta.

   QUÉ NO ESTÁ AQUÍ (lo reemplaza el backend de la UTES, ver LEEME.md):
     · Políticas RLS de Postgres  → ver REGLAS-DE-SEGURIDAD.md
     · Supabase Auth (auth.users) → el backend usa su propio login; aquí
       workers.id es el identificador del usuario, sin llave foránea.
     · Supabase Storage           → los archivos van a un servidor de archivos.
   ====================================================================== */

SET NOCOUNT ON;
GO

/* ----------------------------------------------------------------------
   TABLAS
   Tipos: uuid→UNIQUEIDENTIFIER, timestamptz→DATETIMEOFFSET, text→NVARCHAR,
   boolean→BIT, jsonb→NVARCHAR(MAX) validado con ISJSON, enum→NVARCHAR+CHECK.
   ---------------------------------------------------------------------- */

CREATE TABLE dbo.servicios (
  clave               NVARCHAR(50)  NOT NULL,
  nombre              NVARCHAR(200) NOT NULL,
  especialidad_geresa NVARCHAR(200) NOT NULL,
  activo              BIT           NOT NULL CONSTRAINT DF_servicios_activo DEFAULT 1,
  orden               INT           NOT NULL CONSTRAINT DF_servicios_orden  DEFAULT 0,
  created_at          DATETIMEOFFSET(3) NOT NULL CONSTRAINT DF_servicios_created DEFAULT SYSDATETIMEOFFSET(),
  CONSTRAINT servicios_pkey PRIMARY KEY (clave)
);
GO

CREATE TABLE dbo.service_codes (
  servicio NVARCHAR(50)  NOT NULL,
  code     NVARCHAR(200) NOT NULL,  -- código de acceso del servicio; ver REGLAS-DE-SEGURIDAD.md
  CONSTRAINT service_codes_pkey PRIMARY KEY (servicio)
);
GO

CREATE TABLE dbo.workers (
  id          UNIQUEIDENTIFIER NOT NULL,           -- id del usuario en el login de la UTES
  folder_id   NVARCHAR(200)    NOT NULL,
  name        NVARCHAR(200)    NOT NULL,
  servicio    NVARCHAR(50)     NOT NULL,
  area        NVARCHAR(200)    NOT NULL,
  is_admin    BIT              NULL CONSTRAINT DF_workers_admin DEFAULT 0,
  picture     NVARCHAR(MAX)    NULL,
  email       NVARCHAR(320)    NULL,
  google      BIT              NULL CONSTRAINT DF_workers_google DEFAULT 0,
  created_at  DATETIMEOFFSET(3) NULL CONSTRAINT DF_workers_created DEFAULT SYSDATETIMEOFFSET(),
  last_active DATETIMEOFFSET(3) NULL CONSTRAINT DF_workers_active  DEFAULT SYSDATETIMEOFFSET(),
  rol         NVARCHAR(20)     NOT NULL CONSTRAINT DF_workers_rol DEFAULT 'medico',
  aprobado    BIT              NOT NULL CONSTRAINT DF_workers_aprobado DEFAULT 0,
  CONSTRAINT workers_pkey PRIMARY KEY (id),
  CONSTRAINT workers_folder_id_key UNIQUE (folder_id),
  CONSTRAINT workers_folder_id_servicio_key UNIQUE (folder_id, servicio),
  CONSTRAINT workers_rol_check CHECK (rol IN ('medico','jefe_info'))
);
GO

CREATE TABLE dbo.recetas_plantillas (
  clave        NVARCHAR(40)  NOT NULL,
  titulo       NVARCHAR(60)  NOT NULL,
  nombre_largo NVARCHAR(120) NOT NULL,
  insumos      NVARCHAR(MAX) NOT NULL CONSTRAINT DF_rp_insumos  DEFAULT '[]',  -- arreglo JSON
  anestesia    NVARCHAR(MAX) NOT NULL CONSTRAINT DF_rp_anest    DEFAULT '[]',  -- arreglo JSON
  es_parto     BIT           NOT NULL CONSTRAINT DF_rp_parto    DEFAULT 0,
  activa       BIT           NOT NULL CONSTRAINT DF_rp_activa   DEFAULT 1,
  orden        INT           NOT NULL CONSTRAINT DF_rp_orden    DEFAULT 100,
  version      INT           NOT NULL CONSTRAINT DF_rp_version  DEFAULT 1,
  created_at   DATETIMEOFFSET(3) NOT NULL CONSTRAINT DF_rp_created DEFAULT SYSDATETIMEOFFSET(),
  updated_at   DATETIMEOFFSET(3) NOT NULL CONSTRAINT DF_rp_updated DEFAULT SYSDATETIMEOFFSET(),
  updated_by   UNIQUEIDENTIFIER  NULL,
  servicio     NVARCHAR(50)  NOT NULL CONSTRAINT DF_rp_servicio DEFAULT 'ginecologia',
  CONSTRAINT recetas_plantillas_pkey PRIMARY KEY (clave),
  CONSTRAINT recetas_plantillas_servicio_fkey FOREIGN KEY (servicio) REFERENCES dbo.servicios(clave) ON UPDATE CASCADE,
  -- clave: solo a-z, 0-9 y _ , de 2 a 40 caracteres (en Postgres era una expresión regular)
  CONSTRAINT recetas_plantillas_clave_check CHECK (LEN(clave) BETWEEN 2 AND 40
        AND clave NOT LIKE '%[^a-z0-9_]%' COLLATE Latin1_General_BIN),
  CONSTRAINT recetas_plantillas_titulo_check CHECK (LEN(LTRIM(RTRIM(titulo))) BETWEEN 1 AND 60),
  CONSTRAINT recetas_plantillas_nombre_largo_check CHECK (LEN(LTRIM(RTRIM(nombre_largo))) BETWEEN 1 AND 120),
  CONSTRAINT recetas_plantillas_insumos_check  CHECK (ISJSON(insumos)  = 1 AND LEFT(LTRIM(insumos), 1)  = '['),
  CONSTRAINT recetas_plantillas_anestesia_check CHECK (ISJSON(anestesia) = 1 AND LEFT(LTRIM(anestesia), 1) = '[')
);
GO

CREATE TABLE dbo.recetas_plantillas_historial (
  id         BIGINT IDENTITY(1,1) NOT NULL,
  clave      NVARCHAR(40)  NOT NULL,
  accion     NVARCHAR(20)  NOT NULL,
  version    INT           NULL,
  antes      NVARCHAR(MAX) NULL,   -- JSON
  despues    NVARCHAR(MAX) NULL,   -- JSON
  por        UNIQUEIDENTIFIER NULL,
  por_nombre NVARCHAR(200) NULL,
  at         DATETIMEOFFSET(3) NOT NULL CONSTRAINT DF_rph_at DEFAULT SYSDATETIMEOFFSET(),
  CONSTRAINT recetas_plantillas_historial_pkey PRIMARY KEY (id),
  CONSTRAINT recetas_plantillas_historial_accion_check CHECK (accion IN ('crear','editar','archivar','reactivar'))
);
GO

CREATE TABLE dbo.pacientes (
  id   UNIQUEIDENTIFIER NOT NULL CONSTRAINT DF_pac_id DEFAULT NEWID(),
  dni  NVARCHAR(20)  NOT NULL,
  nombre NVARCHAR(200) NOT NULL,
  hcl  NVARCHAR(50)  NULL,
  telefono NVARCHAR(20) NULL,
  diagnostico NVARCHAR(MAX) NULL,
  estado NVARCHAR(20) NOT NULL CONSTRAINT DF_pac_estado DEFAULT 'en_tramite',
  laboratorio_completo BIT NOT NULL CONSTRAINT DF_pac_lab  DEFAULT 0,
  ekg                  BIT NOT NULL CONSTRAINT DF_pac_ekg  DEFAULT 0,
  fecha_cita_cardiologia    DATE NULL,
  fecha_cita_anestesiologia DATE NULL,
  riesgo_qx             BIT NOT NULL CONSTRAINT DF_pac_rqx  DEFAULT 0,
  riesgo_anestesiologico BIT NOT NULL CONSTRAINT DF_pac_ranest DEFAULT 0,
  hcl_hospitalizacion   BIT NOT NULL CONSTRAINT DF_pac_hclh DEFAULT 0,
  consentimientos       BIT NOT NULL CONSTRAINT DF_pac_cons DEFAULT 0,
  solicitud_sala_dejada BIT NOT NULL CONSTRAINT DF_pac_sala DEFAULT 0,
  fecha_cirugia DATE NULL,
  turno NVARCHAR(10) NULL,
  cama_hospitalizacion NVARCHAR(20) NULL,
  fecha_hospitalizacion DATETIMEOFFSET(3) NULL,
  fecha_resolucion      DATETIMEOFFSET(3) NULL,
  motivo_suspension NVARCHAR(MAX) NULL,
  created_by UNIQUEIDENTIFIER NULL,
  created_at DATETIMEOFFSET(3) NOT NULL CONSTRAINT DF_pac_created DEFAULT SYSDATETIMEOFFSET(),
  updated_at DATETIMEOFFSET(3) NOT NULL CONSTRAINT DF_pac_updated DEFAULT SYSDATETIMEOFFSET(),
  hora_cita_cardiologia    TIME(0) NULL,
  hora_cita_anestesiologia TIME(0) NULL,
  telefono_contacto NVARCHAR(20) NULL,
  recetas_entregadas BIT NOT NULL CONSTRAINT DF_pac_recent DEFAULT 0,
  fecha_captacion DATE NULL,
  interno_medicina NVARCHAR(200) NULL,
  doctor NVARCHAR(200) NULL,
  fecha_fase2 DATETIMEOFFSET(3) NULL,
  fecha_fase3 DATETIMEOFFSET(3) NULL,
  fecha_fase4 DATETIMEOFFSET(3) NULL,
  fecha_fase5 DATETIMEOFFSET(3) NULL,
  edad INT NULL,
  sexo NVARCHAR(20) NULL,
  referencia_hospital NVARCHAR(200) NULL,
  cie10 NVARCHAR(20) NULL,
  procedimiento NVARCHAR(MAX) NULL,
  tipo_seguro NVARCHAR(50) NULL,
  tipo_anestesia NVARCHAR(50) NULL,
  nivel_cirugia NVARCHAR(30) NULL,
  cie10_secundario NVARCHAR(20) NULL,
  diagnostico_secundario NVARCHAR(MAX) NULL,
  cie10_tercero NVARCHAR(20) NULL,
  diagnostico_tercero NVARCHAR(MAX) NULL,
  codigo_procedimiento NVARCHAR(50) NULL,
  fecha_primera_evaluacion DATE NULL,
  aplica_imagenes NVARCHAR(3) NULL,
  fecha_imagenes DATE NULL,
  fecha_evaluacion_preoperatoria DATE NULL,
  orden_intervencion NVARCHAR(50) NULL,
  motivo_espera NVARCHAR(MAX) NULL,
  detalle_motivo_espera NVARCHAR(MAX) NULL,
  tipo_examen3 NVARCHAR(MAX) NULL,
  fecha_examen3 DATE NULL,
  id_registro INT NULL,
  establecimiento_destino NVARCHAR(MAX) NULL,
  codigo_destino NVARCHAR(20) NULL,
  establecimiento_origen NVARCHAR(MAX) NULL,
  codigo_origen NVARCHAR(20) NULL,
  fecha_examen1 DATE NULL,
  fecha_examen2 DATE NULL,
  detalle_suspension NVARCHAR(MAX) NULL,
  lugar_cirugia NVARCHAR(MAX) NULL,
  observacion NVARCHAR(MAX) NULL,
  resultado_preop NVARCHAR(MAX) NULL,
  tipo_cierre NVARCHAR(MAX) NULL,
  motivo_cierre NVARCHAR(MAX) NULL,
  fecha_cierre DATE NULL,
  fecha_suspension DATE NULL,
  fecha_real_operacion DATE NULL,
  provincia_origen NVARCHAR(MAX) NULL,
  distrito_origen NVARCHAR(MAX) NULL,
  red_destino NVARCHAR(MAX) NULL,
  especialidad NVARCHAR(MAX) NULL,
  origen NVARCHAR(MAX) NULL,
  fur DATE NULL,
  eco_fecha DATE NULL,
  eco_semanas SMALLINT NULL,
  eco_dias SMALLINT NULL,
  tipo_receta NVARCHAR(40) NULL,
  receta_generada_at DATETIMEOFFSET(3) NULL,
  receta_faltantes NVARCHAR(MAX) NULL,           -- JSON
  receta_faltantes_at DATETIMEOFFSET(3) NULL,
  fecha_riesgos DATETIMEOFFSET(3) NULL,
  -- En Postgres el valor por defecto era el servicio del usuario conectado.
  -- Aquí el backend debe enviar siempre el servicio del usuario.
  servicio NVARCHAR(50) NOT NULL CONSTRAINT DF_pac_servicio DEFAULT 'ginecologia',
  laboratorio_na BIT NOT NULL CONSTRAINT DF_pac_labna DEFAULT 0,
  ekg_na         BIT NOT NULL CONSTRAINT DF_pac_ekgna DEFAULT 0,
  riesgo_qx_na   BIT NOT NULL CONSTRAINT DF_pac_rqxna DEFAULT 0,

  CONSTRAINT pacientes_pkey PRIMARY KEY (id),
  CONSTRAINT pacientes_dni_servicio_key UNIQUE (dni, servicio),
  CONSTRAINT fk_tipo_receta FOREIGN KEY (tipo_receta) REFERENCES dbo.recetas_plantillas(clave) ON UPDATE CASCADE,
  CONSTRAINT pacientes_servicio_fkey FOREIGN KEY (servicio) REFERENCES dbo.servicios(clave) ON UPDATE CASCADE,
  CONSTRAINT chk_estado CHECK (estado IN ('en_tramite','apta_para_sala','programada','hospitalizada','operada','suspendida','referida')),
  CONSTRAINT chk_turno  CHECK (turno IS NULL OR turno IN ('manana','tarde')),
  CONSTRAINT chk_eco_dias_validos    CHECK (eco_dias    IS NULL OR (eco_dias    BETWEEN 0 AND 6)),
  CONSTRAINT chk_eco_semanas_validas CHECK (eco_semanas IS NULL OR (eco_semanas BETWEEN 0 AND 45)),
  CONSTRAINT chk_hospitalizada_requiere_cama CHECK (estado <> 'hospitalizada' OR cama_hospitalizacion IS NOT NULL),
  CONSTRAINT chk_programada_requiere_fecha_turno CHECK (estado <> 'programada' OR (fecha_cirugia IS NOT NULL AND turno IS NOT NULL)),
  CONSTRAINT chk_referida_tiene_motivo CHECK (estado <> 'referida' OR motivo_cierre IS NOT NULL OR referencia_hospital IS NOT NULL),
  CONSTRAINT chk_suspendida_tiene_motivo CHECK (estado <> 'suspendida' OR motivo_suspension IS NOT NULL),
  CONSTRAINT chk_receta_faltantes_json CHECK (receta_faltantes IS NULL OR ISJSON(receta_faltantes) = 1)
);
GO

CREATE TABLE dbo.historial_estados (
  id              UNIQUEIDENTIFIER NOT NULL CONSTRAINT DF_he_id DEFAULT NEWID(),
  paciente_id     UNIQUEIDENTIFIER NOT NULL,
  estado_anterior NVARCHAR(20) NULL,
  estado_nuevo    NVARCHAR(20) NOT NULL,
  motivo          NVARCHAR(MAX) NULL,
  created_by      UNIQUEIDENTIFIER NULL,
  created_at      DATETIMEOFFSET(3) NOT NULL CONSTRAINT DF_he_created DEFAULT SYSDATETIMEOFFSET(),
  CONSTRAINT historial_estados_pkey PRIMARY KEY (id),
  CONSTRAINT historial_estados_paciente_id_fkey FOREIGN KEY (paciente_id) REFERENCES dbo.pacientes(id) ON DELETE CASCADE,
  CONSTRAINT chk_he_estado_ant CHECK (estado_anterior IS NULL OR estado_anterior IN ('en_tramite','apta_para_sala','programada','hospitalizada','operada','suspendida','referida')),
  CONSTRAINT chk_he_estado_nue CHECK (estado_nuevo IN ('en_tramite','apta_para_sala','programada','hospitalizada','operada','suspendida','referida'))
);
GO

CREATE TABLE dbo.impresiones (
  id            UNIQUEIDENTIFIER NOT NULL CONSTRAINT DF_imp_id DEFAULT NEWID(),
  paciente_id   UNIQUEIDENTIFIER NOT NULL,
  variante      NVARCHAR(10)  NOT NULL CONSTRAINT DF_imp_var DEFAULT '',
  objeto        NVARCHAR(MAX) NOT NULL,   -- ruta del PDF en el almacenamiento de archivos
  nombre_archivo NVARCHAR(MAX) NULL,
  etiqueta      NVARCHAR(MAX) NULL,
  copias        SMALLINT NOT NULL CONSTRAINT DF_imp_copias DEFAULT 1,
  estado        NVARCHAR(20) NOT NULL CONSTRAINT DF_imp_estado DEFAULT 'pendiente',
  detalle_error NVARCHAR(MAX) NULL,
  impresora     NVARCHAR(200) NULL,
  solicitado_por UNIQUEIDENTIFIER NULL,
  solicitado_at DATETIMEOFFSET(3) NOT NULL CONSTRAINT DF_imp_sol DEFAULT SYSDATETIMEOFFSET(),
  tomado_at     DATETIMEOFFSET(3) NULL,
  impresa_at    DATETIMEOFFSET(3) NULL,
  CONSTRAINT impresiones_pkey PRIMARY KEY (id),
  CONSTRAINT impresiones_paciente_id_fkey FOREIGN KEY (paciente_id) REFERENCES dbo.pacientes(id) ON DELETE CASCADE,
  CONSTRAINT impresiones_copias_check   CHECK (copias BETWEEN 1 AND 5),
  CONSTRAINT impresiones_estado_check   CHECK (estado IN ('pendiente','imprimiendo','impresa','error')),
  CONSTRAINT impresiones_variante_check CHECK (variante IN ('','-2'))
);
GO

/* ----------------------------------------------------------------------
   ÍNDICES
   ---------------------------------------------------------------------- */
CREATE INDEX idx_historial_paciente   ON dbo.historial_estados (paciente_id, created_at DESC);
CREATE INDEX idx_impresiones_cola     ON dbo.impresiones (solicitado_at) WHERE estado IN ('pendiente','imprimiendo');
CREATE INDEX idx_impresiones_paciente ON dbo.impresiones (paciente_id, solicitado_at DESC);
CREATE INDEX idx_pacientes_estado         ON dbo.pacientes (estado);
CREATE INDEX idx_pacientes_fecha_cirugia  ON dbo.pacientes (fecha_cirugia);
CREATE INDEX idx_pacientes_servicio       ON dbo.pacientes (servicio);
CREATE INDEX idx_pacientes_turno          ON dbo.pacientes (turno);
CREATE INDEX recetas_plantillas_historial_clave_at ON dbo.recetas_plantillas_historial (clave, at DESC);
CREATE INDEX idx_workers_folder ON dbo.workers (folder_id);
GO

/* ----------------------------------------------------------------------
   FUNCIONES DE PERMISOS
   En Postgres leían auth.uid() (el usuario de la sesión). Aquí reciben el id
   del usuario como parámetro: el backend lo conoce por su login.
   ---------------------------------------------------------------------- */

-- ¿El usuario es administrador?
CREATE FUNCTION dbo.fn_is_admin(@usuario UNIQUEIDENTIFIER) RETURNS BIT AS
BEGIN
  RETURN COALESCE((SELECT is_admin FROM dbo.workers WHERE id = @usuario), 0);
END;
GO

-- Servicio del usuario (NULL si no está aprobado)
CREATE FUNCTION dbo.fn_mi_servicio(@usuario UNIQUEIDENTIFIER) RETURNS NVARCHAR(50) AS
BEGIN
  RETURN (SELECT servicio FROM dbo.workers WHERE id = @usuario AND aprobado = 1);
END;
GO

-- ¿Es jefe de informática (solo lectura de todos los servicios)?
CREATE FUNCTION dbo.fn_es_jefe_info(@usuario UNIQUEIDENTIFIER) RETURNS BIT AS
BEGIN
  RETURN COALESCE((SELECT CASE WHEN rol = 'jefe_info' THEN 1 ELSE 0 END
                   FROM dbo.workers WHERE id = @usuario AND aprobado = 1), 0);
END;
GO

-- ¿Tiene la cuenta aprobada (o es admin)?
CREATE FUNCTION dbo.fn_estoy_aprobado(@usuario UNIQUEIDENTIFIER) RETURNS BIT AS
BEGIN
  RETURN COALESCE((SELECT CASE WHEN aprobado = 1 OR is_admin = 1 THEN 1 ELSE 0 END
                   FROM dbo.workers WHERE id = @usuario), 0);
END;
GO

-- ¿Puede VER datos de ese servicio?
CREATE FUNCTION dbo.fn_puede_ver_servicio(@usuario UNIQUEIDENTIFIER, @servicio NVARCHAR(50)) RETURNS BIT AS
BEGIN
  RETURN CASE WHEN dbo.fn_is_admin(@usuario) = 1
                OR dbo.fn_es_jefe_info(@usuario) = 1
                OR @servicio = dbo.fn_mi_servicio(@usuario) THEN 1 ELSE 0 END;
END;
GO

-- ¿Puede EDITAR datos de ese servicio? (el jefe de informática no edita)
CREATE FUNCTION dbo.fn_puede_editar_servicio(@usuario UNIQUEIDENTIFIER, @servicio NVARCHAR(50)) RETURNS BIT AS
BEGIN
  RETURN CASE WHEN dbo.fn_is_admin(@usuario) = 1
                OR (@servicio = dbo.fn_mi_servicio(@usuario) AND dbo.fn_es_jefe_info(@usuario) = 0) THEN 1 ELSE 0 END;
END;
GO

/* ----------------------------------------------------------------------
   PROCEDIMIENTOS DE ADMINISTRACIÓN (equivalen a las funciones RPC admin_*)
   @actor = id del usuario que ejecuta la acción (el backend lo pasa).
   ---------------------------------------------------------------------- */

CREATE PROCEDURE dbo.sp_admin_aprobar_worker @actor UNIQUEIDENTIFIER, @id UNIQUEIDENTIFIER, @aprobado BIT AS
BEGIN
  SET NOCOUNT ON;
  IF dbo.fn_is_admin(@actor) = 0 THROW 50001, 'Solo un administrador puede aprobar cuentas', 1;
  IF @id = @actor AND @aprobado = 0 THROW 50002, 'No puedes quitarte la aprobación a ti mismo', 1;
  UPDATE dbo.workers SET aprobado = @aprobado WHERE id = @id;
  IF @@ROWCOUNT = 0 THROW 50003, 'No existe esa cuenta', 1;
END;
GO

CREATE PROCEDURE dbo.sp_admin_set_rol @actor UNIQUEIDENTIFIER, @id UNIQUEIDENTIFIER, @rol NVARCHAR(20) AS
BEGIN
  SET NOCOUNT ON;
  IF dbo.fn_is_admin(@actor) = 0 THROW 50001, 'Solo un administrador puede cambiar roles', 1;
  IF @rol NOT IN ('medico','jefe_info') THROW 50004, 'Rol desconocido', 1;
  UPDATE dbo.workers SET rol = @rol WHERE id = @id;
  IF @@ROWCOUNT = 0 THROW 50003, 'No existe esa cuenta', 1;
END;
GO

-- Borra la fila del trabajador. La cuenta de login (si existe en otro sistema)
-- la debe borrar el backend aparte: en Supabase se borraba aquí auth.users.
CREATE PROCEDURE dbo.sp_admin_delete_worker @actor UNIQUEIDENTIFIER, @folder_id NVARCHAR(200) AS
BEGIN
  SET NOCOUNT ON;
  IF dbo.fn_is_admin(@actor) = 0 THROW 50001, 'No autorizado', 1;
  DELETE FROM dbo.workers WHERE folder_id = @folder_id;
  IF @@ROWCOUNT = 0 THROW 50003, 'Trabajador no encontrado', 1;
END;
GO

-- Valida el código de un servicio. OJO: sin límite de intentos (en Supabase lo
-- tenía, sql/039). El backend DEBE limitar intentos por usuario/IP.
CREATE FUNCTION dbo.fn_check_service_code(@servicio NVARCHAR(50), @code NVARCHAR(200)) RETURNS BIT AS
BEGIN
  RETURN CASE WHEN EXISTS (SELECT 1 FROM dbo.service_codes WHERE servicio = @servicio AND code = @code)
              THEN 1 ELSE 0 END;
END;
GO

/* ----------------------------------------------------------------------
   DISPARADORES
   El backend debe ejecutar  EXEC sp_set_session_context 'usuario_id', @id;
   al abrir la conexión, para que los disparadores sepan quién hace el cambio
   (reemplaza a auth.uid() de Supabase).
   ---------------------------------------------------------------------- */

-- pacientes.updated_at se actualiza solo en cada modificación
CREATE TRIGGER dbo.trg_pacientes_updated_at ON dbo.pacientes AFTER UPDATE AS
BEGIN
  SET NOCOUNT ON;
  UPDATE p SET updated_at = SYSDATETIMEOFFSET()
  FROM dbo.pacientes p JOIN inserted i ON i.id = p.id;
END;
GO

-- Plantillas de receta: sella versión/fechas/autor y deja rastro en el historial.
-- (Une los dos disparadores de Postgres: _sellar y _historial_anotar.)
-- Simplificación: el JSON de antes/después incluye solo las columnas de contenido.
CREATE TRIGGER dbo.trg_recetas_plantillas ON dbo.recetas_plantillas AFTER INSERT, UPDATE AS
BEGIN
  SET NOCOUNT ON;
  DECLARE @usuario UNIQUEIDENTIFIER = TRY_CAST(SESSION_CONTEXT(N'usuario_id') AS UNIQUEIDENTIFIER);
  DECLARE @nombre NVARCHAR(200) = (SELECT name FROM dbo.workers WHERE id = @usuario);
  DECLARE @es_update BIT = CASE WHEN EXISTS (SELECT 1 FROM deleted) THEN 1 ELSE 0 END;

  IF @es_update = 1 AND UPDATE(clave)
    THROW 50010, 'La clave de una receta no se puede cambiar', 1;

  -- Historial (antes de sellar, para comparar contenido)
  INSERT INTO dbo.recetas_plantillas_historial (clave, accion, version, antes, despues, por, por_nombre)
  SELECT i.clave,
         CASE WHEN d.clave IS NULL THEN 'crear'
              WHEN d.activa = 1 AND i.activa = 0 THEN 'archivar'
              WHEN d.activa = 0 AND i.activa = 1 THEN 'reactivar'
              ELSE 'editar' END,
         COALESCE(d.version, 0) + 1,
         CASE WHEN d.clave IS NOT NULL THEN
           (SELECT d.clave,d.titulo,d.nombre_largo,d.insumos,d.anestesia,d.es_parto,d.activa,d.orden,d.servicio FOR JSON PATH, WITHOUT_ARRAY_WRAPPER) END,
         (SELECT i.clave,i.titulo,i.nombre_largo,i.insumos,i.anestesia,i.es_parto,i.activa,i.orden,i.servicio FOR JSON PATH, WITHOUT_ARRAY_WRAPPER),
         @usuario,
         COALESCE(@nombre, CASE WHEN @usuario IS NULL THEN 'Carga inicial / SQL' END)
  FROM inserted i LEFT JOIN deleted d ON d.clave = i.clave
  WHERE d.clave IS NULL   -- alta
     OR (SELECT i.titulo,i.nombre_largo,i.insumos,i.anestesia,i.es_parto,i.activa,i.orden,i.servicio FOR JSON PATH)
     <> (SELECT d.titulo,d.nombre_largo,d.insumos,d.anestesia,d.es_parto,d.activa,d.orden,d.servicio FOR JSON PATH);

  -- Sellado: versión, fechas y autor
  UPDATE r SET
    version    = CASE WHEN d.clave IS NULL THEN 1 ELSE d.version + 1 END,
    created_at = COALESCE(d.created_at, SYSDATETIMEOFFSET()),
    updated_at = SYSDATETIMEOFFSET(),
    updated_by = @usuario
  FROM dbo.recetas_plantillas r
  JOIN inserted i ON i.clave = r.clave
  LEFT JOIN deleted d ON d.clave = r.clave;
END;
GO

/* ----------------------------------------------------------------------
   DATOS INICIALES MÍNIMOS (servicios). Ajustar a la UTES.
   Las plantillas de recetas están en RECETAS/historico/ (JSON) y en sql/025,
   sql/027, sql/030 y sql/038 (formato Postgres).
   ---------------------------------------------------------------------- */
-- INSERT INTO dbo.servicios (clave, nombre, especialidad_geresa, activo, orden) VALUES
--   ('ginecologia',     'Ginecología y Obstetricia', 'GINECOLOGIA',     1, 1),
--   ('cirugia_general', 'Cirugía General',           'CIRUGIA GENERAL', 1, 2);
-- (Valores tomados de sql/031 y sql/035; cirugía general se encendió en 035.)
GO
