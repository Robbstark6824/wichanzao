# API del sistema (Supabase) — Wichanzao

No existe un backend propio. La app (navegador) usa `@supabase/supabase-js`
contra el proyecto Supabase, que expone la API automáticamente. Base:
`https://<PROYECTO>.supabase.co`

Las claves públicas (`SB_URL`, `SB_KEY`) están en `index.html` y `pc.html`.
La seguridad la dan las **políticas RLS** (`sql/` y `sql/esquema/esquema-actual.sql`);
la clave *secret/service_role* nunca va en el navegador.

## Tablas (REST: `/rest/v1/<tabla>`)

| Tabla | Para qué sirve |
|---|---|
| `pacientes` | Referencias, lista de espera, programación quirúrgica y campos GERESA (tabla principal) |
| `historial_estados` | Bitácora de cambios de estado de cada paciente |
| `workers` | Trabajadores: servicio, rol, aprobado, admin (vinculada a `auth.users`) |
| `servicios` | Servicios activos (ginecología, cirugía general, etc.) y sus permisos |
| `service_codes` | Códigos de acceso por servicio (no legibles desde la app) |
| `recetas_plantillas` | Plantillas editables de recetas por tipo de cirugía |
| `recetas_plantillas_historial` | Historial de cambios de las plantillas |
| `impresiones` | Cola de impresión remota de recetas (la consume el agente) |

## Funciones RPC (`/rest/v1/rpc/<función>`)

| Función | Quién la usa | Qué hace |
|---|---|---|
| `admin_aprobar_worker(p_id, p_aprobado)` | admin | Aprueba o bloquea una cuenta |
| `admin_set_rol(p_id, p_rol)` | admin | Cambia el rol de un trabajador |
| `admin_delete_worker(p_folder_id)` | admin | Borra la fila del trabajador y su cuenta Auth |
| `check_service_code(p_servicio, p_code)` | usuario con sesión | Valida el código de un servicio (con límite de intentos, `sql/039`) |

Funciones internas usadas por las políticas RLS: `is_admin`, `es_jefe_info`,
`estoy_aprobado`, `mi_servicio`, `puede_ver_servicio`, `puede_editar_servicio`.
Disparadores: `set_updated_at`, `recetas_plantillas_sellar`,
`recetas_plantillas_historial_anotar`.

## Auth (`/auth/v1/…`)
Correo y contraseña de Supabase Auth. Registro → cuenta pendiente → aprobación
por un admin (`sql/033`). La sesión se respalda en el dispositivo para iOS
(ver README, "Sesión en iOS").

## Storage (`/storage/v1/…`)
Bucket `documentos`: fotos/PDF escaneados, recetas generadas, instalador del
agente. Usuarios con sesión pueden leer/subir/borrar; sin sesión solo se
descarga por enlace directo.

## Fuera de Supabase

| Pieza | Interfaz |
|---|---|
| Apps Script "Sync GERESA" (`google/apps-script-sync.gs`) | Web app (`/exec`) que lee y escribe las hojas GERESA; usa la clave secret de Supabase guardada como propiedad del script |
| Agente de impresión (`tools/impresora/`) | Inicia sesión como un trabajador, consulta `impresiones` y baja el PDF de Storage |

## Regenerar este inventario
`node tools/exportar-esquema.mjs` exporta de nuevo el esquema vivo (tablas,
políticas, funciones, permisos) sin datos.
