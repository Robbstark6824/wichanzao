<#
================================================================
 ARRANQUE AUTOMATICO — tarea del Programador de tareas de Windows
================================================================
 Antes el agente se arrancaba con un acceso directo en la carpeta Inicio:
 se abria UNA vez al iniciar sesion y, si despues se colgaba o se cerraba,
 nadie lo volvia a levantar. Por eso "funcionaba al instalarlo y al dia
 siguiente ya no".

 Ahora una tarea de Windows lanza el vigilante (vigilante.vbs):
   - al iniciar sesion,
   - al desbloquear la pantalla,
   - al despertar de la suspension,
   - y cada 5 minutos, siempre.
 El vigilante revisa el agente y lo revive si hace falta.

 MODO «SIEMPRE» (v8): una segunda tarea, «Agente impresion recetas
 (al prender)», corre el vigilante al ENCENDER la PC aunque nadie inicie
 sesion en Windows (tipo S4U: sin guardar contrasena). Asi, si la PC se
 reinicia sola (actualizaciones) o se prende y queda en la pantalla de
 contrasena, igual imprime. Crearla necesita permiso de administrador una
 sola vez (el cartel azul de Windows): lo pide el instalador.
 Las dos tareas conviven: el agente usa un mutex Global y el vigilante mira
 todos los procesos, asi que nunca quedan dos agentes.

 Se usa desde instalar.ps1 y modo-oculto.ps1 (ocultar.bat / detener.bat).
 Tambien se corre como script (elevado) para crear la tarea «al prender»:
   powershell -File arranque-automatico.ps1 -CrearSiempre -Carpeta X -Usuario DOM\user
================================================================
#>

param(
  [switch]$CrearSiempre,
  [switch]$PausarSiempre,
  [switch]$ReanudarSiempre,
  [string]$Carpeta,
  [string]$Usuario
)

$NombreTarea = 'Agente impresion recetas'
$NombreTareaSiempre = 'Agente impresion recetas (al prender)'

function Get-AccesoInicioViejo {
  [Environment]::GetFolderPath('Startup') + '\Agente impresion recetas.lnk'
}

function Instalar-ArranqueAutomatico {
  param([string]$Carpeta)
  $vbs     = Join-Path $Carpeta 'vigilante.vbs'
  $usuario = "$env:USERDOMAIN\$env:USERNAME"
  $inicio  = (Get-Date).AddMinutes(1).ToString('yyyy-MM-ddTHH:mm:ss')
  $uXml    = [Security.SecurityElement]::Escape($usuario)
  $vbsXml  = [Security.SecurityElement]::Escape($vbs)
  $dirXml  = [Security.SecurityElement]::Escape($Carpeta)

  $xml = @"
<?xml version="1.0" encoding="UTF-16"?>
<Task version="1.4" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
  <RegistrationInfo>
    <Description>Mantiene andando el agente que imprime las recetas enviadas desde la app (Ginecologia Laredo). Revisa cada 5 minutos y lo revive si se cayo.</Description>
  </RegistrationInfo>
  <Triggers>
    <LogonTrigger>
      <Enabled>true</Enabled>
      <UserId>$uXml</UserId>
    </LogonTrigger>
    <SessionStateChangeTrigger>
      <Enabled>true</Enabled>
      <StateChange>SessionUnlock</StateChange>
      <UserId>$uXml</UserId>
    </SessionStateChangeTrigger>
    <EventTrigger>
      <Enabled>true</Enabled>
      <Subscription>&lt;QueryList&gt;&lt;Query Id="0" Path="System"&gt;&lt;Select Path="System"&gt;*[System[Provider[@Name='Microsoft-Windows-Power-Troubleshooter'] and EventID=1]]&lt;/Select&gt;&lt;/Query&gt;&lt;/QueryList&gt;</Subscription>
      <Delay>PT30S</Delay>
    </EventTrigger>
    <TimeTrigger>
      <Enabled>true</Enabled>
      <StartBoundary>$inicio</StartBoundary>
      <Repetition>
        <Interval>PT5M</Interval>
        <StopAtDurationEnd>false</StopAtDurationEnd>
      </Repetition>
    </TimeTrigger>
  </Triggers>
  <Principals>
    <Principal id="Author">
      <UserId>$uXml</UserId>
      <LogonType>InteractiveToken</LogonType>
      <RunLevel>LeastPrivilege</RunLevel>
    </Principal>
  </Principals>
  <Settings>
    <MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy>
    <DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>
    <StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>
    <AllowHardTerminate>true</AllowHardTerminate>
    <StartWhenAvailable>true</StartWhenAvailable>
    <RunOnlyIfNetworkAvailable>false</RunOnlyIfNetworkAvailable>
    <IdleSettings>
      <StopOnIdleEnd>false</StopOnIdleEnd>
      <RestartOnIdle>false</RestartOnIdle>
    </IdleSettings>
    <AllowStartOnDemand>true</AllowStartOnDemand>
    <Enabled>true</Enabled>
    <Hidden>false</Hidden>
    <RunOnlyIfIdle>false</RunOnlyIfIdle>
    <WakeToRun>false</WakeToRun>
    <ExecutionTimeLimit>PT5M</ExecutionTimeLimit>
    <Priority>7</Priority>
  </Settings>
  <Actions Context="Author">
    <Exec>
      <Command>wscript.exe</Command>
      <Arguments>//B "$vbsXml"</Arguments>
      <WorkingDirectory>$dirXml</WorkingDirectory>
    </Exec>
  </Actions>
</Task>
"@

  Register-ScheduledTask -TaskName $NombreTarea -Xml $xml -Force | Out-Null

  # El acceso directo viejo de la carpeta Inicio ya no hace falta: la tarea
  # hace lo mismo y ademas vigila.
  $viejo = Get-AccesoInicioViejo
  if (Test-Path $viejo) { Remove-Item $viejo -Force }
}

function Pausar-ArranqueAutomatico {
  $ok = $false
  if (Get-ScheduledTask -TaskName $NombreTarea -ErrorAction SilentlyContinue) {
    Disable-ScheduledTask -TaskName $NombreTarea | Out-Null
    $ok = $true
  }
  if (Hay-TareaSiempre) { Cambiar-TareaSiempre -Pausar; $ok = $true }
  return $ok
}

function Reanudar-ArranqueAutomatico {
  $ok = $false
  if (Get-ScheduledTask -TaskName $NombreTarea -ErrorAction SilentlyContinue) {
    Enable-ScheduledTask -TaskName $NombreTarea | Out-Null
    $ok = $true
  }
  if (Hay-TareaSiempre) { Cambiar-TareaSiempre; $ok = $true }
  return $ok
}

# ---------------------------------------------------------------
# Modo «siempre»: tarea al ENCENDER la PC, sin sesion iniciada
# ---------------------------------------------------------------
function Soy-Administrador {
  $id = [Security.Principal.WindowsIdentity]::GetCurrent()
  return (New-Object Security.Principal.WindowsPrincipal $id).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Hay-TareaSiempre {
  # schtasks ve la tarea aunque la haya creado un administrador.
  & schtasks.exe /Query /TN $NombreTareaSiempre 2>$null | Out-Null
  return ($LASTEXITCODE -eq 0)
}

# Vuelve a correr ESTE script como administrador (cartel de Windows) con los
# argumentos dados. Devuelve el codigo de salida, o -1 si dijeron que no.
function Como-Administrador([string]$Argumentos) {
  $yo = Join-Path $PSScriptRoot 'arranque-automatico.ps1'
  try {
    $p = Start-Process -FilePath 'powershell.exe' -Verb RunAs -Wait -PassThru -WindowStyle Hidden `
           -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$yo`" $Argumentos"
    return $p.ExitCode
  } catch { return -1 }
}

function Cambiar-TareaSiempre([switch]$Pausar) {
  $verbo = if ($Pausar) { '/DISABLE' } else { '/ENABLE' }
  & schtasks.exe /Change /TN $NombreTareaSiempre $verbo 2>$null | Out-Null
  if ($LASTEXITCODE -eq 0) { return }
  # La creo un administrador: hace falta el mismo permiso para tocarla.
  if (-not (Soy-Administrador)) {
    $arg = if ($Pausar) { '-PausarSiempre' } else { '-ReanudarSiempre' }
    [void](Como-Administrador $arg)
  }
}

# Crea la tarea «al prender». Necesita ser administrador. $Usuario es la cuenta
# del que instala (no la del administrador que acepto el cartel), porque el
# agente tiene que correr con SU perfil, que es donde estan sus impresoras.
function Instalar-TareaSiempre {
  param([string]$Carpeta, [string]$Usuario)
  if (-not $Usuario) { $Usuario = "$env:USERDOMAIN\$env:USERNAME" }
  $vbs    = Join-Path $Carpeta 'vigilante.vbs'
  $inicio = (Get-Date).AddMinutes(1).ToString('yyyy-MM-ddTHH:mm:ss')
  $uXml   = [Security.SecurityElement]::Escape($Usuario)
  $vbsXml = [Security.SecurityElement]::Escape($vbs)
  $dirXml = [Security.SecurityElement]::Escape($Carpeta)
  $xml = @"
<?xml version="1.0" encoding="UTF-16"?>
<Task version="1.4" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
  <RegistrationInfo>
    <Description>Arranca el agente de impresion de la app Wichanzao al encender la PC, aunque nadie inicie sesion, y lo revisa cada 5 minutos.</Description>
  </RegistrationInfo>
  <Triggers>
    <BootTrigger>
      <Enabled>true</Enabled>
      <Delay>PT1M</Delay>
    </BootTrigger>
    <EventTrigger>
      <Enabled>true</Enabled>
      <Subscription>&lt;QueryList&gt;&lt;Query Id="0" Path="System"&gt;&lt;Select Path="System"&gt;*[System[Provider[@Name='Microsoft-Windows-Power-Troubleshooter'] and EventID=1]]&lt;/Select&gt;&lt;/Query&gt;&lt;/QueryList&gt;</Subscription>
      <Delay>PT30S</Delay>
    </EventTrigger>
    <TimeTrigger>
      <Enabled>true</Enabled>
      <StartBoundary>$inicio</StartBoundary>
      <Repetition>
        <Interval>PT5M</Interval>
        <StopAtDurationEnd>false</StopAtDurationEnd>
      </Repetition>
    </TimeTrigger>
  </Triggers>
  <Principals>
    <Principal id="Author">
      <UserId>$uXml</UserId>
      <LogonType>S4U</LogonType>
      <RunLevel>LeastPrivilege</RunLevel>
    </Principal>
  </Principals>
  <Settings>
    <MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy>
    <DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>
    <StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>
    <AllowHardTerminate>true</AllowHardTerminate>
    <StartWhenAvailable>true</StartWhenAvailable>
    <RunOnlyIfNetworkAvailable>false</RunOnlyIfNetworkAvailable>
    <IdleSettings>
      <StopOnIdleEnd>false</StopOnIdleEnd>
      <RestartOnIdle>false</RestartOnIdle>
    </IdleSettings>
    <AllowStartOnDemand>true</AllowStartOnDemand>
    <Enabled>true</Enabled>
    <Hidden>false</Hidden>
    <RunOnlyIfIdle>false</RunOnlyIfIdle>
    <WakeToRun>false</WakeToRun>
    <ExecutionTimeLimit>PT5M</ExecutionTimeLimit>
    <Priority>7</Priority>
  </Settings>
  <Actions Context="Author">
    <Exec>
      <Command>wscript.exe</Command>
      <Arguments>//B "$vbsXml"</Arguments>
      <WorkingDirectory>$dirXml</WorkingDirectory>
    </Exec>
  </Actions>
</Task>
"@
  Register-ScheduledTask -TaskName $NombreTareaSiempre -Xml $xml -Force | Out-Null
}

# Cierra cualquier agente que este corriendo (por ejemplo, una version vieja
# antes de reinstalar). Devuelve cuantos cerro.
function Cerrar-Agentes {
  $n = 0
  Get-CimInstance Win32_Process -Filter "Name='powershell.exe' OR Name='cmd.exe' OR Name='wscript.exe'" |
    Where-Object {
      $_.ProcessId -ne $PID -and $_.CommandLine -and (
        $_.CommandLine -like '*agente-impresion.ps1*' -or
        $_.CommandLine -like '*iniciar.bat*' -or
        $_.CommandLine -like '*iniciar-oculto.vbs*')
    } |
    ForEach-Object { try { Stop-Process -Id $_.ProcessId -Force; $n++ } catch { } }
  return $n
}

function Lanzar-Vigilante {
  Start-ScheduledTask -TaskName $NombreTarea
}

# Que la PC no se suspenda estando enchufada: suspendida, no puede imprimir.
# La pantalla SI se puede apagar (eso no afecta). Devuelve $true si se pudo.
function Evitar-Suspension {
  $ok = $true
  foreach ($a in @('standby-timeout-ac', 'hibernate-timeout-ac')) {
    & powercfg.exe /change $a 0 2>$null | Out-Null
    if ($LASTEXITCODE -ne 0) { $ok = $false }
  }
  return $ok
}

# ---------------------------------------------------------------
# Corrido como script (elevado, desde Como-Administrador)
# ---------------------------------------------------------------
if ($MyInvocation.InvocationName -ne '.') {
  try {
    if ($CrearSiempre)    { Instalar-TareaSiempre -Carpeta $Carpeta -Usuario $Usuario; exit 0 }
    if ($PausarSiempre)   { & schtasks.exe /Change /TN $NombreTareaSiempre /DISABLE | Out-Null; exit $LASTEXITCODE }
    if ($ReanudarSiempre) { & schtasks.exe /Change /TN $NombreTareaSiempre /ENABLE  | Out-Null; exit $LASTEXITCODE }
  } catch {
    try { Add-Content -Path (Join-Path $PSScriptRoot 'impresion.log') -Encoding UTF8 -Value ('[{0}] [instalador] No se pudo crear la tarea al prender: {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $_.Exception.Message) } catch { }
    exit 1
  }
}
