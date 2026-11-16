# Reglas de seguridad — quién puede hacer qué

Hoy las aplica PostgreSQL con políticas RLS (`sql/esquema/esquema-actual.sql`,
sección POLÍTICAS). Con SQL Server, el **backend debe imponerlas** en cada
petición, usando el usuario autenticado. Las funciones `dbo.fn_*` de
`01-esquema.sql` ya implementan los chequeos base.

## Roles y estados de un usuario (tabla `workers`)

| Campo | Significado |
|---|---|
| `aprobado` | Un administrador debe aprobar la cuenta. Sin aprobar, el usuario no ve datos de pacientes |
| `is_admin` | Administrador: ve y edita todos los servicios, gestiona cuentas y plantillas de receta |
| `rol` | `medico` (normal) o `jefe_info` (jefe de informática: **ve todos los servicios, no edita pacientes**) |
| `servicio` | Servicio al que pertenece (`ginecologia`, `cirugia_general`, …) |

## Reglas por tabla

### `pacientes`
- **Ver**: admin, jefe_info, o usuario aprobado del **mismo servicio** que el paciente.
- **Crear / modificar / borrar**: admin, o usuario aprobado del mismo servicio que
  **no** sea jefe_info. Al modificar, el servicio del paciente no puede pasar a uno
  que el usuario no pueda editar.
- Un paciente es único por (`dni`, `servicio`).

### `historial_estados`
- **Ver**: quien pueda ver al paciente (en el original: cualquier usuario con sesión
  que vea el paciente).
- **Crear**: quien pueda editar el servicio del paciente. Nadie edita ni borra filas
  (solo se borran en cascada al borrar al paciente).

### `impresiones` (cola de impresión)
- **Ver, crear, actualizar**: cualquier usuario aprobado (o admin). Lo usa también el
  agente de impresión, que entra como un usuario aprobado.
- **Borrar**: solo filas en estado `pendiente`.

### `recetas_plantillas`
- **Ver**: quien pueda ver ese servicio.
- **Crear / modificar** (incluye archivar): **solo admin**. No hay borrado.
- La `clave` no se puede cambiar una vez creada.

### `recetas_plantillas_historial`
- **Ver**: solo admin. Lo escribe el disparador, nadie directamente.

### `servicios`
- **Ver**: público, incluso antes de iniciar sesión (la pantalla de registro lo necesita).
- Nadie lo modifica desde la app; se administra por SQL.

### `service_codes`
- Nadie la lee desde la app. Solo se usa para **validar** un código: `fn_check_service_code`.
- Recomendado: guardar el código con hash y limitar intentos (p. ej. 5 por 15 min por usuario/IP).

### `workers`
- **Ver**: cada uno su propia fila; el admin todas. Además, la pantalla de registro
  y de inicio muestra datos mínimos de todos (`id`, `name`, `folder_id`, `servicio`,
  `area`) incluso sin sesión — **decisión a revisar**: se recomienda no exponer la
  lista sin sesión.
- **Crear**: solo la propia fila (el id debe ser el del usuario autenticado).
- **Modificar**: solo la propia fila y **solo** `area, email, folder_id, google,
  last_active, name, picture`. **Nunca** `is_admin`, `rol`, `aprobado` ni `servicio`
  (los cambia solo un administrador con los procedimientos `sp_admin_*`).
- **Borrar**: solo admin.

## Operaciones solo para administradores
`sp_admin_aprobar_worker` · `sp_admin_set_rol` · `sp_admin_delete_worker`.
Un admin no puede quitarse a sí mismo la aprobación.

## Archivos (bucket `documentos`)
- Con sesión: leer, subir, reemplazar y borrar.
- Sin sesión: **no** listar ni escribir (decisión de `sql/037`).
- Hoy la lectura por enlace directo es pública (ver `SEGURIDAD.md`, punto 6).
  En la UTES conviene exigir sesión o enlaces firmados de corta duración, dado que
  los archivos incluyen documentos de pacientes.

## Lo mínimo que no debe faltar
1. Autenticar **cada** petición; nunca confiar en el servicio que envía el navegador.
2. Aplicar la regla de servicio en el servidor (ver / editar).
3. Impedir que un usuario se haga admin, cambie su rol o su servicio.
4. Registrar quién hizo cada cambio (`created_by`, historial).
5. Cifrar las conexiones (HTTPS) y las copias de seguridad.
