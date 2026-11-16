# Operaciones que la app hace contra la base

Esto es lo que el backend de la UTES debe ofrecer. Cada fila indica dónde se usa hoy
(`archivo:línea`, versión del 2026-11-16). Las consultas usan la sintaxis de
`supabase-js`: `.eq()` = igual, `.in()` = está en, `.order()`, `.limit()`, `.single()` = una fila.

Todas las operaciones, salvo donde se indique, requieren un usuario con sesión.
Las reglas de permiso están en `REGLAS-DE-SEGURIDAD.md`.

## 1. Login (reemplaza `sb.auth.*`)

| Operación | Dónde | Qué hace |
|---|---|---|
| `signUp` (correo + contraseña) | index.html:2803, 2996 | Crea la cuenta. El correo es sintético: `<folder_id>.<servicio>@wichanzao.local` |
| `signInWithPassword` | index.html:2817, 2906, 3001, 3016 · pc.html:3770 · agente (PowerShell) | Inicia sesión y devuelve un token |
| `getSession` / `getUser` | index.html:1919, 2130, 2273, 3441, 3462, 7206, 7228, 7342, 10710 · pc.html:3737, 3747 | ¿Quién soy? ¿sigue vigente la sesión? |
| `onAuthStateChange` | index.html:1814 · pc.html:3820 | Avisa cuando la sesión cambia |
| `setSession` | index.html:1894 | Restaura la sesión desde la copia local (iOS) |
| `signOut` | index.html:3500 · pc.html:3779 | Cierra la sesión |

## 2. Tabla `workers`

| Operación | Dónde |
|---|---|
| Leer mi fila por `email` o `folder_id` | index.html:2166, 2167, 2912 |
| Leer `aprobado, is_admin, rol` por `id` | index.html:2275 |
| Contar cuentas sin aprobar (solo admin) | index.html:2322 |
| ¿Existe ese `folder_id`? / servicio de un `folder_id` (**sin sesión**, en el registro) | index.html:2793, 2893 · agente-impresion.ps1:93 |
| Leer `is_admin` por `id` | index.html:3443, 3467 · pc.html:3739 |
| Listar todos, ordenados por servicio (admin) | index.html:3684 |
| Leer `id, name` de todos (para mostrar autores) | index.html:7494 |
| `admin_aprobar_worker(id, aprobado)` | index.html:2329 |
| `admin_set_rol(id, rol)` | index.html:7417 |
| `admin_delete_worker(folder_id)` | index.html:3903 |

## 3. Tabla `pacientes` (la principal)

| Operación | Dónde |
|---|---|
| Listar de varios servicios `.in('servicio', …)` | index.html:7289 |
| Listar de un servicio, más recientes primero, máx. 500 | index.html:7468 |
| Leer uno por `id` | index.html:7541, 9516 |
| Crear (`insert`) y devolver la fila | index.html:9479 |
| Modificar por `id` (varias pantallas) | index.html:7212, 11243, 11278, 11523 |
| Borrar por `id` | index.html:11673 |
| ¿Existe ese `id_registro` en el servicio? / mayor `id_registro` | index.html:9032, 9041 |
| Consulta del panel de PC (lista de pacientes) | pc.html:3014 |

## 4. Otras tablas

| Tabla | Operación | Dónde |
|---|---|---|
| `servicios` | Listar activos ordenados (**sin sesión**) | index.html:2682 |
| `historial_estados` | Insertar un cambio de estado | index.html:11528 |
| `recetas_plantillas` | Listar; crear; modificar; archivar/reactivar (admin) | index.html:6932, 10239, 10139, 10270 · pc.html:2960 |
| `recetas_plantillas_historial` | Leer historial de una plantilla (admin) | index.html:10396 |
| `impresiones` | Listar la cola; encolar; cancelar una `pendiente` | index.html:10626, 10712, 10744 |
| `check_service_code(servicio, código)` | Validar código (con límite de intentos) | pc.html:1557 |

## 5. Archivos (reemplaza `sb.storage.from('documentos')`)
Operaciones: **listar** una carpeta, **subir** (con reemplazo), **descargar**, **borrar**,
y **obtener URL** de un archivo.

| Dónde |
|---|
| index.html:1930, 1943 (listar) · 1955, 1963, 3855, 9729 (borrar) · 1970, 9549, 10551 (URL de descarga) · 3086, 5751 (subir) · 3789, 3841 (listar carpetas) |
| pc.html:1113 (listar) · 1143 (leer/subir) · 1180 (borrar) · 2852 (descargar) · 3504, 3598 (subir) |

Estructura de rutas y nombres de las carpetas: ver `tools/respaldo-bd.mjs` (espejo del bucket).

## 6. Agente de impresión (`tools/impresora/agente-impresion.ps1`)
Usa la API de Supabase directamente, no la app:
1. Buscar el `servicio` de un trabajador por `folder_id` (línea 93).
2. Iniciar sesión con la cuenta del trabajador.
3. Leer las `impresiones` en estado `pendiente` (más antiguas primero, máx. 5) (345).
4. «Tomar» una (pasar a `imprimiendo` solo si sigue `pendiente`, para que no la tomen dos) (245).
5. Bajar el PDF desde el almacenamiento (253).
6. Marcar `impresa` o `error` con detalle (185).
7. Devolver a `pendiente` las que quedaron `imprimiendo` demasiado tiempo (285).

## 7. Apps Script GERESA (`google/apps-script-sync.gs`)
Lee y escribe `pacientes` con la clave de servicio (salta las reglas de permisos). En su
backend debe usar una credencial propia con acceso solo a lo necesario.

## Recomendación de diseño
Un backend REST con un endpoint por grupo (`/pacientes`, `/workers`, `/recetas`,
`/impresiones`, `/archivos`, `/auth`) que:
- reciba el token, identifique al usuario y aplique `REGLAS-DE-SEGURIDAD.md`;
- fije `SESSION_CONTEXT('usuario_id')` en la conexión a SQL Server;
- devuelva JSON con los mismos nombres de columna que el esquema, para minimizar
  los cambios en la app.
