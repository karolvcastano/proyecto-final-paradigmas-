#!/usr/bin/env bash
# C2 (Prolog): genera los hechos desde C1, corre las pruebas y levanta el servidor.
# Uso: ./run.sh [hechos | pruebas | servidor | pregunta "texto" | todo]   (por defecto: todo)
set -euo pipefail
cd "$(dirname "$0")"

if command -v swipl >/dev/null 2>&1; then
  SWIPL=swipl
elif [ -x "/c/Program Files/swipl/bin/swipl.exe" ]; then
  SWIPL="/c/Program Files/swipl/bin/swipl.exe"
else
  echo "No se encontró SWI-Prolog. En Windows: winget install SWI-Prolog.SWI-Prolog" >&2
  exit 1
fi

hechos() {
  mkdir -p hechos
  echo "== C1 (Haskell): integrando el Anexo A en UTF-8"
  case "$(uname -s)" in
    MINGW*|MSYS*|CYGWIN*)
      # Sin la consola en UTF-8, C1 produce 76 eventos (ver NOTAS-EQUIPO.md).
      (cd ../haskell && cmd //c "chcp 65001 >nul && runghc Main.hs datos ..\prolog\hechos\c1.json") ;;
    *)
      (cd ../haskell && LANG=C.UTF-8 LC_ALL=C.UTF-8 runghc Main.hs datos ../prolog/hechos/c1.json) ;;
  esac
  n=$(grep -o '"id"' hechos/c1.json | wc -l | tr -d ' ')
  echo "   eventos de C1: $n"
  if [ "$n" != "75" ]; then
    echo "   AVISO: se esperaban 75 eventos; revise que la consola esté en UTF-8" >&2
  fi
  echo "== C2: generando hechos"
  "$SWIPL" -q -g generar_hechos:main -t halt generar_hechos.pl -- hechos/c1.json ../haskell/datos hechos
}

asegurar_hechos() { [ -f hechos/actual.txt ] && [ -f hechos/c1.json ] || hechos; }

pruebas() {
  asegurar_hechos
  echo "== C2: pruebas"
  "$SWIPL" -q -g pruebas:correr -t halt pruebas.pl
}

servidor() {
  asegurar_hechos
  echo "== C2: servidor en http://localhost:${C2_PUERTO:-8070} (Ctrl+C para salir)"
  "$SWIPL" -q -g servidor:main servidor.pl
}

case "${1:-todo}" in
  hechos)   hechos ;;
  pruebas)  pruebas ;;
  servidor) servidor ;;
  pregunta) asegurar_hechos; shift; "$SWIPL" -q -g "servidor:preguntar(\"$*\")" -t halt servidor.pl ;;
  todo)     hechos; pruebas; servidor ;;
  *) echo "Uso: ./run.sh [hechos | pruebas | servidor | pregunta \"texto\" | todo]" >&2; exit 1 ;;
esac
