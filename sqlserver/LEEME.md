# Wichanzao sobre SQL Server — guía para la UTES

El sistema original corre sobre **Supabase (PostgreSQL)**. La app (HTML/JS en el
navegador) habla **directo** con Supabase: no hay un backend propio. Para usar
**SQL Server** hay que construir ese backend. Esta carpeta es el punto de partida.

## Contenido

| Archivo | Para qué |
|---|---|
| `01-esquema.sql` | Tablas, restricciones, índices, funciones de permisos, procedimientos y disparadores en T-SQL. **No probado en SQL Server real**: ejecutar primero en pruebas |
| `DICCIONARIO-DE-DATOS.md` | Qué significa cada tabla y columna, valores válidos |
| `REGLAS-DE-SEGURIDAD.md` | Quién puede ver y modificar qué (hoy son políticas RLS de Postgres) |
| `OPERACIONES-DE-LA-APP.md` | Las operaciones que la app hace contra la base, con archivo y línea |

## Qué se traslada tal cual
Las 8 tablas, sus llaves, restricciones e índices, y los datos.

## Qué tiene que construir la UTES
1. **API / backend** (ASP.NET, Node u otro) que reemplace la API automática de
   Supabase. Debe ofrecer las operaciones de `OPERACIONES-DE-LA-APP.md`.
2. **Login y sesiones.** Supabase Auth hace registro, inicio de sesión (correo y
   contraseña, y Google), recuperación y tokens. Hay que sustituirlo por el login
   de la UTES (o uno propio). `workers.id` es el id del usuario.
3. **Seguridad por servicio.** Aplicar `REGLAS-DE-SEGURIDAD.md` **en el backend**
   (o con Row-Level Security de SQL Server). Sin esto, cualquier usuario vería
   pacientes de otros servicios.
4. **Almacenamiento de archivos.** Los documentos escaneados, las recetas en PDF
   y el instalador del agente están en Supabase Storage (bucket `documentos`).
   Necesitan un servidor de archivos con las mismas rutas.
5. **Adaptar la app.** `index.html`, `pc.html` y `agente.html` usan
   `supabase-js` (`sb.from(...)`, `sb.rpc(...)`, `sb.storage...`, `sb.auth...`).
   Hay que reemplazar esas ~70 llamadas por llamadas a su API. Una forma
   cómoda: escribir un pequeño adaptador JS con la misma interfaz de `sb` que
   por detrás llame a su backend, y así casi no se toca el resto del código.
6. **Agente de impresión** (`tools/impresora/agente-impresion.ps1`): hoy consulta
   la tabla `impresiones` por la API de Supabase y baja el PDF de Storage. Hay que
   apuntarlo a su backend (3–4 llamadas, ver `OPERACIONES-DE-LA-APP.md`).
7. **Apps Script de GERESA** (`google/`): usa la clave de Supabase para leer y
   escribir las tablas. También habría que apuntarlo a su backend.

## Pasar los datos
- `tools/respaldo-bd.mjs` exporta cada tabla como JSON (`datos/public.<tabla>.json`).
  Importar con `OPENJSON` o con un script. Los `jsonb` pasan como texto JSON;
  fechas con zona horaria entran directo a `DATETIMEOFFSET`.
- Las **cuentas** (`auth.users`) también se exportan; las contraseñas están como
  hash bcrypt. Si su login soporta bcrypt, se pueden conservar; si no, cada
  persona deberá restablecer su contraseña.
- Cargar en este orden: `servicios`, `recetas_plantillas`, `workers`, `pacientes`,
  `historial_estados`, `impresiones`, `recetas_plantillas_historial`, `service_codes`.
- Cargar los datos con los disparadores desactivados
  (`DISABLE TRIGGER ALL ON ...`) para no alterar `updated_at`, `version` ni el historial.
- Los respaldos contienen datos personales de pacientes: no pasarlos por
  WhatsApp ni correo; usar un medio seguro y acta de entrega.

## Diferencias que conviene saber
- `check_service_code` en Supabase limita intentos; aquí el backend debe hacerlo.
- Los códigos de servicio (`service_codes.code`) están en texto plano: en SQL Server
  conviene guardarlos con hash.
- El valor por defecto de `pacientes.servicio` era el servicio del usuario; ahora
  el backend debe enviarlo siempre.
- Los disparadores usan `SESSION_CONTEXT('usuario_id')`: el backend lo fija con
  `EXEC sp_set_session_context 'usuario_id', @id;` al abrir cada conexión.
