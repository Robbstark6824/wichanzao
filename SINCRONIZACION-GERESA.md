# Sincronización App ⇄ Hojas GERESA (Google Sheets)

Este documento explica cómo lo que se escribe en la app aparece en la hoja de cálculo
de GERESA, y cómo lo que se escribe a mano en esa hoja vuelve a la app.

> Aunque en el hospital se le dice «el Excel», son **hojas de Google Sheets**. Todo el
> mecanismo está en un solo archivo: `google/apps-script-sync.gs`.

---

## 1. Idea general

La app **no escribe directamente en la hoja**. Hay un intermediario: un
**Google Apps Script** publicado como *Web App* (una URL que termina en `/exec`).

```
   Celular / PC                Google Apps Script                Google Sheets
  ┌──────────────┐  POST JSON  ┌──────────────────────┐ escribe ┌──────────────────┐
  │  index.html  │ ──────────▶ │ doPost()  (/exec)    │ ──────▶ │ Hoja antigua     │
  │  pc.html     │             │                      │         │ (47 columnas)    │
  └──────┬───────┘             │ sincronizarTodo()    │ ◀────── │ Hoja oficial     │
         │                     │  (cada 15 min)       │  lee    │ GERESA (56 col.) │
         │ lee/escribe         └─────────┬────────────┘         └──────────────────┘
         ▼                               │ lee/escribe (API REST)
  ┌──────────────────────────────────────▼───┐
  │  Base de datos (Supabase / PostgreSQL)    │
  │  tabla `pacientes`  ← FUENTE DE VERDAD    │
  └───────────────────────────────────────────┘
```

Principios:

1. **La base de datos es la fuente de verdad.** La hoja es una copia que se mantiene
   igual a la base, en los dos sentidos.
2. **Llave de cruce = DNI** (más el servicio: ginecología, cirugía general…).
3. Hay **dos caminos**:
   - **App → Hoja, al instante:** cada vez que alguien guarda una ficha.
   - **Hoja → App (y de vuelta a la hoja), cada 15 minutos:** un proceso automático
     *(trigger)* compara las hojas con la base y reconcilia las diferencias.

---

## 2. Camino A — App → Hoja (al guardar)

### 2.1 En la app (`index.html`)

Cuando una ficha se guarda (asistente, cambio de estado, operada, suspendida,
referida, etc.), la app llama a `qxSyncSheets(id)`:

1. Primero guarda en la base de datos (eso nunca depende de Google).
2. Después hace un `POST` a la URL `/exec` (`QX_SHEET_URL`) con este cuerpo:

```json
{ "token": "<QX_SHEET_TOKEN>", "jwt": "<sesión del usuario>", "paciente": { "id": "...", ... } }
```

3. Se envía como `text/plain` a propósito: así el navegador no hace la consulta previa
   de CORS *(preflight)*, que Apps Script no sabe responder.
4. Si Google falla o no hay internet, **la app no se bloquea**: el dato ya está en la
   base y la pasada automática (camino B) lo lleva a la hoja después. En pantalla hay un
   indicador: «⏳ Enviando al Excel…», «⚠ 1 cambio sin confirmar», «✓ Excel al día · hace 4 min».

### 2.2 En el Apps Script (`doPost`)

1. Verifica el `token` y luego **la sesión del usuario** (`jwt`): consulta
   `/auth/v1/user` y la tabla `workers`. El usuario tiene que estar aprobado y ser del
   servicio del paciente (o admin).
2. **No confía en lo que manda el teléfono:** vuelve a leer al paciente de la base por
   su `id`. Así nadie puede meter en la hoja datos que no estén en la app.
3. Según el servicio del paciente (`SERVICIOS_HOJAS`), decide en qué hojas escribir:
   - Ginecología → hoja antigua (47 col.) **y** hoja oficial GERESA (56 col.).
   - Cirugía General → su propia hoja (47 col.).
4. Convierte los datos de la app al formato GERESA:
   - `buildValuesOld(p)` para la hoja de 47 columnas.
   - `buildValuesNew(p)` para la oficial de 56 columnas.

   Aquí se traducen los valores a los **catálogos exactos de GERESA** (género, seguro,
   nivel, anestesia, estado actual, motivo de suspensión, establecimiento de origen…),
   se agregan las constantes del hospital (establecimiento destino, código único, red)
   y se calcula, por ejemplo, la edad gestacional del día.
5. Escribe con **`upsert()`**, que busca la fila así:
   1. por **DNI** (comparado sin ceros a la izquierda, porque Sheets los borra);
   2. si no la encuentra, por **nombre**, pero solo en filas que todavía no tienen DNI;
   3. si tampoco, en la **primera fila vacía**.
6. Las columnas se ubican **por el texto del encabezado, no por la posición**
   (`buildColumnMap`). Se busca la fila que dice «ID registro» y se arma un mapa
   «nombre de columna → número de columna». Por eso:
   - si GERESA mueve o agrega columnas, no se rompe;
   - cada hoja recibe solo las columnas que tiene.
7. Si una celda viola la validación de datos de la hoja (lista desplegable), se
   reintenta celda por celda, se saltan las rechazadas y se le avisa al usuario en la
   app cuáles no entraron. Una sola celda mala no tumba toda la fila.

### 2.3 Borrar

Si se elimina un paciente en la app, esta lo borra **primero de la base** y luego envía
`{ accion: "borrar", dni, servicio }`. El script comprueba que el paciente **ya no
exista** en la base y entonces borra sus filas (por DNI) de las hojas de ese servicio.

---

## 3. Camino B — Hoja → App (cada 15 minutos)

Esto es lo que permite que alguien llene **directamente la hoja** y aparezca en la app.

### 3.1 Cuándo corre

- **Automático:** un *trigger* de tiempo de Apps Script ejecuta `sincronizarTodo()`
  cada 15 minutos (se instala una vez con `instalarDisparador()`).
- **A pedido:** el botón **↻ Sincronizar** de la app manda `{ accion: "sincronizar" }`
  y corre la misma función al momento.
- Un candado (`LockService`) impide que corran dos pasadas a la vez.

### 3.2 Qué hace — `reconciliar_()`

En cada pasada se guarda la hora en la propiedad `ULTIMA_SYNC`. Con eso el script sabe
qué cambió y dónde.

**Paso 1 · Hojas → App.** Lee todas las filas de las hojas (`leerHoja_`) y convierte
cada una en un paciente de la app (`filaAPaciente_`, la traducción inversa del
catálogo). Luego la cruza por DNI con la tabla `pacientes`:

| Situación | Qué hace |
|---|---|
| El DNI **no existe** en la app | La **crea** en la base (`origen = 'hoja'`). En la app se ve «📄 Importada de la hoja GERESA». |
| No existe, pero **se parece** a alguien que ya está (mismo nombre, misma HC o DNI que difiere en un solo dígito) | **No la importa.** La informa como posible duplicado para que decida una persona. |
| Existe, y en la app el campo está **vacío** | **Rellena** ese campo con lo de la hoja. |
| Existe, el campo es distinto y la ficha **no se tocó en la app** desde la última pasada | **Manda la hoja:** el cambio solo pudo venir de alguien que escribió en la hoja, así que pasa a la app. |
| Existe, el campo es distinto y **la ficha también cambió en la app** | **Manda la app.** Lo de la hoja queda reportado como «discrepancia» y no se importa. |

Reglas de seguridad de los datos:

- El **estado** (en trámite, programada, operada…) y el **turno** **nunca** vienen de la
  hoja: los decide una persona en la app, donde queda quién y cuándo.
- Una paciente **nueva** que en la hoja figura como operada o suspendida entra **en
  trámite** en ginecología, y alguien la cierra en la app. Cirugía General importa el
  estado tal cual, porque su hoja es casi toda histórica.
- En ginecología no se importa el **tipo de anestesia**: el catálogo de la hoja junta
  «Regional/General» en un solo valor y no se puede separar sin inventar.
- De la hoja oficial (que comparten varios servicios) solo se leen las filas de **la
  especialidad** que corresponde.

**Paso 2 · App → Hojas.** Toma todos los pacientes con
`updated_at > ULTIMA_SYNC`, incluidos los que se acaban de importar o rellenar en el
paso 1, y los vuelve a escribir en las hojas con el mismo `upsert()` del camino A.
Efectos:

- Lo que no llegó por falta de internet en el camino A, llega aquí.
- Lo que alguien escribió a mano en la hoja antigua termina también en la oficial
  (y al revés), porque pasa por la base.
- Una vez al día se reescriben las gestantes en lista para actualizar su edad
  gestacional, que avanza aunque nadie toque la ficha.

```
  Persona escribe en la hoja ──▶ (≤15 min) pasada: hoja → base ──▶ la app lo muestra
                                             └──▶ base → las demás hojas
  Persona guarda en la app ──▶ base ──▶ POST /exec ──▶ hojas (al instante)
                                 └──▶ si falló, la próxima pasada lo empuja
```

---

## 4. Archivos y funciones clave

| Dónde | Qué |
|---|---|
| `index.html` → `QX_SHEET_URL`, `QX_SHEET_TOKEN` | URL del Web App y token compartido |
| `index.html` → `_qxSyncSheets(id)` / `qxSyncSheets(id)` | Envío al guardar + indicador «Excel al día» |
| `index.html` → `qxSyncFromSheet()` | Botón ↻ Sincronizar |
| `google/apps-script-sync.gs` → `SERVICIOS_HOJAS` | Qué hojas corresponden a cada servicio |
| `…` → `doPost()` | Punto de entrada: escribir, borrar, sincronizar, estado, exportar |
| `…` → `buildValuesOld()` / `buildValuesNew()` | App → formato GERESA (47 / 56 columnas) |
| `…` → `upsert()` / `borrarDeHoja()` | Escritura en la hoja por DNI y por nombre de encabezado |
| `…` → `filaAPaciente_()` | Formato GERESA → app (traducción inversa) |
| `…` → `reconciliar_()` / `sincronizarTodo()` | La pasada de cada 15 min |
| `…` → `probarSincronizacion()` | **Simulación:** muestra qué haría sin escribir nada |
| `…` → `instalarDisparador()` / `quitarDisparador()` | Encender o apagar la pasada automática |
| `google/DESPLEGUE-geresa-oficial.md` | Cómo publicar el script y cómo se llena cada columna |
| `tools/matriz-geresa.mjs` | Cruza las columnas oficiales con las líneas del script que las llenan |

---

## 5. Credenciales y seguridad

- El **token** (`QX_SHEET_TOKEN`) está dentro del código de la app, así que **no es
  secreto**. La protección real es la **sesión del usuario** (`jwt`), obligatoria desde
  el 2026-10-06 para escribir, borrar y sincronizar.
- El script se ejecuta con la **cuenta de Google dueña del proyecto**, que tiene
  permiso de edición en las hojas. Las hojas no necesitan estar publicadas ni abiertas.
- Para leer y escribir en la base, el script usa la clave de servicio de Supabase,
  guardada en las **propiedades del script** (`SUPABASE_KEY`), nunca en el código.
  Esa clave salta las reglas RLS. **En la implementación de la Red conviene usar una
  credencial propia con acceso solo a `pacientes`, `workers` y `servicios`.**

---

## 6. Qué tendría que hacer la Red para replicarlo

**Opción 1: mantener el Apps Script (lo más rápido).**

1. Con la cuenta Google institucional, crear un proyecto Apps Script independiente y
   pegar `google/apps-script-sync.gs`.
2. Cambiar `SB_URL` por la URL de su backend y los IDs de las hojas (`SS_ID`, `SS_ID_2`,
   `SS_ID_CG`) por los suyos.
3. Guardar la credencial con `guardarClaveSupabase()`.
4. Publicar como Web App (*Ejecutar como: yo · Acceso: cualquier persona*) y poner la URL
   `/exec` en `QX_SHEET_URL` de la app.
5. Ejecutar `probarSincronizacion()` (simulación) y luego `instalarDisparador()`.

**Opción 2: llevarlo a su propio backend** (por ejemplo, si migran a SQL Server, ver
`sqlserver/`).

La lógica se traslada tal cual a un servicio que use la **Google Sheets API** con una
*service account* a la que se le comparten las hojas:

- un endpoint que reemplace a `doPost` (escribir y borrar al guardar);
- un *job* programado cada 15 min que reemplace a `sincronizarTodo`;
- la columna `updated_at` en `pacientes` y un registro de la «última pasada».

Las funciones de traducción (`buildValues*`, `filaAPaciente_`, catálogos `CAT`) son JS
puro y se pueden portar casi sin cambios.

Si las hojas desaparecieran (GERESA recibe los datos por otra vía), basta con quitar este
módulo: la app funciona sola contra la base.

---

## 7. Límites conocidos

- La hoja → app **no es instantánea**: tarda hasta 15 minutos, o se fuerza con ↻.
- Si se **borra una fila a mano en la hoja**, eso no borra al paciente de la app: la
  fila vuelve a aparecer la próxima vez que esa ficha cambie en la app. Los borrados se
  hacen desde la app.
- Si la misma ficha se edita en la app y en la hoja dentro de la misma ventana de
  15 minutos, gana la app, y lo de la hoja queda en el informe de discrepancias
  (lo muestra el log de cada pasada).
- Las cuotas de Apps Script (tiempo máximo por ejecución, llamadas de red) alcanzan de
  sobra para un hospital. Para varios hospitales con miles de filas conviene la opción 2.
