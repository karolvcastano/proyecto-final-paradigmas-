@echo off
rem C2 (Prolog): genera los hechos desde C1, corre las pruebas y levanta el servidor.
rem Uso: run.bat [hechos ^| pruebas ^| servidor ^| pregunta "texto" ^| todo]   (por defecto: todo)
setlocal
chcp 65001 >nul
cd /d "%~dp0"

set "SWIPL=swipl"
where swipl >nul 2>nul || set "SWIPL=C:\Program Files\swipl\bin\swipl.exe"
if not "%SWIPL%"=="swipl" if not exist "%SWIPL%" (
  echo No se encontro SWI-Prolog. Instale con: winget install SWI-Prolog.SWI-Prolog
  exit /b 1
)

set "MODO=%~1"
if "%MODO%"=="" set "MODO=todo"

if /i "%MODO%"=="hechos" call :hechos & goto :eof
if /i "%MODO%"=="pruebas" call :asegurar & call :pruebas & goto :eof
if /i "%MODO%"=="servidor" call :asegurar & call :servidor & goto :eof
if /i "%MODO%"=="pregunta" call :asegurar & "%SWIPL%" -q -g "servidor:preguntar(\"%~2\")" -t halt servidor.pl & goto :eof
if /i "%MODO%"=="todo" call :hechos & call :pruebas & call :servidor & goto :eof
echo Uso: run.bat [hechos ^| pruebas ^| servidor ^| pregunta "texto" ^| todo]
exit /b 1

:hechos
if not exist hechos mkdir hechos
echo == C1 (Haskell): integrando el Anexo A en UTF-8
pushd ..\haskell
runghc Main.hs datos ..\prolog\hechos\c1.json
popd
echo == C2: generando hechos
"%SWIPL%" -q -g generar_hechos:main -t halt generar_hechos.pl -- hechos\c1.json ..\haskell\datos hechos
exit /b %errorlevel%

:asegurar
if not exist hechos\actual.txt call :hechos
if not exist hechos\c1.json call :hechos
exit /b 0

:pruebas
echo == C2: pruebas
"%SWIPL%" -q -g pruebas:correr -t halt pruebas.pl
exit /b %errorlevel%

:servidor
echo == C2: servidor en http://localhost:8070 (Ctrl+C para salir)
"%SWIPL%" -q -g servidor:main servidor.pl
exit /b %errorlevel%
