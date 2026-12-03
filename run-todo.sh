#!/usr/bin/env bash
# Levanta todo el sistema Halley-7 desde la raíz del repo, en este orden:
# MySQL (Docker), C1 (Haskell), pruebas y servidor de C2 (Prolog), Scala (C4 y C5),
# carga de eventos, Java (lecturas en vivo) y el simulador.
#
# Uso:  ./run-todo.sh [--conservar-datos] [--sin-simulador]
# Requiere en el PATH: docker, runghc, swipl, sbt, java, javac, curl y jq.
# Los logs de cada componente quedan en logs/. Ctrl+C detiene todo.
set -euo pipefail
cd "$(dirname "$0")"
RAIZ="$(pwd)"

CONSERVAR=0
SIMULADOR=1
for arg in "$@"; do
  case "$arg" in
    --conservar-datos) CONSERVAR=1 ;;
    --sin-simulador)   SIMULADOR=0 ;;
    *) echo "Opción desconocida: $arg" >&2; exit 1 ;;
  esac
done

for herramienta in docker runghc java javac curl jq; do
  command -v "$herramienta" >/dev/null 2>&1 || { echo "Falta '$herramienta' en el PATH." >&2; exit 1; }
done

mkdir -p logs
PIDS=()
limpiar() {
  for pid in "${PIDS[@]:-}"; do kill "$pid" 2>/dev/null || true; done
}
trap limpiar EXIT INT TERM

# Espera hasta que un puerto local responda (cualquier respuesta HTTP cuenta).
esperar_puerto() {
  local puerto="$1" segundos="$2" fin=$((SECONDS + $2))
  while [ "$SECONDS" -lt "$fin" ]; do
    if curl -s -m 2 -o /dev/null "http://localhost:$puerto/"; then return 0; fi
    sleep 2
  done
  return 1
}

# 1. MySQL en Docker
echo "== 1. MySQL en Docker"
cd "$RAIZ/scala"
if [ "$CONSERVAR" -eq 0 ]; then docker compose down -v >/dev/null 2>&1 || true; fi
docker compose up -d >/dev/null
fin=$((SECONDS + 120)); listo=0
while [ "$SECONDS" -lt "$fin" ]; do
  if docker exec custodia-mysql mysqladmin ping -h localhost -ucustodia -pcustodia --silent >/dev/null 2>&1; then
    listo=1; break
  fi
  sleep 3
done
[ "$listo" -eq 1 ] || { echo "MySQL no quedó listo a tiempo." >&2; exit 1; }
echo "   MySQL listo"

# 2. C1 (Haskell) integra las fuentes y genera los hechos de C2
echo "== 2. C1 (Haskell) y hechos de C2"
cd "$RAIZ/prolog"
./run.sh hechos
EVENTOS="$RAIZ/prolog/hechos/c1.json"
[ -f "$EVENTOS" ] || { echo "No se generó $EVENTOS." >&2; exit 1; }

# 3. Scala (C4 y C5). sbt run lo deja en el puerto 8080.
echo "== 3. Scala (C4 y C5)"
cd "$RAIZ/scala"
sbt run > "$RAIZ/logs/scala.log" 2>&1 &
PIDS+=($!)
esperar_puerto 8080 180 || { echo "Scala no arrancó en 8080. Revisa logs/scala.log." >&2; exit 1; }
echo "   Scala escuchando en http://localhost:8080/evidencia"

# 4. Prolog (C2): pruebas y servidor en 8070. Va antes de la carga: Scala le envía la evidencia en cada alta.
echo "== 4. Prolog (C2)"
cd "$RAIZ/prolog"
./run.sh pruebas
./run.sh servidor > "$RAIZ/logs/c2.log" 2>&1 &
PIDS+=($!)
esperar_puerto 8070 90 || { echo "C2 no responde en 8070. Revisa logs/c2.log." >&2; exit 1; }
echo "   C2 escuchando en http://localhost:8070"

# 5. Carga de los eventos en la custodia (cada alta actualiza a C2)
echo "== 5. Cargando eventos en la custodia"
ok=0; rechazados=0
while IFS= read -r evento; do
  codigo=$(printf '%s' "$evento" | curl -s -o /dev/null -w '%{http_code}' \
    -X POST http://localhost:8080/evidencia \
    -H 'Content-Type: application/json; charset=utf-8' --data-binary @-)
  if [ "$codigo" = "201" ]; then
    ok=$((ok + 1))
  else
    rechazados=$((rechazados + 1))
    echo "   rechazado ($codigo): $(printf '%s' "$evento" | jq -r '.id')" >&2
  fi
done < <(jq -c '.[]' "$EVENTOS")
echo "   Cargados: $ok   Rechazados: $rechazados"

# 6. Java: receptor de lecturas en vivo (8090) y reenvío a Scala
echo "== 6. Java (lecturas en vivo)"
cd "$RAIZ/java"
javac -encoding UTF-8 -d out src/envivo/*.java
java -cp out envivo.ServicioEnVivo > "$RAIZ/logs/java.log" 2>&1 &
PIDS+=($!)
esperar_puerto 8090 60 || echo "   Aviso: el receptor de Java no respondió en 8090 (revisa logs/java.log)." >&2

# 7. Simulador de lecturas en vivo
if [ "$SIMULADOR" -eq 1 ]; then
  echo "== 7. Simulador de lecturas en vivo"
  java -cp out envivo.Simulador 500 5
fi

echo ""
echo "Sistema arriba. Pregunta de ejemplo:"
echo "  curl -X POST http://localhost:8080/pregunta -H 'Content-Type: text/plain; charset=utf-8' --data-binary '¿Quién pudo estar en ALM entre 01:40 y 02:15?'"
echo "Ctrl+C para detener todo."
wait
