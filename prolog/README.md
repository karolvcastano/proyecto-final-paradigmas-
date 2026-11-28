# Prolog (C2): Responder preguntas

**Responsable:** Juan David Patiño Gómez

**Capacidad:** C2 — Responder preguntas sobre lo que pudo ocurrir la noche del 14/06/2041: quién pudo estar en un módulo, dónde pudo estar una persona, si un recorrido era posible, quién pudo usar una tarjeta y si una puerta se pudo abrir. Cada respuesta es `si`, `no` o `no_se_puede_saber` y trae la evidencia que la sostiene.

C2 es dueño de la capacidad completa:
- **Entrada:** el JSON de C1 y los CSV de referencia se convierten en hechos Prolog.
- **Lógica:** reglas, unificación y backtracking.
- **Salida:** un servicio HTTP con JSON.

---

## 1. Cómo ejecutar

Requiere SWI-Prolog 9 o 10 (se probó con 10.0.2) y, para generar los hechos, `runghc` para correr C1.

```bash
cd prolog
./run.sh hechos       # corre C1 en UTF-8 y genera hechos/ev_<version>.pl
./run.sh pruebas      # 60 pruebas plunit
./run.sh servidor     # http://localhost:8070
./run.sh pregunta "¿Dónde estaba Irene a la 01:30?"
./run.sh              # hechos + pruebas + servidor
```

En Windows se puede usar `run.bat` con los mismos modos. Los dos scripts buscan `swipl` en el PATH o en `C:\Program Files\swipl\bin`.

**La consola tiene que estar en UTF-8.** Sin `chcp 65001`, C1 produce 76 eventos en vez de 75: el encabezado de la bitácora sale como corrupto, `tarjetas-00008` deja de ser `contradictorio` y `radio-00001` pierde `modulo = RAD`. Los scripts ya ponen la consola en UTF-8 y avisan si el conteo no da 75.

---

## 2. Archivos

```text
prolog/
├── generar_hechos.pl  -- JSON de C1 + estacion.csv + personal.csv -> hechos (portray_clause)
├── estacion.pl        -- puertas, energía, tarjetas, registro corrupto, reglas de paso
├── recorridos.pl      -- anclas por persona y búsqueda de recorridos (termina con ciclos)
├── sensores.pl        -- conteos de presencia como asignación por backtracking
├── preguntas.pl       -- las preguntas, sus tres valores y su evidencia
├── parser.pl          -- DCG para preguntas en texto
├── servidor.pl        -- HTTP (thread_httpd + http_json)
├── pruebas.pl         -- plunit
├── run.sh / run.bat
└── hechos/            -- generado (no se versiona): c1.json, ev_<version>.pl, actual.txt
```

---

## 3. Hechos

`generar_hechos.pl` escribe un módulo `ev_<version>` donde `<version>` son los primeros 12 caracteres del SHA-1 del texto de los hechos. Una misma evidencia siempre da la misma versión: la del Anexo A es `6f8049c4562e`.

| Hecho | De dónde sale |
| :--- | :--- |
| `evento/14` | Cada evento de C1 con sus 14 campos, sin tocar |
| `ventana(Id, Ini, Fin)` | Segundos desde 2041-06-14T00:00:00Z en que pudo ocurrir el evento (ver 5.2) |
| `puerta(P, M1, M2, Lector)` | `estacion.csv` |
| `persona(Tarjeta, Nombre, Cargo)`, `acceso(Tarjeta, Puerta)` | `personal.csv` |
| `regla_corte(algun_modulo)` | Supuesto de P5 (ver 5.5). Se puede generar con `ambos_modulos` |
| `version_evidencia(V)` | Hash de los hechos |

La lógica no usa `assert` ni `retract` en ningún archivo, y la prueba `sin_estado_global` lo verifica leyendo el código fuente. Las tablas (`:- table`) solo memorizan predicados que leen hechos de una versión: es evaluación declarativa y la respuesta es la misma con tabla o sin ella.

---

## 4. Cómo razona

1. **Anclas.** Cada persona tiene una línea de tiempo de lugares donde la evidencia la pone:
   - los registros de su propia tarjeta;
   - un DENEGADO, que la deja en el módulo de origen;
   - lo que dice de sí misma con `modulo` lleno (radio o bitácora).

   Un duplicado no es otro movimiento. Una tarjeta reportada perdida no ancla a su titular.
2. **Pudo estar en L entre I y F.** Se inserta `L` como un ancla más y se busca, por backtracking sobre la posición, un recorrido que pase por todas las anclas en orden.
3. **Tiempo mínimo de llegada.** Es una búsqueda en profundidad por caminos simples, con lista de visitados.
   - Además lleva como acumulador la mejor llegada conocida a cada módulo (un `assoc`, no estado global) y abandona los caminos que no la mejoran.
   - Como se puede esperar en un módulo, llegar antes nunca empeora lo que sigue. Por eso alcanzan los caminos simples, y la búsqueda termina aunque el anillo COM-DOR-LAB-A-LAB-B-GEN-RAD-COM sea un ciclo.
4. **Cruzar una puerta** (`estacion:paso/10`). Cada forma de cruzar es una cláusula:
   - puerta sin lector;
   - puerta interna durante el corte;
   - un registro de una tarjeta que la persona pudo usar;
   - la palanca de P8 desde ALM.

   En modo `amplio` se agregan dos formas que no se pueden descartar: la palanca desde afuera y el registro corrupto.
5. **Sensores.** Para cada lectura de presencia se buscan, por backtracking, asignaciones de las 6 personas a lugares que cumplan los conteos.
   - El dominio de cada persona son solo los lugares donde pudo estar según sus anclas.
   - Se poda cuando un módulo se pasa de su conteo o ya no quedan personas para completar los que faltan.
   - Los lugares que aparecen en alguna asignación válida se vuelven puntos de control de la persona. De ahí salen "módulo lleno" (GEN = 2 con Marta e Irene seguras) y "sensor en 0".
6. **Tres valores.**
   - `si`: hay un recorrido en modo `cierto`, es decir, solo con lo que dicen las reglas y los datos.
   - `no_se_puede_saber`: solo lo hay en modo `amplio`, o la pregunta no se entiende, o el registro está corrupto, o se pasó el límite de tiempo.
   - `no`: no hay ningún recorrido. La evidencia dice qué puertas cerraban la región alcanzable y por qué: lector con energía y sin registro, falta de permiso, sensor en 0, módulo lleno, tiempo insuficiente o puerta inexistente.

**Falso frente a no se puede saber.** La ausencia de un registro solo cuenta como evidencia donde una regla garantiza que habría registro: puerta con lector y con energía (regla 2). Fuera de eso nunca se usa `\+` para responder "no". Por ejemplo, entrar desde EXT sin registro da `no_se_puede_saber`, no `no`.

---

## 5. Supuestos y decisiones

Cada uno tiene su entrada con alternativas en [`docs/bitacora.md`](../docs/bitacora.md).

### 5.1 El registro del lector marca la SALIDA del módulo de origen

Un registro a la hora T pone a la persona en el origen en T, en el pasillo durante (T, T+2 min) y en el destino desde T+2 min.

La convención contraria (que el registro marque la llegada) choca con DV-02:
- a las 02:40:05, P4 lo deniega y sigue en LAB-B;
- a las 02:41:20, P3 lo registra de LAB-B a LAB-A.

Con "llegada" habría salido de LAB-B a las 02:39:20, antes de que lo denegaran ahí. Entre los dos registros hay 75 s y el pasillo toma 120 s. Con "salida" todo encaja, y DV-02 está en el pasillo de P2 de 02:18:10 a 02:20:10. Lo prueba `convencion_salida:denegado_y_p3_de_dv02_son_consistentes`.

### 5.2 Precisión de las horas

- **Lectura de presencia:** vale para todo su minuto, porque `presencia.csv` solo trae `HH.MM`. Es la misma idea con que C1 marca la precisión de la bitácora en `motivo`.
- **Radio:** `[HH:MM]` vale para su minuto.
- **Bitácora:** `aprox.` da ±15 minutos y una fecha sin hora vale para todo el día.
- **Con segundos o epoch:** es un instante exacto.
- **Una sola lectura:** todas las filas de presencia con la misma hora se toman como una sola lectura de la estación.
- **Horas en las preguntas:** `HH:MM` vale para el minuto completo y `HH:MM:SS` es un instante. "Entre H1 y H2" va del inicio de H1 al final de H2.

Las respuestas que dependen de un sensor lo dicen en su evidencia ("la lectura vale para todo el minuto").

### 5.3 Palanca de P8

Se asume que funciona **solo desde adentro** (ALM hacia EXT), en cualquier momento y sin registro. Entrar desde EXT sin un registro de tarjeta es `no_se_puede_saber`: no se usa el supuesto para decir "no".

Alternativa: si la palanca funcionara también desde afuera, esas respuestas pasarían a `si`.

### 5.4 Tarjetas

- Una tarjeta que no fue reportada perdida la usa su titular. Las tarjetas no se prestan.
- Una tarjeta reportada perdida (LP-04: C1 marca `tarjetas-00008` como `contradictorio` por `bitacora-00001`) pudo usarla cualquiera que estuviera en el módulo de origen, también su titular.
- Un DENEGADO no es un cruce.

### 5.5 P5 en el corte

En el corte, GEN perdió la energía y RAD siguió con baterías. Se asume que una puerta interna se desbloquea si **al menos uno** de sus dos módulos pierde la energía (`regla_corte(algun_modulo)`). Esa es la regla que afecta a P5.

Si P5 siguiera bloqueada (`regla_corte(ambos_modulos)`, prueba `p5_bloqueada_si_se_exige_ambos_modulos`), cambian solo las respuestas que cruzan P5 entre 01:40 y 02:15:

| Pregunta | Con el supuesto | Con P5 bloqueada |
| :--- | :--- | :--- |
| ¿Se pudo abrir P5 durante el corte? | sí | no |
| ¿Pudo Petrov ir de RAD a GEN en 3 minutos? | sí (sale 01:40, llega 01:42) | no (por el anillo son 5 pasillos, 10 min) |
| ¿Pudo Petrov estar en GEN a las 01:45? | sí | no |

Los seis resultados del Anexo A (sección 7) no cambian.

### 5.6 Registro corrupto

`2041-06-14T0#:4?:1?,AK-0?,P2,DO` se interpreta por unificación: `?` y `#` valen por cualquier carácter.
- **Tarjeta:** solo AK-05 encaja con `AK-0?` en `personal.csv`.
- **Puerta y origen:** P2 desde DOR, porque `DO` es el prefijo de un lado de P2.
- **Hora:** 0X:4Y:1Z con lector con energía, así que no puede ser entre 01:40 y 01:49.

No es un hecho, pero abre la duda: "¿Se pudo abrir P2 entre 00:40 y 00:41?" da `no_se_puede_saber`. Tampoco alcanza para poner a Kimura en LAB-A: no habría podido salir (P2 y P3 con lector, con energía y sin registro), y a la 01:30 el sensor de LAB-A marca 0. Por eso esa pregunta es `no`.

### 5.7 Lo que dice cada persona

- Lo que una persona dice de sí misma con `modulo` lleno es un ancla.
- Lo que dice de otras personas (las menciones que resuelve C1) se agrega como `contraste` y no se usa como hecho.
- Los testimonios sobre la puerta exterior (`radio-00008` y `bitacora-00004`) se muestran como contraste al preguntar por P8.

---

## 6. Preguntas

| Término | Ejemplo en texto |
| :--- | :--- |
| `quien_pudo_estar(Lugar, Desde, Hasta)` | ¿Quién pudo estar en ALM entre 01:40 y 02:15? |
| `donde_pudo_estar(Persona, Hora)` | ¿Dónde estaba Irene a la 01:30? |
| `pudo_estar(Persona, Lugar, Desde, Hasta)` | ¿Pudo Okafor estar en EXT durante el corte? |
| `recorrido_en(Persona, Origen, Destino, Minutos)` | ¿Pudo Irene ir de GEN a EXT en 5 minutos? |
| `recorrido_entre(Persona, Origen, H1, Destino, H2)` | ¿Pudo Kimura ir de DOR a las 02:30 a LAB-A a las 02:35? |
| `cruzar(Persona, Origen, Destino, Hora)` | ¿Pudo Vidal pasar de LAB-B a GEN a las 02:40? |
| `quien_uso_tarjeta(Tarjeta)` / `quien_uso_tarjeta_en(Tarjeta, Puerta)` | ¿Quién pudo usar la tarjeta LP-04? / ¿Quién usó la tarjeta LP-04 en P7? |
| `quien_uso_registro(Id)` | ¿Quién usó tarjetas-00008? |
| `puerta_abierta(Puerta, Desde, Hasta)` | ¿Se pudo abrir P8 durante el corte? |
| `fuera_de_modulos(Hora)` | ¿Quién estaba fuera de los módulos a las 02:20? |

- **Personas:** por código, nombre, apellido o nombre completo, sin importar mayúsculas ni tildes (`IV-07`, `irene`, `Valcárcel`, `Marta Ruiz`).
- **Lugares:** por código o nombre (`LAB-A`, `laboratorio a`, `almacén`, `afuera`).
- **"durante el corte":** es el intervalo del corte según `energia.json`.

**Ninguna pregunta queda sin respuesta.**
- Persona, módulo o puerta inexistente: `no`, con la referencia que lo muestra.
- Hora, minutos o forma no entendida: `no_se_puede_saber`, con el motivo.
- Una consulta que pasa de 5 s (`call_with_time_limit`): `no_se_puede_saber`.

### Ejemplos de salida (Anexo A)

```text
¿Dónde estaba Irene a la 01:30?
  si: IV-07 estaba con certeza en GEN entre 01:30:00 y 01:30:59.
      tarjetas-00004: IV-07 llega a GEN a las 01:22:33: sale de LAB-B por P4 y el pasillo toma 2 minutos
      presencia-00005: sensor de GEN: 2 persona(s) en algún instante entre 01:30:00 y 01:30:59 (...)
      tarjetas.csv: no hay registro de una tarjeta que IV-07 pudiera usar en P5 de GEN a RAD (...)
      personal.csv: IV-07 no tiene permiso para P7 ...

¿Quién pudo usar la tarjeta LP-04?
  si: tarjetas-00008: la tarjeta LP-04 estaba reportada perdida y solo pudo usarla IV-07.
      Descartados: AK-05, DV-02, JS-01, LP-04, MR-03.

¿Pudo Vidal pasar de LAB-B a GEN a las 02:40?
  no: DV-02 no pudo pasar de LAB-B a GEN por P4 entre 02:40:00 y 02:40:59.
      personal.csv: DV-02 no tiene permiso para P4
      energia.json: había energía en LAB-B y GEN ...
      tarjetas-00012: el lector de P4 registra a la tarjeta DV-02 a las 02:40:05: denegado

¿Se pudo abrir P8 durante el corte?
  si: P8 pudo abrirse entre 01:40:00 y 02:14:59. Hay un indicio de que se abrió: ALM bajó de
      11.8 a -6.3 °C entre 01:50:00 y 02:00:00 con el exterior a -39.1 °C.

¿Pudo Irene ir de EXT a las 02:30 a ALM a las 02:35?
  no_se_puede_saber: solo es posible aceptando algo que la evidencia no confirma
      supuesto: no se sabe si la palanca de P8 funciona desde afuera ...

¿Pudo Irene ir de COM a EXT en 3 minutos?
  no: se necesitan al menos 8 (4 pasillos de 2 minutos).

¿Dónde estaba Juan a las 01:30?
  no: "juan" no es nadie de la estación (personal.csv).
```

---

## 7. Resultados del Anexo A

Se verifican en `pruebas.pl`, unidad `anexo_a`.

| Resultado | Respuesta de C2 |
| :--- | :--- |
| A la 01:30 Irene estaba con certeza en GEN | `si`, con certeza. Evidencia: `tarjetas-00004`; salidas P4, P5 y P7 con lector, con energía y sin registro; `presencia-00005` (GEN = 2) |
| A la 01:30 en GEN solo pudieron estar Marta e Irene | `si`: IV-07 y MR-03; los otros cuatro descartados por el módulo lleno |
| LP-04 en P7 a las 01:39:47 solo pudo usarla Irene | `si`: solo IV-07; Petrov descartado (GEN lleno a la 01:30 y nadie entró con registro) |
| Vidal no podía pasar de LAB-B a GEN a las 02:40 | `no`: sin permiso para P4, con energía, `tarjetas-00012` DENEGADO |
| ALM bajó de 11.8 a -6.3 °C entre 01:50 y 02:00 | Indicio de que P8 se abrió en el corte (temperatura-00005, 00007, 00009 y 00010) |
| A las 02:20 los sensores cuentan 5 de 6 | `si`: alguien estaba fuera de los módulos con sensor |

Sobre el último resultado, **quién** estaba fuera depende del instante dentro del minuto 02:20:
- **Antes de 02:20:10:** DV-02 todavía está en el pasillo de P2, y es él quien falta.
- **Desde 02:20:10:** DV-02 ya está en LAB-A y falta otra persona. Puede ser Irene en EXT o cualquiera que esté cruzando un pasillo sin lector.

Si la lectura se tomara como el instante exacto 02:20:00, la que falta sería solo DV-02, e Irene tendría que estar dentro de un módulo. Eso choca con la búsqueda del jefe a las 03:00. Por eso se descartó (ver la bitácora).

---

## 8. API HTTP

El puerto es 8070 y no choca con Scala (8080), Java (8090) ni MySQL (3308). Se cambia con `C2_PUERTO`.

| Método | Ruta | Cuerpo | Respuesta |
| :--- | :--- | :--- | :--- |
| POST | `/pregunta` | `{"texto": "..."}`, `{"tipo": "donde_pudo_estar", "persona": "irene", "hora": "01:30"}` o el texto plano | `version`, `texto`, `pregunta`, `valor`, `resumen`, `evidencia` (`id`, `explicacion`), `detalle` (`sujeto`, `valor`, `evidencia`) |
| POST | `/pregunta` | igual, con `"version": "6f8049c4562e"` | La respuesta con esa versión de la evidencia |
| POST | `/evidencia` | Arreglo JSON de eventos de C1 (14 campos) | `201 {"version", "modulo", "eventos"}` |
| GET | `/version` | — | Versión actual y versiones cargadas |
| GET | `/salud` | — | `{"estado": "ok"}` |

```bash
curl -s -X POST localhost:8070/pregunta -H "Content-Type: application/json" \
     -d '{"tipo":"cruzar","persona":"vidal","origen":"LAB-B","destino":"GEN","hora":"02:40"}'
```

**Determinismo.**
- Cada versión es un módulo que no cambia después de cargarse.
- La misma pregunta con la misma versión da la misma respuesta. Lo prueban `determinismo:*` y las peticiones repetidas al servidor.
- Las consultas simultáneas son consistentes: la lógica no tiene estado y cada petición lee una versión fija.
- `POST /evidencia` crea una versión nueva sin tocar las anteriores, así que C5 puede reconstruir una respuesta pasada pidiendo su `version`.

La propuesta de integración con C3, C4 y C5 está en [`NOTAS-EQUIPO.md`](NOTAS-EQUIPO.md).

---

## 9. Pruebas

`./run.sh pruebas` corre las 60 pruebas en unos 12 s:

| Unidad | Qué prueba |
| :--- | :--- |
| `anexo_a` | Los seis resultados de la sección 7 |
| `terminacion` | El anillo con ciclos; un destino imposible; caminos simples finitos; 4 puertas extra (más ciclos), donde todas las preguntas terminan y una puerta sin lector quita la certeza |
| `falso_vs_no_se_sabe` | Lector con energía sin registro → `no`; registro corrupto → `no_se_puede_saber`; entrar desde afuera → `no_se_puede_saber` |
| `tiempo` | 2 minutos por pasillo; GEN→EXT en 3 min no y en 4 min sí; COM→EXT necesita 8 |
| `convencion_salida` | DENEGADO de DV-02 a las 02:40:05 y P3 a las 02:41:20; DV-02 en el pasillo de P2 a las 02:20:00; líneas de tiempo consistentes |
| `corte_y_palanca` | Puertas internas desbloqueadas; P5 con las dos reglas; palanca de P8 solo desde adentro; P8 no se desbloquea en el corte |
| `tarjeta_lp04` | Reportada perdida, no ancla a Petrov, Petrov no estaba en GEN |
| `invalidas` | Persona, módulo, puerta, hora, minutos y registro inválidos; duplicado; texto sin forma; término desconocido; límite de tiempo |
| `determinismo` | Misma pregunta, misma respuesta; regenerar da la misma versión |
| `evidencia` | 20 preguntas en texto: todas traen evidencia `ev(Id, Texto)` |
| `sin_estado_global` | Ningún archivo usa `assert`, `retract`, `nb_setval`, `recorda`, ... |
| `parser` | Las formas de la DCG |

---

## 10. Límites

- **"Pudo" se responde persona por persona.** No se exige que dos personas no usen el mismo registro a la vez. Los sensores sí las coordinan, pero solo en sus dos lecturas.
- **El instante de la lectura** se revisa solo en los momentos del minuto en que alguien cambia de lugar por un registro.
- **El dominio de cada persona en los sensores** se calcula con sus anclas, no con los puntos de control de otras lecturas. Es una aproximación por exceso de "pudo": nunca produce un "no" falso.
- **`recorrido_en`** prueba como horas de salida los instantes en que cambia alguna regla o dato (registros, corte, anclas, sensores).
- **La ausencia de un corte** en `energia.json` se toma como energía. Se asume que el archivo registra todos los cortes, y lo respaldan las lecturas de consumo de la 01:30 y las 02:20.
- **Una consulta que pasa del límite de tiempo** da `no_se_puede_saber`. Es la única fuente posible de diferencia entre máquinas; con el Anexo A ninguna consulta se acerca al límite.

---

## 11. Declaración de herramientas

Se usó asistencia de IA (Claude) para revisar el diseño, escribir código y redactar esta documentación. Las decisiones, los supuestos y la verificación con `./run.sh pruebas` quedan en el historial del repositorio, en esta documentación y en `docs/bitacora.md`.
