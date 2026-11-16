# Diccionario de datos

Significados deducidos del esquema, de las restricciones y del uso en la app. Donde
dice *(inferido)* el significado sale de los nombres y conviene confirmarlo con el
servicio. Tipos en SQL Server entre paréntesis cuando importa.

## Tablas

| Tabla | Qué guarda |
|---|---|
| `pacientes` | Una fila por paciente **y servicio**: referencia, lista de espera, programación quirúrgica y datos que viajan a las hojas GERESA |
| `historial_estados` | Cada cambio de estado de un paciente (quién, cuándo, por qué) |
| `impresiones` | Cola de recetas por imprimir en la PC del servicio |
| `recetas_plantillas` | Recetas por tipo de cirugía (insumos y anestesia) editables por el admin |
| `recetas_plantillas_historial` | Cambios de las plantillas (antes/después) |
| `servicios` | Servicios del hospital que usan el sistema |
| `service_codes` | Código de acceso por servicio |
| `workers` | Usuarios (personal) con su servicio, rol y aprobación |

## Valores válidos importantes

- **`pacientes.estado`**: `en_tramite` → `apta_para_sala` → `programada` → `hospitalizada` → `operada`; o `suspendida`, `referida`.
  - `programada` exige `fecha_cirugia` y `turno`.
  - `hospitalizada` exige `cama_hospitalizacion`.
  - `suspendida` exige `motivo_suspension`.
  - `referida` exige `motivo_cierre` o `referencia_hospital`.
- **`pacientes.turno`**: `manana` o `tarde`.
- **`workers.rol`**: `medico` o `jefe_info`.
- **`impresiones.estado`**: `pendiente` → `imprimiendo` → `impresa` (o `error`). `copias` de 1 a 5. `variante`: `''` (receta completa) o `-2` (complementaria).
- **`recetas_plantillas_historial.accion`**: `crear`, `editar`, `archivar`, `reactivar`.
- **`recetas_plantillas.clave`**: solo `a-z`, `0-9`, `_`, de 2 a 40 caracteres.
- **`eco_semanas`** 0–45, **`eco_dias`** 0–6.

## `pacientes` — columnas por grupo

**Identificación**: `id` (clave), `dni`, `nombre`, `hcl` (historia clínica), `telefono`, `telefono_contacto`, `edad`, `sexo`, `tipo_seguro`, `servicio` (a qué servicio pertenece; con `dni` forma la clave única).

**Diagnóstico y procedimiento**: `diagnostico`, `cie10` (código CIE-10), `diagnostico_secundario` / `cie10_secundario`, `diagnostico_tercero` / `cie10_tercero`, `procedimiento`, `codigo_procedimiento`, `nivel_cirugia`, `tipo_anestesia`, `especialidad`, `doctor`, `interno_medicina`.

**Estado del trámite**: `estado`, `fecha_captacion`, `fecha_primera_evaluacion`, `fecha_fase2`…`fecha_fase5` *(inferido: fechas en que pasó cada fase)*, `fecha_resolucion`.

**Requisitos preoperatorios** (casillas): `laboratorio_completo`, `ekg`, `riesgo_qx`, `riesgo_anestesiologico`, `hcl_hospitalizacion`, `consentimientos`, `solicitud_sala_dejada`, `recetas_entregadas`. Sus versiones `*_na` (`laboratorio_na`, `ekg_na`, `riesgo_qx_na`) marcan **no aplica**. `fecha_riesgos` = cuándo se resolvió el riesgo.

**Citas y exámenes**: `fecha_cita_cardiologia`, `hora_cita_cardiologia`, `fecha_cita_anestesiologia`, `hora_cita_anestesiologia`, `fecha_examen1`, `fecha_examen2`, `tipo_examen3`, `fecha_examen3`, `aplica_imagenes` (SI/NO), `fecha_imagenes`, `fecha_evaluacion_preoperatoria`, `resultado_preop`.

**Cirugía y hospitalización**: `fecha_cirugia`, `turno`, `lugar_cirugia`, `orden_intervencion`, `cama_hospitalizacion`, `fecha_hospitalizacion`, `fecha_real_operacion`.

**Espera, suspensión y cierre**: `motivo_espera`, `detalle_motivo_espera`, `motivo_suspension`, `detalle_suspension`, `fecha_suspension`, `tipo_cierre`, `motivo_cierre`, `fecha_cierre`, `observacion`.

**Referencias / GERESA**: `id_registro` (número correlativo por servicio en la hoja GERESA), `referencia_hospital`, `establecimiento_origen` / `codigo_origen`, `establecimiento_destino` / `codigo_destino`, `provincia_origen`, `distrito_origen`, `red_destino`, `origen`.

**Obstetricia**: `fur` (fecha de última regla), `eco_fecha`, `eco_semanas`, `eco_dias` (edad gestacional por ecografía).

**Receta**: `tipo_receta` (apunta a `recetas_plantillas.clave`), `receta_generada_at`, `receta_faltantes` (JSON con insumos pendientes), `receta_faltantes_at`.

**Control**: `created_by`, `created_at`, `updated_at` (se actualiza solo).

> **No alterar** las columnas que viajan a las hojas GERESA (decisión del hospital): los nombres y el formato de valores deben mantenerse para no romper la sincronización.

## `workers`
`id` (id del usuario), `folder_id` (nombre de usuario normalizado, único), `name` (nombre completo), `servicio`, `area`, `is_admin`, `rol`, `aprobado`, `email` (correo sintético `<folder_id>.<servicio>@wichanzao.local` *(inferido)*), `picture`, `google` (¿entró con Google?), `created_at`, `last_active`.

## `servicios`
`clave` (`ginecologia`, `cirugia_general`), `nombre`, `especialidad_geresa` (texto que se escribe en la hoja), `activo`, `orden`.

## `recetas_plantillas`
`clave`, `titulo` (máx. 60), `nombre_largo` (máx. 120), `insumos` y `anestesia` (arreglos JSON de ítems), `es_parto`, `activa` (archivada si es falso), `orden`, `version` (sube sola en cada cambio), `servicio`, `created_at`, `updated_at`, `updated_by`.

## `impresiones`
`paciente_id`, `variante`, `objeto` (ruta del PDF en el almacenamiento), `nombre_archivo`, `etiqueta`, `copias`, `estado`, `detalle_error`, `impresora`, `solicitado_por`, `solicitado_at`, `tomado_at`, `impresa_at`.

## `historial_estados`
`paciente_id`, `estado_anterior`, `estado_nuevo`, `motivo`, `created_by`, `created_at`.

## `service_codes`
`servicio`, `code` (en texto plano en Postgres; guardar con hash en SQL Server).
