# Arranque completo de Halley-7 desde cero (Windows PowerShell).
# Orden: MySQL, C1 (Haskell), Scala, C2 (Prolog), carga de eventos, Java y simulador.
# C2 debe estar arriba antes de cargar, porque Scala le envia la evidencia en cada alta.
# Uso (desde la raiz del repo):
#   powershell -ExecutionPolicy Bypass -File .\arrancar.ps1
# Opciones:
#   -ConservarDatos   no borra la base de MySQL (por defecto la reinicia)
#   -SinSimulador     no arranca el simulador de lecturas en vivo

param(
    [switch]$ConservarDatos,
    [switch]$SinSimulador
)

$ErrorActionPreference = "Continue"
$raiz    = $PSScriptRoot
$scala   = Join-Path $raiz "scala"
$haskell = Join-Path $raiz "haskell"
$java    = Join-Path $raiz "java"
$prolog  = Join-Path $raiz "prolog"
$json    = Join-Path $scala "evidencia_integrada.json"

function Puerto-Abierto([int]$puerto) {
    try {
        $cliente = New-Object System.Net.Sockets.TcpClient
        $cliente.Connect("localhost", $puerto)
        $cliente.Close()
        return $true
    } catch { return $false }
}

function Esperar-Puerto([int]$puerto, [int]$segundos) {
    $fin = (Get-Date).AddSeconds($segundos)
    while ((Get-Date) -lt $fin) {
        if (Puerto-Abierto $puerto) { return $true }
        Start-Sleep -Seconds 2
    }
    return $false
}

function Abrir-Ventana([string]$carpeta, [string]$comando) {
    Start-Process powershell -ArgumentList "-NoExit", "-Command", "Set-Location '$carpeta'; $comando"
}

# 0. Revisar que no haya un servidor de Scala viejo ocupando el puerto 8080
if (Puerto-Abierto 8080) {
    Write-Host "El puerto 8080 ya esta ocupado. Cierra el 'sbt run' anterior y vuelve a correr el script." -ForegroundColor Red
    exit 1
}

# 1. MySQL en Docker
Write-Host "== 1. MySQL en Docker"
Push-Location $scala
if (-not $ConservarDatos) {
    docker compose down -v *> $null
}
docker compose up -d *> $null
if ($LASTEXITCODE -ne 0) {
    Pop-Location
    Write-Host "Docker no respondio. Abre Docker Desktop, espera a que este corriendo y vuelve a ejecutar el script." -ForegroundColor Red
    exit 1
}
Pop-Location

$listo = $false
$fin = (Get-Date).AddSeconds(120)
while ((Get-Date) -lt $fin -and -not $listo) {
    docker exec custodia-mysql mysqladmin ping -h localhost -ucustodia -pcustodia --silent *> $null
    if ($LASTEXITCODE -eq 0) { $listo = $true } else { Start-Sleep -Seconds 3 }
}
if (-not $listo) {
    Write-Host "MySQL no quedo listo a tiempo." -ForegroundColor Red
    exit 1
}
Write-Host "   MySQL listo"

# 2. Haskell (C1) genera la linea de tiempo en JSON
Write-Host "== 2. Haskell (C1) integra las 8 fuentes"
Push-Location $haskell
runghc Main.hs datos $json
$codigo = $LASTEXITCODE
Pop-Location
if ($codigo -ne 0 -or -not (Test-Path $json)) {
    Write-Host "Haskell no genero el JSON. Revisa que GHC este instalado." -ForegroundColor Red
    exit 1
}
Write-Host "   JSON generado: $json"

# 3. Scala (C4 y C5) en su propia ventana
Write-Host "== 3. Scala (C4 y C5)"
Abrir-Ventana $scala "sbt run"
if (-not (Esperar-Puerto 8080 180)) {
    Write-Host "Scala no arranco en el puerto 8080. Revisa la ventana de sbt." -ForegroundColor Red
    exit 1
}
Write-Host "   Scala escuchando en http://localhost:8080/evidencia"

# 4. Prolog (C2): genera hechos, corre pruebas y levanta el servidor
Write-Host "== 4. Prolog (C2)"
Abrir-Ventana $prolog ".\run.bat todo"
if (Esperar-Puerto 8070 90) {
    Write-Host "   C2 escuchando en http://localhost:8070"
} else {
    Write-Host "   C2 aun no responde en 8070. Revisa su ventana (y que SWI-Prolog este instalado)." -ForegroundColor Yellow
}

# 5. Cargar la linea de tiempo en Scala (la custodia la guarda con hash y la envia a C2)
Write-Host "== 5. Cargando eventos en la custodia"
$eventos = Get-Content $json -Raw | ConvertFrom-Json
$ok = 0; $rechazados = 0
foreach ($e in $eventos) {
    $cuerpo = $e | ConvertTo-Json -Depth 5 -Compress
    $bytes = [Text.Encoding]::UTF8.GetBytes($cuerpo)
    try {
        Invoke-RestMethod -Method Post -Uri "http://localhost:8080/evidencia" -ContentType "application/json; charset=utf-8" -Body $bytes | Out-Null
        $ok++
    } catch {
        $rechazados++
        Write-Host "   rechazado: $($e.id)" -ForegroundColor Yellow
    }
}
Write-Host "   Cargados: $ok   Rechazados: $rechazados"

# 6. Java: recepcion de lecturas en vivo y reenvio a Scala
Write-Host "== 6. Java (lecturas en vivo)"
Push-Location $java
$archivosJava = (Get-ChildItem (Join-Path $java "src\envivo") -Filter *.java).FullName
& javac -encoding UTF-8 -d out $archivosJava
$codigo = $LASTEXITCODE
Pop-Location
if ($codigo -ne 0) {
    Write-Host "Java no compilo. Revisa la salida de javac." -ForegroundColor Red
    exit 1
}
Abrir-Ventana $java "java -cp out envivo.ServicioEnVivo"
if (-not (Esperar-Puerto 8090 60)) {
    Write-Host "El receptor de Java no arranco en el puerto 8090." -ForegroundColor Yellow
} else {
    Write-Host "   Receptor escuchando en http://localhost:8090/lectura"
}

# 7. Simulador de lecturas en vivo
if (-not $SinSimulador) {
    Write-Host "== 7. Simulador de lecturas en vivo"
    Abrir-Ventana $java "java -cp out envivo.Simulador 500 5"
}

Write-Host ""
Write-Host "Sistema arriba. Pregunta de ejemplo a Scala:" -ForegroundColor Green
Write-Host "  http://localhost:8080/consulta?tipo=tarjeta"
