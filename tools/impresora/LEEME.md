# Agente de impresión (v8)

Sirve para mandar a imprimir **desde la app del celular, estando lejos**:
recetas de Qx y cualquier PDF o foto de **Laredo Scan** (Foto, PDF, 2 en 1 y
Subir archivo; botón 🖨️ en «Archivos de hoy» y «Archivos anteriores»). Sale por
la impresora de la PC donde corre el agente.

**Funciona con cualquier impresora que Windows tenga instalada** (USB, Wi-Fi o
de red, de cualquier marca): imprime a través de Windows con SumatraPDF. Si
Windows puede imprimir una página de prueba en ella, el agente también.
Imprime **PDF y fotos** (JPG, PNG…); Word/Excel no.

### Varias PCs / varias impresoras

Se puede instalar en **varias PCs**, cada una con su impresora. Cada agente
se anuncia en la app cada 30 segundos con el nombre que se le puso al
instalar («Tópico Gineco», «Jefatura»…). Al tocar imprimir:

- **una sola conectada** → imprime ahí directo;
- **varias conectadas** → la app pregunta en cuál;
- **ninguna conectada** → se elige una apagada (sale cuando se prenda) o
  «la primera que se conecte».

Los agentes v7 (sin nombre) siguen imprimiendo lo que no tiene destino, pero
toman también lo mandado a otra PC: conviene pasar **todas** las PCs a v8.

```
  App (celular)                  Supabase                 PC del servicio
  ─────────────                  ────────                 ───────────────
  Generar receta  ──► PDF en documentos/recetas/
  «Enviar a imprimir» ─► fila en la tabla `impresiones` (pendiente)
                                     │
                                     └──► el agente la ve en ~2 segundos,
                                          baja el PDF y lo imprime
                                     ┌──── marca «impresa» (o «error»)
  La app muestra: En cola → Imprimiendo… → ✓ Impresa
```

Ningún dato sale hacia terceros: todo pasa por el mismo Supabase del proyecto.

---

## Instalación (una sola vez, en la PC del servicio)

**Descomprimir esta carpeta** en algún lado fijo de la PC (por ejemplo
`C:\AgenteImpresion`; sirve el Escritorio, pero no la carpeta de Descargas,
porque después se borra).

**Doble clic en `INSTALAR.bat`.** Eso hace todo:

1. Deja listo SumatraPDF (viene incluido; es lo que imprime sin abrir ventanas).
2. Pide el **usuario y la contraseña de la app** — los mismos que se escriben para
   entrar en el celular. El usuario es el **nombre de la carpeta**, no un correo;
   el agente entra igual que una persona. Al tipear la contraseña no se ve nada:
   es a propósito.
3. Muestra la **lista de impresoras** de la PC para elegir con un número por cuál
   salen las recetas.
4. Prueba que entre bien y que la cola responda.
5. Pide el **nombre con que se verá en la app**.
6. Pregunta si querés que quede **siempre andando** (decí que sí) y si debe
   **arrancar al prender la PC aunque nadie entre a Windows** (sí). Para eso
   Windows muestra un cartel de administrador: tocá **Sí**. El instalador lo
   prueba en el momento; si no se pudo, queda como antes (arranca al iniciar
   sesión).
7. Pregunta si la PC puede dejar de suspenderse estando enchufada (también sí:
   suspendida no imprime).

**Actualizar desde v7:** descomprimir v8 encima de la carpeta del agente y
correr `INSTALAR.bat` respondiendo `N` a «¿Volver a configurar?»: conserva
usuario e impresora y pregunta solo el nombre y el modo «al prender».

Al terminar el agente ya queda corriendo **escondido y para siempre**: no hay que
correr nada más. Mandá una receta desde el celular para comprobar que sale.

### Por qué no se cae más

Antes arrancaba una sola vez al iniciar sesión y, si después se colgaba (un corte
de Wi-Fi o una suspensión en medio de una consulta lo dejaban esperando para
siempre), nadie lo volvía a levantar: «funcionaba al instalarlo y al día
siguiente ya no». Ahora:

- Toda consulta a internet tiene un tope de 30 segundos: ya no puede quedarse
  colgado esperando.
- El agente anota que sigue vivo en `latido.txt`.
- Una tarea del **Programador de tareas de Windows** («Agente impresion recetas»)
  corre el vigilante al iniciar sesión, al desbloquear la pantalla, al despertar
  de la suspensión y **cada 5 minutos**. Si el agente no está, lo arranca; si
  lleva más de 10 minutos sin dar señales, lo reinicia. Todo sin ventanas.

- **Modo «al prender» (v8):** una segunda tarea, «Agente impresion recetas (al
  prender)», arranca el agente **al encender la PC, aunque se quede en la
  pantalla de contraseña** (por ejemplo, tras un reinicio por actualizaciones).
  Usa la cuenta de Windows de quien instaló, sin guardar su contraseña.

Lo único que no puede hacer es imprimir con la PC **apagada** o suspendida. Si
la **impresora** está apagada, el trabajo queda en la cola de Windows y sale
al prenderla. Sin el modo «al prender», tampoco imprime si nadie inició sesión.
Lo que se mande en esos ratos queda en cola y sale solo después.

Si la impresora está compartida desde otra PC (`\\servidor\impresora`), el
modo «al prender» no la ve; el instalador lo detecta y no lo ofrece.

Para apagarlo del todo (por ejemplo, para cambiar la impresora): `detener.bat`.
Para volver a dejarlo andando: `ocultar.bat`.

Si Windows muestra un cartel azul de *SmartScreen*: **Más información → Ejecutar de
todas formas**. Pasa porque los `.bat` bajados de internet no están firmados.

---

## Uso diario

En la app, en la ficha de la paciente o en el panel que aparece al generar la
receta, hay un botón **🖨️ Enviar a imprimir**: uno para la **receta completa** y
otro para la **complementaria**. Generar la receta no imprime nada por sí solo.

Desde que tocás el botón hasta que sale el papel pasan unos **3 a 5 segundos**.

| Estado en la app | Qué significa |
|---|---|
| ⏳ En cola para imprimir | Encolada. Se puede **cancelar** mientras siga así. |
| 🖨️ Imprimiendo… | El agente la tomó y la mandó a la impresora. |
| ✓ Impresa en el servicio | Salió el papel. Queda «Volver a imprimir». |
| ⚠️ No se pudo imprimir | Falló algo; el detalle se ve en la app y en `impresion.log`. |

Si la PC está apagada, el trabajo **queda esperando** y sale apenas se prenda.

---

## Problemas frecuentes

**Todo queda «En cola» y nunca avanza** — la PC está apagada, sin internet, o el
agente no está corriendo. Pasado un minuto la app lo avisa en el mismo cartel
(«la PC del servicio no responde»). El vigilante lo revive solo en menos de 5
minutos; si no, en la PC correr `ocultar.bat` y mirar `impresion.log`: si la última línea es
«Sesión iniciada», está vivo; si dice «Sin conexión», no tiene internet; si dice
«Usuario o contraseña incorrectos», hay que correr `INSTALAR.bat` de nuevo.

**Se prendió la PC y no arrancó solo** — el agente arranca junto con Windows y
espera a que haya internet (aunque el Wi-Fi tarde en conectarse). Si aun así
no aparece nada nuevo en `impresion.log` al prender la PC, puede que alguien haya
borrado o pausado la tarea «Agente impresion recetas»: correr `ocultar.bat` una
vez la vuelve a dejar.

**¿Está funcionando, si no se ve nada?** Abrí `impresion.log`: anota cada receta que
imprime, con fecha y hora.

**Sale en la impresora equivocada** — volver a correr `INSTALAR.bat` y elegir otra,
o editar `impresora` en `config.json`.

**Se cierra apenas abre** — abrir `impresion.log` con el Bloc de notas: ahí queda el
error exacto (casi siempre es la contraseña).

**Un trabajo quedó trabado en «Imprimiendo…»** — a los 10 minutos el agente lo
devuelve solo a la cola.

**«No hay ningun usuario …»** — el usuario se escribe igual que en la pantalla de
ingreso de la app (el nombre de la carpeta). No es un correo.

**Cambiar el usuario o la contraseña** — volver a correr `INSTALAR.bat` y responder
`s` a «¿Volver a configurar?».

**Dejó de imprimir de un día para otro y la contraseña está bien** — puede que la
clave de conexión de Supabase haya cambiado. Arreglo rápido: abrir `config.json`
con el Bloc de notas y poner en `anonKey` la clave que trae `config.ejemplo.json`
del instalador más nuevo; guardar, `detener.bat` y `iniciar-oculto.vbs`. O bajar el
instalador nuevo, descomprimirlo encima de esta carpeta y correr `INSTALAR.bat`
respondiendo `N`: conserva usuario e impresora y actualiza la clave.

---

## Archivos

| Archivo | Para qué |
|---|---|
| `INSTALAR.bat` | Lo único que hay que tocar la primera vez. |
| `ocultar.bat` | Deja el agente corriendo invisible y vigilado (así queda siempre). |
| `detener.bat` | Lo apaga del todo (y pausa el vigilante). |
| `vigilante.ps1` / `.vbs` | Lo que corre cada 5 minutos para revivir el agente si hace falta. |
| `arranque-automatico.ps1` | Crea la tarea de Windows que lanza el vigilante. |
| `latido.txt` | El agente lo actualiza mientras está vivo. |
| `iniciar.bat` | Lo abre con ventana visible, para ver qué está pasando (antes, `detener.bat`). |
| `agente-impresion.ps1` | El agente en sí. |
| `instalar-al-inicio.bat` | Solo el paso de «arrancar con Windows». |
| `config.json` | Se crea al instalar. Tiene la contraseña: no compartirlo. |
| `impresion.log` | Historial de lo que imprimió y de los errores. |
