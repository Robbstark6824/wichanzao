<#
================================================================
 AGENTE DE IMPRESIÓN — Hospital de Laredo (app Wichanzao)
================================================================
 Corre en una PC que tiene una impresora (puede haber varias PCs).
 Cada pocos segundos mira la cola 'impresiones' de Supabase; por cada
 trabajo pendiente para esta PC baja el archivo (receta, PDF escaneado
 o foto) y lo manda a la impresora.

 Además se anuncia en la tabla 'impresoras' cada 30 s: así la app sabe
 qué impresoras están conectadas y deja elegir en cuál imprimir.

   pendiente  -> el agente lo toma      -> imprimiendo
   imprimiendo-> salió por la impresora -> impresa
                 falló algo             -> error (+ detalle en la app)

 Requisitos: Windows con PowerShell (el que ya trae) y SumatraPDF.
 Configuración: config.json (al lado de este archivo). Ver LEEME.md.
================================================================
#>

param(
  [string]$Config = "$PSScriptRoot\config.json",
  # Una sola pasada y salir (para probar que todo funciona).
  [switch]$UnaVez,
  # Corriendo sin ventana (lo usa iniciar-oculto.vbs): no hay nadie para
  # apretar Enter, así que ante un error se sale directo y queda en el log.
  [switch]$Silencioso
)

$ErrorActionPreference = 'Stop'
$Version = '8'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch { }
# Supabase exige TLS 1.2; Windows PowerShell 5.1 no siempre lo usa por defecto.
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
# Sin tope, Windows PowerShell espera una respuesta PARA SIEMPRE: si el Wi-Fi se
# cortaba o la PC se suspendia en medio de una consulta, el agente quedaba vivo
# pero colgado, y al dia siguiente "ya no imprimia". Todas las llamadas llevan
# este tope y abren conexion nueva (una conexion vieja no sobrevive a una
# suspension ni a un cambio de red).
$TopeRed = 30
[Net.ServicePointManager]::DefaultConnectionLimit = 16

$LogFile = Join-Path $PSScriptRoot 'impresion.log'
# El vigilante (vigilante.ps1, cada 5 minutos) mira la fecha de este archivo:
# si el agente deja de actualizarlo, esta colgado y lo reinicia.
$LatidoFile = Join-Path $PSScriptRoot 'latido.txt'
function Latido { try { Set-Content -Path $LatidoFile -Value (Get-Date -Format 'o') -Encoding ASCII } catch { } }

function Salir($code) {
  if (-not $Silencioso) { Read-Host 'Enter para cerrar' }
  exit $code
}

function Log {
  param([string]$Msg, [string]$Color = 'Gray')
  $linea = '[{0}] {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Msg
  Write-Host $linea -ForegroundColor $Color
  try {
    # Log chico: si pasa de 1 MB se empieza de nuevo.
    if ((Test-Path $LogFile) -and ((Get-Item $LogFile).Length -gt 1MB)) { Clear-Content $LogFile }
    Add-Content -Path $LogFile -Value $linea -Encoding UTF8
  } catch { }
}

# ---------------------------------------------------------------
# Configuración
# ---------------------------------------------------------------
if (-not (Test-Path $Config)) {
  Log "No encuentro $Config. Copiá config.ejemplo.json a config.json y completá usuario y contraseña." 'Red'
  Salir 1
}
$cfg = Get-Content $Config -Raw -Encoding UTF8 | ConvertFrom-Json

$Url       = $cfg.url.TrimEnd('/')
$AnonKey   = $cfg.anonKey
$Bucket    = if ($cfg.bucket) { $cfg.bucket } else { 'documentos' }
$Impresora = $cfg.impresora                       # vacío = impresora predeterminada
$Intervalo = if ($cfg.intervaloSegundos) { [int]$cfg.intervaloSegundos } else { 2 }
# Cuánto esperamos a que SumatraPDF se cierre antes de dar el trabajo por
# entregado a la impresora (ver el comentario en Imprimir-Pdf).
$EsperaMs  = 1000 * $(if ($cfg.esperaImpresionSegundos) { [int]$cfg.esperaImpresionSegundos } else { 10 })
$Sumatra   = $cfg.sumatra

# Identidad de esta PC en la app. El id se genera una sola vez y se guarda en
# config.json: si se actualiza un agente viejo copiando los archivos encima,
# igual se anuncia sin tener que reinstalar.
function Guardar-Config {
  $salida = [ordered]@{}
  foreach ($p in $cfg.PSObject.Properties) { if ($p.Name -notlike '_*') { $salida[$p.Name] = $p.Value } }
  ($salida | ConvertTo-Json -Depth 5) | Set-Content -Path $Config -Encoding UTF8
}
if (-not $cfg.agenteId) {
  $cfg | Add-Member -NotePropertyName 'agenteId' -NotePropertyValue ([guid]::NewGuid().ToString()) -Force
  try { Guardar-Config } catch { }
}
$AgenteId = [string]$cfg.agenteId
$Nombre   = if ($cfg.nombre) { [string]$cfg.nombre } else { $env:COMPUTERNAME }
# Corriendo en la sesión 0 = lo arrancó la tarea «sin sesión» (al prender la
# PC, aunque nadie entre a Windows).
$Modo = try { if ([Diagnostics.Process]::GetCurrentProcess().SessionId -eq 0) { 'siempre' } else { 'sesion' } } catch { 'sesion' }

# La app no usa correos: se entra con "usuario (carpeta)" + contraseña, y el
# correo real se arma como <carpeta>.<servicio>@wichanzao.local. Normalmente lo
# resuelve el instalador; si alguien editó el config a mano y solo puso el
# usuario, lo deducimos acá igual que lo hace la app. Necesita red: si no hay,
# se vuelve a intentar junto con el inicio de sesión (ver más abajo).
function Resolver-Email {
  if ($cfg.email -and $cfg.email -ne '') { return }
  $folder = ($cfg.usuario.Trim().ToLower() -replace '[^a-z0-9\-]', '-') -replace '-+', '-'
  $folder = $folder.Trim('-')
  $w = Invoke-RestMethod -Method Get -Headers @{ apikey = $AnonKey } -TimeoutSec $TopeRed -DisableKeepAlive `
        -Uri "$Url/rest/v1/workers?folder_id=eq.$folder&select=servicio"
  if (@($w).Count -eq 0) { throw "El usuario '$($cfg.usuario)' no existe en la app." }
  $cfg | Add-Member -NotePropertyName 'email' -NotePropertyValue "$folder.$(@($w)[0].servicio)@wichanzao.local" -Force
}

if ((-not $cfg.email -or $cfg.email -eq '') -and -not $cfg.usuario) {
  Log 'Falta usuario/contraseña en config.json (los mismos de la app).' 'Red'
  Log 'Corré INSTALAR.bat para configurarlo.' 'Red'
  Salir 1
}
if (-not $cfg.password) {
  Log 'Falta la contraseña en config.json (la misma de la app).' 'Red'
  Log 'Corré INSTALAR.bat para configurarlo.' 'Red'
  Salir 1
}

# SumatraPDF: si el config trae una ruta relativa, se busca al lado del script.
if ($Sumatra -and -not [IO.Path]::IsPathRooted($Sumatra)) {
  $cand = Join-Path $PSScriptRoot $Sumatra
  if (Test-Path $cand) { $Sumatra = $cand }
}
$HaySumatra = $Sumatra -and (Test-Path $Sumatra)
if (-not $HaySumatra) {
  Log 'Sin SumatraPDF: se usará el visor de PDF de Windows (abre una ventana por receta).' 'Yellow'
  Log 'Recomendado: bajar SumatraPDF portable y dejar SumatraPDF.exe en esta carpeta.' 'Yellow'
}

# ---------------------------------------------------------------
# Sesión: el agente entra como un trabajador más (respeta las RLS).
# ---------------------------------------------------------------
$script:Token = $null

function Iniciar-Sesion {
  # Solo para las pruebas automáticas (tools/): entrar con un token ya hecho.
  if ($env:AGENTE_PRUEBA_TOKEN) {
    $script:Token = $env:AGENTE_PRUEBA_TOKEN
    Log 'Sesión iniciada (token de prueba)' 'Green'
    return
  }
  Resolver-Email
  $body = @{ email = $cfg.email; password = $cfg.password } | ConvertTo-Json -Compress
  try {
    $r = Invoke-RestMethod -Method Post -Uri "$Url/auth/v1/token?grant_type=password" `
          -Headers @{ apikey = $AnonKey } -ContentType 'application/json' `
          -TimeoutSec $TopeRed -DisableKeepAlive -Body ([Text.Encoding]::UTF8.GetBytes($body))
  } catch {
    # Supabase contestó pero rechazó la cuenta (400/401/403): no es la red.
    $code = $null
    try { if ($_.Exception.Response) { $code = [int]$_.Exception.Response.StatusCode } } catch { }
    if ($code -eq 400 -or $code -eq 401 -or $code -eq 403) { throw 'CUENTA:' }
    throw
  }
  $script:Token = $r.access_token
  Log ("Sesión iniciada como {0}" -f $(if ($cfg.usuario) { $cfg.usuario } else { $cfg.email })) 'Green'
}

# Llama a la API REST. Si el token venció (401) vuelve a entrar y reintenta.
function Api {
  param(
    [string]$Method,
    [string]$Path,
    $Body = $null,
    [hashtable]$Extra = @{}
  )
  for ($intento = 1; $intento -le 2; $intento++) {
    if (-not $script:Token) { Iniciar-Sesion }
    $h = @{ apikey = $AnonKey; Authorization = "Bearer $($script:Token)" }
    foreach ($k in $Extra.Keys) { $h[$k] = $Extra[$k] }
    try {
      if ($null -ne $Body) {
        $json = $Body | ConvertTo-Json -Compress
        return Invoke-RestMethod -Method $Method -Uri "$Url$Path" -Headers $h `
                 -TimeoutSec $TopeRed -DisableKeepAlive `
                 -ContentType 'application/json' -Body ([Text.Encoding]::UTF8.GetBytes($json))
      }
      return Invoke-RestMethod -Method $Method -Uri "$Url$Path" -Headers $h -TimeoutSec $TopeRed -DisableKeepAlive
    } catch {
      $code = $null
      if ($_.Exception.Response) { $code = [int]$_.Exception.Response.StatusCode }
      if ($code -eq 401 -and $intento -eq 1) { $script:Token = $null; continue }
      throw
    }
  }
}

function Ahora { (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ') }

# Distingue "no hay red" de "la cuenta está mal": lo primero se arregla solo
# esperando; lo segundo no, y hay que decirlo claro en el log.
function Explicar-Fallo($err) {
  if ($err.Exception.Message -like 'CUENTA:*') {
    return @{ cuenta = $true; texto = 'Usuario o contraseña incorrectos (¿se cambió la clave en la app?). Corré INSTALAR.bat.' }
  }
  return @{ cuenta = $false; texto = "Sin conexión con Supabase ($($err.Exception.Message))" }
}

function Marcar {
  param([string]$Id, [hashtable]$Campos)
  Api 'Patch' "/rest/v1/impresiones?id=eq.$Id" $Campos @{ Prefer = 'return=minimal' } | Out-Null
}

# ---------------------------------------------------------------
# Latido: «esta PC está conectada, con esta impresora»
# ---------------------------------------------------------------
$script:NombreImpresora = if ($Impresora) { $Impresora } else { 'predeterminada' }

# 'ok', 'no encontrada' o 'sin conexión'. $null si Windows no deja mirar.
function Estado-Impresora {
  try {
    if ($Impresora) {
      $q = $Impresora -replace '\\', '\\' -replace "'", "\'"
      $p = @(Get-CimInstance Win32_Printer -Filter "Name='$q'" -OperationTimeoutSec 10)
    } else {
      $p = @(Get-CimInstance Win32_Printer -Filter 'Default=TRUE' -OperationTimeoutSec 10)
    }
    if ($p.Count -eq 0) { return 'no encontrada' }
    if (-not $Impresora) { $script:NombreImpresora = $p[0].Name }
    if ($p[0].WorkOffline) { return 'sin conexión' }
    return 'ok'
  } catch { return $null }
}

$script:UltimoLatidoApp = [datetime]::MinValue
$script:FallosLatidoApp = 0
function Anunciar {
  param([switch]$Ya)
  if (-not $Ya -and ((Get-Date) - $script:UltimoLatidoApp).TotalSeconds -lt 30) { return }
  $script:UltimoLatidoApp = Get-Date
  $est = Estado-Impresora
  $fila = @{
    id = $AgenteId; nombre = $Nombre; impresora = $script:NombreImpresora
    impresora_estado = $est; equipo = $env:COMPUTERNAME; version = $Version; modo = $Modo
    usuario = $(if ($cfg.usuario) { [string]$cfg.usuario } else { [string]$cfg.email })
  }
  try {
    Api 'Post' '/rest/v1/impresoras?on_conflict=id' $fila @{ Prefer = 'resolution=merge-duplicates,return=minimal' } | Out-Null
    if ($script:FallosLatidoApp -gt 0) { Log 'La app vuelve a ver esta impresora.' 'Green' }
    $script:FallosLatidoApp = 0
  } catch {
    $script:FallosLatidoApp++
    # Sin la tabla (falta sql/040) o sin red: se sigue imprimiendo igual.
    if ($script:FallosLatidoApp -eq 1) { Log "No pude anunciar la impresora en la app: $($_.Exception.Message)" 'Yellow' }
  }
}

# ---------------------------------------------------------------
# Impresión de un archivo ya bajado (PDF o imagen)
# ---------------------------------------------------------------
$ExtImagen = @('.jpg', '.jpeg', '.png', '.gif', '.webp', '.bmp', '.tif', '.tiff')

function Imprimir-Pdf {
  param([string]$Archivo, [int]$Copias = 1, [switch]$Imagen)

  if ($HaySumatra) {
    # OJO: -ArgumentList con un array NO entrecomilla los elementos que tienen
    # espacios, y TODOS los nombres de impresora los tienen ("EPSON L3250
    # Series"). SumatraPDF recibía el nombre partido y salía con código 3.
    # Por eso se arma una sola línea con las comillas puestas a mano.
    $ar = if ($Impresora) { '-print-to "{0}"' -f $Impresora } else { '-print-to-default' }
    # Una foto se agranda hasta llenar la hoja; un PDF sale a su tamaño.
    $ajustes = @()
    if ($Copias -gt 1) { $ajustes += '{0}x' -f $Copias }
    if ($Imagen) { $ajustes += 'fit' }
    if ($ajustes.Count) { $ar += ' -print-settings "{0}"' -f ($ajustes -join ',') }
    $ar += ' -silent -exit-when-done "{0}"' -f $Archivo

    # SumatraPDF con -exit-when-done no se cierra hasta que la cola de Windows
    # da por terminado el trabajo, y con una impresora de red eso tarda un par
    # de minutos aunque el papel ya haya salido. Esperarlo hacía que en el
    # celular quedara «Imprimiendo…» un rato largo de más.
    # Lo que falla de verdad (impresora inexistente, PDF ilegible) falla en un
    # segundo; si sigue vivo pasada la espera, es que el trabajo ya está en la
    # impresora y solo queda el spooler. Ahí seguimos y avisamos «impresa».
    $p = Start-Process -FilePath $Sumatra -ArgumentList $ar -PassThru -WindowStyle Hidden
    if (-not $p.WaitForExit($EsperaMs)) {
      Log '  (ya está en la impresora; SumatraPDF sigue esperando al spooler)' 'DarkGray'
      return
    }
    if ($p.ExitCode -ne 0) {
      # Mensajes en criollo, que es lo que se ve en el celular.
      $pista = switch ($p.ExitCode) {
        1 { if ($Impresora) { "no encontró la impresora «$Impresora»" } else { 'no encontró la impresora predeterminada' } }
        2 { 'no pudo leer el archivo' }
        3 { 'el nombre de la impresora llegó mal' }
        default { "código $($p.ExitCode)" }
      }
      throw "No se pudo imprimir: $pista"
    }
    return
  }

  if ($Imagen) { throw 'Para imprimir fotos hace falta SumatraPDF.exe en la carpeta del agente.' }
  # Sin SumatraPDF: verbo Print del visor de PDF asociado en Windows.
  for ($i = 0; $i -lt $Copias; $i++) {
    $p = Start-Process -FilePath $Archivo -Verb Print -PassThru
    Start-Sleep -Seconds 8                       # darle tiempo a mandar el trabajo
    if ($p -and -not $p.HasExited) { try { $p.CloseMainWindow() | Out-Null } catch { } }
  }
}

# ---------------------------------------------------------------
# Un trabajo de la cola
# ---------------------------------------------------------------
function Procesar {
  param($t)

  $etiqueta = if ($t.etiqueta) { $t.etiqueta } else { $t.objeto }

  # Tomarlo: el filtro estado=eq.pendiente evita que dos agentes impriman lo mismo.
  $tomado = Api 'Patch' "/rest/v1/impresiones?id=eq.$($t.id)&estado=eq.pendiente" `
              @{ estado = 'imprimiendo'; tomado_at = (Ahora) } @{ Prefer = 'return=representation' }
  if (-not $tomado -or $tomado.Count -eq 0) { return }   # lo tomó otro, o se canceló

  Log "-> $etiqueta" 'Cyan'
  # La extensión dice qué es: SumatraPDF decide por ella cómo abrirlo.
  $ext = ([IO.Path]::GetExtension([string]$t.objeto)).ToLower()
  if (-not $ext) { $ext = '.pdf' }
  $esImagen = $ExtImagen -contains $ext
  $tmp = Join-Path $env:TEMP ("impresion_{0}{1}" -f $t.id, $ext)
  try {
    if (-not $esImagen -and $ext -ne '.pdf') {
      throw "Ese tipo de archivo ($ext) no se puede imprimir: solo PDF y fotos."
    }
    $nombre = if ($t.nombre_archivo) { $t.nombre_archivo } else { 'receta.pdf' }
    # Los nombres de archivo subidos pueden traer espacios o tildes.
    $ruta = (([string]$t.objeto) -split '/' | ForEach-Object { [Uri]::EscapeDataString($_) }) -join '/'
    $src = "$Url/storage/v1/object/public/$Bucket/$ruta"
    Invoke-WebRequest -Uri $src -OutFile $tmp -UseBasicParsing -TimeoutSec 60 -DisableKeepAlive | Out-Null
    if (-not (Test-Path $tmp) -or (Get-Item $tmp).Length -lt 100) { throw 'El archivo bajó vacío o incompleto' }

    $copias = if ($t.copias) { [int]$t.copias } else { 1 }
    Imprimir-Pdf -Archivo $tmp -Copias $copias -Imagen:$esImagen

    Marcar $t.id @{ estado = 'impresa'; impresa_at = (Ahora); impresora = $script:NombreImpresora; detalle_error = $null }
    Log "  [OK] impresa ($nombre)" 'Green'
  } catch {
    $msg = $_.Exception.Message
    if ($msg.Length -gt 300) { $msg = $msg.Substring(0, 300) }
    try { Marcar $t.id @{ estado = 'error'; detalle_error = $msg } } catch { }
    Log "  [X] error: $msg" 'Red'
  } finally {
    # Si SumatraPDF todavía tiene el PDF abierto, Windows no deja borrarlo:
    # queda para la limpieza de abajo, que barre los de impresiones anteriores.
    try { if (Test-Path $tmp) { Remove-Item $tmp -Force } } catch { }
    try {
      Get-ChildItem $env:TEMP -File |
        Where-Object { $_.Name -like 'receta_*.pdf' -or $_.Name -like 'impresion_*' } |
        Where-Object { $_.LastWriteTime -lt (Get-Date).AddMinutes(-15) } |
        ForEach-Object { try { Remove-Item $_.FullName -Force } catch { } }
    } catch { }
  }
}

# Trabajos que quedaron colgados en 'imprimiendo' (por ejemplo, si se cortó la
# luz en medio): pasados 10 minutos vuelven a la cola.
function Rescatar-Colgados {
  $limite = (Get-Date).ToUniversalTime().AddMinutes(-10).ToString('yyyy-MM-ddTHH:mm:ssZ')
  try {
    $r = Api 'Patch' "/rest/v1/impresiones?estado=eq.imprimiendo&tomado_at=lt.$limite" `
           @{ estado = 'pendiente'; tomado_at = $null } @{ Prefer = 'return=representation' }
    if ($r -and $r.Count -gt 0) { Log "$($r.Count) trabajo(s) colgado(s) devueltos a la cola" 'Yellow' }
  } catch { }
}

# ---------------------------------------------------------------
# Bucle principal
# ---------------------------------------------------------------
# Uno solo a la vez: el vigilante, el inicio de sesion y el desbloqueo de
# pantalla pueden intentar arrancarlo casi juntos. Global (no Local): la tarea
# «sin sesión» lo corre en la sesión 0 y la de inicio de sesión en la del
# usuario; con Local cada una creía estar sola y quedaban dos agentes.
try {
  $script:Unico = New-Object Threading.Mutex($false, 'Global\AgenteImpresionRecetasLaredo')
} catch {
  $script:Unico = New-Object Threading.Mutex($false, 'Local\AgenteImpresionRecetasLaredo')
}
$tengo = $false
try { $tengo = $script:Unico.WaitOne(0) } catch [Threading.AbandonedMutexException] { $tengo = $true }
if (-not $tengo) {
  Write-Host 'Ya hay un agente corriendo en esta PC; este se cierra.' -ForegroundColor Yellow
  if (-not $Silencioso) { Read-Host 'Enter para cerrar' }
  exit 0
}
Latido
Log '=========================================================' 'White'
Log "Agente de impresión v$Version — Hospital de Laredo" 'White'
Log ("En la app: «{0}» - impresora: {1} - revisa cada {2}s" -f $Nombre, $(if ($Impresora) { $Impresora } else { 'predeterminada de Windows' }), $Intervalo) 'White'
if ($Modo -eq 'siempre') { Log 'Modo: arranca con la PC, aunque nadie inicie sesión en Windows.' 'White' }
Log 'Dejá esta ventana abierta. Ctrl+C para cerrar.' 'White'
Log '=========================================================' 'White'

# Cuando la PC recién se prende, el agente arranca junto con Windows y muchas
# veces la red todavía no está (el Wi-Fi tarda unos segundos; en el hospital,
# a veces bastante más). Antes, si ese primer inicio de sesión fallaba, el
# agente se cerraba solo y —como corre oculto— nadie se enteraba: las recetas
# quedaban «En cola» hasta que alguien lo volvía a abrir a mano.
# Ahora insiste hasta que entra, esperando cada vez un poco más (tope 1 min);
# si el problema es la cuenta, avisa y reintenta cada 5 min por si la cambian.
$fallosLogin = 0
while (-not $script:Token) {
  Latido
  try { Iniciar-Sesion } catch {
    $fallosLogin++
    $f = Explicar-Fallo $_
    $espera = if ($f.cuenta) { 300 } else { [Math]::Min(60, 5 * $fallosLogin) }
    if ($fallosLogin -eq 1 -or $fallosLogin % 10 -eq 0) {
      Log ("{0} Sigo intentando (cada {1}s)." -f $f.texto, $espera) $(if ($f.cuenta) { 'Red' } else { 'Yellow' })
    }
    if ($UnaVez) { Salir 1 }
    Start-Sleep -Seconds $espera
  }
}
Rescatar-Colgados
Anunciar -Ya
if ((Estado-Impresora) -eq 'no encontrada') {
  Log ("OJO: Windows no la ve: la impresora «{0}» no aparece en esta PC{1}. Lo que se mande va a dar error." -f $script:NombreImpresora, $(if ($Modo -eq 'siempre') { ' sin sesión iniciada' } else { '' })) 'Red'
}

$fallos = 0
$ultimoRescate = Get-Date
$ultimoAviso = Get-Date
while ($true) {
  $hubo = $false
  Latido
  # De vez en cuando: devolver a la cola lo que quedo trabado, y dejar una
  # linea en el log que diga que sigue vivo (sirve para diagnosticar).
  if (((Get-Date) - $ultimoRescate).TotalMinutes -ge 10) { Rescatar-Colgados; $ultimoRescate = Get-Date }
  if (((Get-Date) - $ultimoAviso).TotalHours -ge 6) { Log 'Sigo activo, esperando recetas.' 'DarkGray'; $ultimoAviso = Get-Date }
  Anunciar
  try {
    # Lo que va a esta PC, y lo que no tiene destino (lo toma cualquiera).
    $pendientes = Api 'Get' "/rest/v1/impresiones?estado=eq.pendiente&or=(destino.is.null,destino.eq.$AgenteId)&order=solicitado_at.asc&limit=5"

    $fallos = 0
    foreach ($t in $pendientes) { $hubo = $true; Procesar $t }
  } catch {
    $fallos++
    # No spamear el log si se cayó internet: avisar la primera vez y cada 20 vueltas.
    if ($fallos -eq 1 -or $fallos % 20 -eq 0) {
      $f = Explicar-Fallo $_
      Log $f.texto $(if ($f.cuenta) { 'Red' } else { 'Yellow' })
    }
    $script:Token = $null
  }
  if ($UnaVez) { Log 'Pasada única terminada.' 'White'; break }
  # Si acabamos de imprimir algo, mirar de nuevo enseguida: varias recetas
  # mandadas una atrás de otra salen sin espera entre medio.
  # Si viene fallando, esperar cada vez más (tope 1 min): sin red da igual, y
  # con la clave mal evita que Supabase bloquee la cuenta por tantos intentos.
  if (-not $hubo) {
    Start-Sleep -Seconds $(if ($fallos -gt 1) { [Math]::Min(60, $Intervalo * $fallos) } else { $Intervalo })
  }
}
