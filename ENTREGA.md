# Guía de entrega y despliegue — Wichanzao

Para el equipo de TI que recibe el sistema. Esta guía permite levantarlo **desde
cero con cuentas propias** de la institución. No hay un backend propio: la app
habla directo con Supabase (ver `ENDPOINTS.md`).

## 0. Qué incluye la entrega

| Entregable | Contenido |
|---|---|
| Código fuente | Esta carpeta, sin historial de git (`git archive`) |
| Esquema de BD | `sql/esquema/esquema-actual.sql` (estructura completa, sin datos) y migraciones `sql/001` … `039` |
| Respaldo de datos | **Aparte**, por medio seguro y con acta de entrega (contiene DNI y datos clínicos). Lo genera `tools/respaldo-bd.mjs` |
| Cuentas | La institución crea las suyas (Supabase, GitHub, Google). Nada va a nombre del autor |

> **Si la institución usará SQL Server en vez de Supabase**, ver la carpeta
> `sqlserver/` (esquema T-SQL, diccionario, reglas de seguridad y operaciones de
> la app). Requiere construir un backend: las secciones 2 a 5 de esta guía
> describen el camino con Supabase.

## 1. Cuentas que la institución debe crear

1. **Supabase** (organización institucional) — base de datos, usuarios y archivos.
2. **GitHub** — para publicar la app con GitHub Pages (o cualquier hosting estático).
3. **Google** (cuenta institucional) — dueña de las hojas GERESA y del Apps Script.
4. La **PC del servicio** con impresora, para el agente de impresión.

Usar correos institucionales y, como mínimo, dos administradores por cuenta.

## 2. Base de datos (Supabase)

Hay dos caminos. **Elegir uno:**

### A. Transferencia del proyecto actual (conserva todo, sin cambiar código)
1. La institución crea su organización en Supabase.
2. El autor transfiere el proyecto: *Project Settings → General → Transfer project*.
3. Quedan intactos datos, usuarios, políticas y la URL (`SB_URL`/`SB_KEY` no cambian).
4. **Después de transferir** el autor rota contraseña de BD y claves (sección 7).

### B. Proyecto nuevo (vacío o restaurado)
1. Crear proyecto en Supabase.
2. SQL Editor: ejecutar `sql/esquema/esquema-actual.sql` **o** las migraciones
   `sql/001` … `039` en orden numérico (no ejecutar los `-REVERTIR`).
3. Authentication → Providers: activar Email. Revisar *Confirm email* según el
   flujo de registro deseado (`tools/check-auth-config.js` no se incluye; revisar a mano).
4. Storage: confirmar que existe el bucket `documentos` y aplicado `sql/037`
   (cierra listar/escribir sin sesión). El bucket sigue siendo público por enlace;
   ver `SEGURIDAD.md` punto 6.
5. Datos: restaurar el respaldo (ver sección 6) si se entrega con datos.
6. Cambiar la URL y la clave pública en `index.html`, `pc.html` y `agente.html`
   (buscar `SB_URL` y `SB_KEY`; la clave pública es la *publishable/anon* de **su** proyecto).

> **Importante:** parte de la seguridad (funciones `is_admin()` y políticas de
> administración) vive en el panel de Supabase y en el esquema. Tras restaurar,
> comprobar con el checklist de la sección 8.

### Primer administrador
Registrar una cuenta desde la app y, en el SQL Editor, marcarla como admin y
aprobada en la tabla `workers` (`is_admin = true`, aprobado). Desde ahí el admin
aprueba al resto desde la app.

## 3. Publicar la app

1. Subir esta carpeta a un repositorio de la institución.
2. Settings → Pages → rama `main`, carpeta raíz.
3. Abrir la URL en el celular e instalar como PWA.
4. En cada cambio de `index.html`/`pc.html`, subir `CACHE_NAME` en `sw.js`,
   o los usuarios seguirán viendo la versión anterior.

## 4. Hojas GERESA (Apps Script)

Ver `google/DESPLEGUE-geresa-oficial.md`. Resumen:
1. Con la cuenta Google institucional, crear/copiar las hojas de GERESA.
2. Crear el proyecto Apps Script con `google/apps-script-sync.gs`
   (o `node tools/publicar-apps-script.mjs` tras `clasp login`; ajustar `DEPLOY_ID`
   y `.clasp.json` al script nuevo).
3. Guardar la clave secreta de Supabase **como propiedad del script**
   (`guardarClaveSupabase`), nunca escrita en el código; verificar con `comprobarClave`.
4. Implementar como aplicación web y copiar la nueva URL `/exec` a la variable
   `QX_SHEET_URL` de `index.html` (y las equivalentes en `pc.html`).

## 5. Agente de impresión de recetas

Ver `tools/impresora/LEEME.md`. En la PC del servicio: descomprimir, copiar
`config.ejemplo.json` a `config.json` con la cuenta de un trabajador y ejecutar
`INSTALAR.bat`. Instala además la tarea vigilante que lo reinicia si se cae.
Debe apuntar al Supabase **de la institución** (si se hizo la opción B).

## 6. Respaldos

`node tools/respaldo-bd.mjs` (necesita Node 18+, `npm install` y un `.env` basado
en `.env.example`). Genera esquema, datos y espejo de archivos **fuera del
repositorio**. Programarlo cada noche con el Programador de tareas de Windows.
Los respaldos contienen datos personales: guardarlos cifrados y con acceso restringido.

## 7. Claves y secretos (hacer al recibir)

- Crear una *secret key* propia y una contraseña de BD propia; ponerlas en `.env`
  (nunca en git). Procedimiento detallado en `SEGURIDAD.md`.
- Las claves del autor se **revocan** tras la entrega.
- El `.env` y `tools/impresora/config.json` están en `.gitignore`: no subirlos.

## 8. Checklist de verificación

- [ ] La app abre, instala como PWA y funciona sin señal tras la primera carga.
- [ ] Registro de usuario → queda pendiente → el admin lo aprueba → entra.
- [ ] Un usuario de un servicio **no** ve pacientes de otro servicio.
- [ ] Crear paciente, programar cirugía, generar receta PDF.
- [ ] Sin sesión, la API devuelve 401/vacío (probar una tabla con la clave pública).
- [ ] El bucket `documentos` no permite **listar ni escribir** sin sesión (la lectura
      por enlace sigue abierta: ver `SEGURIDAD.md` punto 6, decisión pendiente).
- [ ] La fila aparece en la hoja GERESA tras sincronizar.
- [ ] El agente imprime una receta enviada desde el celular.
- [ ] El respaldo nocturno corre y se puede restaurar en un proyecto de prueba.

## 9. Pendientes y advertencias conocidas

- La hoja antigua de GERESA se lee publicada en la web sin contraseña
  (`geresa-hoja-antigua-publica`): decidir si se mantiene.
- No se debe subir al repositorio ninguna exportación de hojas ni respaldos.
- Licencia y permisos de uso: ver `LICENSE.md` y el acta de entrega.
