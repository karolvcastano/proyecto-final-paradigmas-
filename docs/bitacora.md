# Bitácora de decisiones técnicas

Cada decisión lleva fecha, problema, alternativas (con al menos una descartada), decisión y la prueba que la respalda.

---

## 2026-11-13 — Uso de Haskell básico con módulos puros y `Main.hs` para entrada/salida

**Problema.** Necesitábamos organizar el código de la parte C1 en Haskell cumpliendo la regla del paradigma funcional (lógica pura separada de la lectura de archivos) y usando únicamente lo visto en clase.

**Alternativas.**
- Usar un proyecto con `.cabal` y librerías externas para leer CSV y JSON: descartada porque complica la compilación y usa herramientas que no vimos en clase.
- Crear módulos `.hs` simples (`Tipos.hs`, `Normalizar.hs`, `Parsers.hs`, `Validador.hs`, `Json.hs`) usando solo funciones puras de Haskell y dejar toda la lectura y escritura de archivos en `Main.hs`: elegida.

**Decisión.** Toda la transformación de datos se hizo con funciones puras, listas, recursión y tipos algebraicos (`Modulo`, `Fuente`, `Estado`, `Evento`), ejecutando el programa directamente con `runghc Main.hs`.

**Prueba.** Ejecución de `runghc Main.hs` y `runghc Pruebas.hs` sin instalar librerías externas.

---

## 2026-11-13 — Unificación de todas las horas al formato UTC (`YYYY-MM-DDTHH:MM:SSZ`)

**Problema.** Los archivos vienen con formatos de hora distintos: ISO (`2041-06-14T00:12:04`), segundos Epoch (`2254786200`), hora con punto (`01.30`), hora entre corchetes (`[00:52]`) y fechas `DD/MM` en la bitácora. Así no se podían comparar ni ordenar en una sola línea de tiempo.

**Alternativas.**
- Dejar cada fecha en su texto original: descartada porque no se puede ordenar cronológicamente un número Epoch contra una hora como `01.30`.
- Convertir todas las fechas al formato de texto `YYYY-MM-DDTHH:MM:SSZ` en `Normalizar.hs`, pasando el Epoch a fecha con divisiones enteras (`div` y `mod` por `86400`) y recursión: elegida.

**Decisión.** Se conserva el texto original en `ts_original` y la fecha unificada en `ts_utc`. Cuando una entrada de la bitácora no tiene hora o dice `aprox.`, se aclara en el campo `motivo` para no confundirla con una hora exacta.

**Prueba.** Pruebas 1 y 2 de `haskell/Pruebas.hs` (`2254786200` y `01.30` se convierten a `2041-06-14T01:30:00Z`).

---

## 2026-11-13 — Manejo de errores con `Either` y `Estado` para no borrar ningún dato

**Problema.** El enunciado pide que ningún registro se descarte en silencio: las líneas rotas (como `2041-06-14T0#:4?:1?,AK-0?,P2,DO`) o repetidas deben conservarse junto con la razón por la que fallaron.

**Alternativas.**
- Usar `Maybe Evento` y eliminar los `Nothing` al leer los archivos: descartada porque borra el registro dañado y no deja rastro del error.
- Validar con `Either String a` y clasificar cada registro con el tipo `Estado` (`Valido`, `Denegado`, `Duplicado`, `Corrupto`, `Contradictorio`): elegida.

**Decisión.** Si una línea falla al validarse o está repetida, igual se crea el `Evento` con el estado correspondiente y se guarda la línea original junto con la explicación del problema en `motivo`. Además, antes de parsear radio y bitácora se unen las líneas que quedaron partidas por saltos de línea.

**Prueba.** Pruebas 5, 6 y 9 de `haskell/Pruebas.hs` (`tarjetas-00007` queda `corrupto` y `tarjetas-00005` queda `duplicado`).

---

## 2026-11-14 — Resolución de nombres y apodos verificando contra `personal.csv`

**Problema.** En `tarjetas.csv` aparecen códigos (`IV-07`), pero en `radio.txt` y `bitacora.txt` se usan nombres o apodos (`"Petrov"`, `"Luka"`, `"Doc"`, `"jefe"`). También notamos que si alguien mencionaba otro módulo en radio (como *"La dejé en generadores"*), no podíamos asumir que quien hablaba estaba en ese módulo.

**Alternativas.**
- Dejar los nombres tal como aparecen en cada archivo e inferir el módulo por cualquier lugar mencionado en el texto: descartada porque deja varias identidades para la misma persona e inventa ubicaciones falsas.
- Traducir todos los apodos a su código de tarjeta verificando que exista en `personal.csv`, y asignar `modulo` en radio/bitácora solo cuando la propia persona dice dónde está: elegida.

**Decisión.** Toda persona queda identificada con su código de `personal.csv` (dejando en `motivo` qué apodo se tradujo), el autor de la bitácora se busca por el cargo `"Jefe de estación"`, y `modulo` queda en `null` si el mensaje habla del lugar de otra persona.

**Prueba.** Pruebas 3, 13, 14 y 15 de `haskell/Pruebas.hs`.

---

## 2026-11-14 — Separación de los cortes de energía por módulo afectado

**Problema.** En `energia.json` el corte de las `01:40` indica una lista de módulos afectados (`COM`, `DOR`, `LAB-A`, `LAB-B`, `GEN`, `ALM`) mientras que `RAD` sigue funcionando con baterías. Si hacíamos un solo evento de corte general, Prolog y Scala no sabían fácilmente qué módulos quedaron sin luz.

**Alternativas.**
- Generar un único evento de corte con `modulo = "*"` y poner la lista de módulos en texto dentro de `motivo`: descartada porque obliga a los otros lenguajes a separar texto para saber si un módulo tenía energía.
- Generar un evento `energia_corte` individual por cada módulo afectado: elegida.

**Decisión.** Cada módulo sin luz tiene su propio evento `energia_corte`, por lo que `RAD` no aparece como cortado, y cuando vuelve la luz a las `02:15` se genera un evento `energia_restablecido` con `modulo = "*"`.

**Prueba.** Pruebas 11 y 12 de `haskell/Pruebas.hs`.

---

## 2026-11-15 — Cruce de fuentes para detectar contradicciones manteniendo los 14 campos del JSON

**Problema.** Había datos que individualmente parecían bien formados pero contradecían a otros archivos, como el uso de la tarjeta `LP-04` el 14/06 en `P7` después de que Petrov reportara en la bitácora del 12/06 que la había perdido, o posibles lecturas de puertas durante un apagón.

**Alternativas.**
- Agregar campos nuevos al JSON para marcar alertas y tarjetas perdidas: descartada porque rompía el contrato de 14 campos que ya habíamos acordado con Scala, Prolog y Java.
- Hacer una función de cruce (`detectarContradicciones` y `validarPermisosYTopologia` en `Validador.hs`) que cambie `estado` a `"contradictorio"` y explique el cruce en `motivo`: elegida.

**Decisión.** El validador revisa permisos y conexión de puertas contra `personal.csv` y `estacion.csv`, cruza las tarjetas reportadas perdidas en la bitácora y revisa si una puerta registró paso durante un corte en ese módulo, dejando todo expresado dentro de los mismos 14 campos del JSON.

**Prueba.** Pruebas 7, 8 y 21 de `haskell/Pruebas.hs` (`tarjetas-00008` se marca `contradictorio` haciendo referencia a `bitacora-00001`).

---

## D-01 · 14/11/2026 · Hash encadenado para la custodia de la evidencia (Scala)
- **Problema:** cómo demostrar que ningún registro de evidencia fue alterado después de guardarse.
- **Alternativas consideradas:**
  - A) Guardar un hash independiente por registro. Descartada: un cambio en un registro intermedio no se detecta si nadie vuelve a verificar el historial.
  - B) Encadenar cada hash con el anterior. Elegida.
- **Decisión:** cada registro guarda `sha256(hash_anterior + evento)`. El primer registro usa `GENESIS`.
- **Prueba que la respalda:** `CadenaSpec` en `scala/src/test`: el mismo historial da el mismo hash final, y alterar un evento anterior cambia el hash final. Ambas pasan con `sbt test`.
- **Responsable:** Karol Viviana Castaño Usma

---

## 2026-11-28 — C2: hechos generados con `portray_clause`, un módulo inmutable por versión (Prolog)

**Problema.** La lógica de C2 necesita los 75 eventos de C1 y las referencias como hechos. La rúbrica penaliza usar `assert`/`retract` como estado global, y C5 necesita reconstruir una respuesta con una versión anterior de la evidencia.

**Alternativas.**
- Leer el JSON al arrancar y cargarlo con `assertz`, y con `retract` cuando llega evidencia nueva: descartada porque es estado global mutable y la misma pregunta podría cambiar de respuesta a mitad de una consulta.
- Un script (`generar_hechos.pl`) que escribe un archivo de hechos con `portray_clause`, como un módulo `ev_<sha1>` que no cambia después de cargarse: elegida.

**Decisión.** Cada versión de la evidencia es un módulo propio y toda la lógica recibe ese módulo como argumento. La evidencia nueva crea otro módulo; las versiones anteriores siguen disponibles. La versión es el hash de los hechos, así que la misma evidencia siempre da la misma versión (`6f8049c4562e` para el Anexo A).

**Prueba.** `pruebas.pl`: `sin_estado_global` (ningún archivo usa `assert`, `retract`, `nb_setval`...) y `determinismo:regenerar_da_la_misma_version`.

**Responsable.** Juan David Patiño Gómez

---

## 2026-11-28 — C2: el registro del lector marca la salida del módulo de origen (Prolog)

**Problema.** Recorrer un pasillo toma 2 minutos, y hay que decidir si la hora del lector es cuando la persona sale del origen o cuando llega al destino.

**Alternativas.**
- El registro marca la llegada: descartada. DV-02 es DENEGADO en P4 a las 02:40:05 (sigue en LAB-B) y luego P3 lo registra de LAB-B a LAB-A a las 02:41:20. Con "llegada" habría salido de LAB-B a las 02:39:20, antes de que lo denegaran ahí: entre los dos registros hay 75 s y el pasillo toma 120 s. Esta convención explicaría que el sensor de LAB-A cuente 1 a las 02:20 con Vidal, pero rompe la secuencia de 02:40.
- El registro marca la salida: elegida. Es consistente con los 13 registros. Vidal está en el pasillo de P2 de 02:18:10 a 02:20:10, y el sensor de 02:20 es compatible si la lectura vale para todo su minuto (siguiente entrada).

**Decisión.** Un registro a la hora T pone a la persona en el origen en T, en el pasillo durante (T, T+120 s) y en el destino desde T+120 s. Un DENEGADO la deja en el origen.

**Prueba.** `convencion_salida:denegado_y_p3_de_dv02_son_consistentes`, `convencion_salida:dv02_en_el_pasillo_a_las_0220_00` y `convencion_salida:lineas_de_tiempo_consistentes`.

**Responsable.** Juan David Patiño Gómez

---

## 2026-11-28 — C2: la lectura de presencia vale para todo su minuto (Prolog)

**Problema.** `presencia.csv` trae la hora como `HH.MM` (`02.20`). Hay que decidir a qué instante corresponde el conteo.

**Alternativas.**
- Tomarla como el instante exacto 02:20:00: descartada. El dato no tiene esa precisión, y C1 ya marca la precisión de la bitácora en `motivo` con el mismo criterio. Además, con 02:20:00 exacto DV-02 está en el pasillo de P2 y las otras cinco personas tendrían que estar dentro de los módulos, también Irene, que no tendría cómo salir sin registro antes de la búsqueda del jefe a las 03:00.
- Tomarla como algún instante dentro del minuto `[02:20:00, 02:20:59]`: elegida, por la precisión del dato.

**Decisión.** Cada lectura es una sola foto de la estación en un instante desconocido de su minuto. Se revisan los instantes del minuto en que alguien cambia de lugar por un registro (02:20:00 y 02:20:10). Las respuestas que dependen de un sensor lo dicen en su evidencia. Con el mismo criterio, `[HH:MM]` de la radio vale para su minuto y `aprox.` de la bitácora vale ±15 minutos.

**Prueba.** `anexo_a:cinco_de_seis_a_las_0220`: alguien estaba fuera de los módulos con sensor, DV-02 antes de 02:20:10 u otra persona después, y la evidencia dice "vale para algún instante".

**Responsable.** Juan David Patiño Gómez

---

## 2026-11-28 — C2: tres valores sin negación por falla como falsedad (Prolog)

**Problema.** El sistema nunca debe afirmar algo que la evidencia no permite, y la rúbrica pide distinguir "falso" de "no se puede saber".

**Alternativas.**
- Responder "no" cuando una consulta falla (`\+`): descartada porque confunde "no encontré evidencia" con "la evidencia lo descarta".
- Dos modos de búsqueda: `cierto`, solo con reglas y datos, y `amplio`, que agrega lo que no se puede descartar (palanca desde afuera, registro corrupto). Elegida.

**Decisión.**
- `si`: hay un recorrido en modo `cierto`.
- `no_se_puede_saber`: solo lo hay en modo `amplio`.
- `no`: no hay ninguno. Solo sale cuando la evidencia lo descarta: lector con energía y sin registro (la regla 2 garantiza que habría registro), falta de permiso, sensor en 0, módulo lleno, tiempo insuficiente o puerta, módulo o persona inexistente.

Cada "no" explica qué puertas cerraban la región alcanzable.

**Prueba.** Unidad `falso_vs_no_se_sabe` y unidad `evidencia` (toda respuesta trae `ev(Id, Texto)`).

**Responsable.** Juan David Patiño Gómez

---

## 2026-11-28 — C2: búsqueda por caminos simples con poda por la mejor llegada (Prolog)

**Problema.** La estación tiene ciclos (el anillo COM-DOR-LAB-A-LAB-B-GEN-RAD-COM) y la búsqueda tiene que terminar siempre y rápido, también si se agregan puertas.

**Alternativas.**
- Búsqueda sin lista de visitados: descartada porque en el anillo no termina.
- Enumerar todos los caminos simples con `findall` y quedarse con el de llegada más temprana: probada y descartada. Con 4 puertas extra una consulta llegaba al límite de 10 s.
- Caminos simples con lista de visitados, más un acumulador (`assoc`) con la mejor llegada a cada módulo que poda los caminos que no la mejoran. La línea de tiempo se propaga como conjunto de estados, el más temprano por lugar. Elegida.

**Decisión.** Como se puede esperar en un módulo, llegar antes nunca empeora lo que sigue. Por eso la poda no pierde respuestas y alcanzan los caminos simples. La consulta más lenta con puertas extra bajó a unos 2 s, y las 60 pruebas pasaron de 34 s a 12 s, con las mismas respuestas.

**Prueba.** Unidad `terminacion`, sobre todo `con_puertas_extra_todo_termina`.

**Responsable.** Juan David Patiño Gómez

---

## 2026-11-28 — C2: los sensores como asignación por backtracking (Prolog)

**Problema.** Los sensores cuentan personas sin identificarlas. Con GEN = 2 a la 01:30 y Marta e Irene seguras ahí, nadie más pudo estar en GEN, pero eso no sale de mirar a cada persona por separado.

**Alternativas.**
- Usar solo los sensores en 0: descartada porque no detecta el "módulo lleno" (resultado 2 del Anexo A).
- Buscar por backtracking asignaciones de las 6 personas a lugares que cumplan todos los conteos, con el dominio de cada una limitado a donde pudo estar y poda por conteo excedido o personas insuficientes: elegida.

**Decisión.** Los lugares que aparecen en alguna asignación válida son puntos de control de cada persona. La búsqueda corre dentro del límite de tiempo de cada consulta y se memoriza por versión.

**Prueba.** `anexo_a:en_gen_0130_solo_marta_e_irene` y `anexo_a:lp04_en_p7_solo_irene` (Petrov queda descartado porque GEN estaba lleno).

**Responsable.** Juan David Patiño Gómez

---

## 2026-11-28 — C2: P5 se desbloquea en el corte (supuesto, Prolog)

**Problema.** En el corte, GEN perdió la energía y RAD siguió con baterías. P5 une los dos y el enunciado no dice si su lector sigue funcionando.

**Alternativas.**
- P5 sigue bloqueada porque RAD tiene energía (`regla_corte(ambos_modulos)`): descartada como regla por defecto. GEN, uno de sus lados, no tiene energía, y si el lector lo alimenta GEN no podría leer tarjetas.
- Una puerta interna se desbloquea si al menos uno de sus dos módulos pierde la energía (`regla_corte(algun_modulo)`): elegida. Es el mismo criterio conservador que usa C1 para marcar contradicciones.

**Decisión.** Queda como supuesto en la evidencia de cada respuesta que cruza P5 en el corte. Con P5 bloqueada cambian solo esas respuestas, por ejemplo "¿Pudo Petrov ir de RAD a GEN en 3 minutos?" pasa de sí a no (por el anillo son 10 minutos). Los seis resultados del Anexo A no cambian.

**Prueba.** `corte_y_palanca:p5_supuesto_algun_modulo` y `corte_y_palanca:p5_bloqueada_si_se_exige_ambos_modulos`.

**Responsable.** Juan David Patiño Gómez

---

## 2026-11-28 — C2: la palanca de P8 funciona solo desde adentro (supuesto, Prolog)

**Problema.** La regla 4 dice que la palanca abre P8 sin tarjeta y sin registro, pero no dice desde qué lado.

**Alternativas.**
- Que funcione desde los dos lados: descartada porque una palanca de emergencia es para salir, y daría por posible cualquier entrada desde EXT sin evidencia.
- Que funcione solo desde ALM hacia EXT, en cualquier momento: elegida. Como es un supuesto, entrar desde EXT sin registro no se responde "no", sino "no se puede saber".

**Decisión.** Salir por P8 es posible en cualquier momento. Entrar desde EXT sin un registro de tarjeta da `no_se_puede_saber`, con la evidencia "supuesto".

**Prueba.** `corte_y_palanca:palanca_p8_desde_adentro_siempre` y `falso_vs_no_se_sabe:entrar_desde_afuera_sin_registro_no_se_sabe`.

**Responsable.** Juan David Patiño Gómez

---

## 2026-11-28 — C2: tarjetas perdidas y registro corrupto (Prolog)

**Problema.** LP-04 se usó en P7 después de que Petrov la reportara perdida. Además, `2041-06-14T0#:4?:1?,AK-0?,P2,DO` es un registro ilegible.

**Alternativas.**
- Asumir siempre que el titular usó su tarjeta, y descartar el registro corrupto: descartada. Pondría a Petrov en GEN sin evidencia y perdería la duda que abre el corrupto.
- Una tarjeta reportada perdida (C1 la marca `contradictorio`) pudo usarla cualquiera que estuviera en el origen. Una no reportada la usa su titular. El registro corrupto se interpreta por unificación del patrón contra `personal.csv` y `estacion.csv`. Elegida.

**Decisión.** LP-04 no ancla a Petrov. Solo Irene estaba en GEN a las 01:39:47, porque GEN estaba lleno a la 01:30 y nadie entró con registro. El corrupto solo puede ser AK-05 en P2 desde DOR, a una hora 0X:4Y:1Z con energía. Hace que "¿se abrió P2 a las 00:40?" sea `no_se_puede_saber`, pero no alcanza para poner a Kimura en LAB-A, porque no habría podido salir y el sensor de LAB-A marca 0 a la 01:30.

**Prueba.** Unidad `tarjeta_lp04`, `anexo_a:lp04_en_p7_solo_irene`, `falso_vs_no_se_sabe:registro_corrupto_es_no_se_puede_saber` y `falso_vs_no_se_sabe:corrupto_no_basta_para_poner_a_kimura_en_lab_a`.

**Responsable.** Juan David Patiño Gómez

---

## 2026-11-28 — C2: servicio HTTP en el puerto 8070 con límite de tiempo por consulta (Prolog)

**Problema.** C2 tiene que conectarse con el resto sin intervención manual, no colgarse con ninguna consulta y responder igual a consultas simultáneas.

**Alternativas.**
- Que Scala llame a `swipl` por línea de comandos en cada pregunta: descartada porque cada llamada recarga los hechos y recalcula los sensores.
- Un servidor `thread_httpd` con `POST /pregunta`, `POST /evidencia` y `call_with_time_limit` de 5 s por consulta: elegida.

**Decisión.** El puerto es 8070 (Scala usa 8080, Java 8090 y MySQL 3308). Cada respuesta dice su `version`. Una consulta que pasa del límite responde `no_se_puede_saber`. Lo que falta del lado de Scala está en `prolog/NOTAS-EQUIPO.md`.

**Prueba.** `invalidas:limite_de_tiempo`, `determinismo:misma_pregunta_misma_respuesta`, y 40 peticiones simultáneas al servidor que dieron la misma respuesta por pregunta.

**Responsable.** Juan David Patiño Gómez

