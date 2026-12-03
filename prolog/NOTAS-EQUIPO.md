# Notas de C2 para acordar con el equipo

C2 no modifica `haskell/`, `java/` ni `scala/`. Estas son las cosas que dependen de esas partes, con una propuesta para cada una.

## 1. C1: sin UTF-8 salen 76 eventos, no 75

Si la consola no está en UTF-8 (en Windows, sin `chcp 65001`), `runghc Main.hs datos salida.json` produce **76 eventos**, y tres de ellos cambian:

- El encabezado de `bitacora.txt` ("BITÁCORA DEL JEFE…") sale como un evento `corrupto` más (`bitacora-00001`), y se corre la numeración de los demás.
- `tarjetas-00008` (LP-04 en P7) **no** sale `contradictorio`, porque no se reconoce el reporte de pérdida de la bitácora.
- `radio-00001` y `radio-00005` pierden `modulo = RAD`, porque no se reconoce "aquí radio".

Con UTF-8 salen 75 eventos y los tres casos quedan bien. Para C2 cambia el resultado de LP-04: sin el `contradictorio` se asumiría que Petrov usó su propia tarjeta.

- **Lo que hace C2:** `prolog/run.sh` y `run.bat` corren C1 con la consola en UTF-8 y avisan si el conteo no es 75.
- **Para Haskell:** fijar la codificación dentro de `Main.hs` (`hSetEncoding` en los handles de lectura y escritura, o `setLocaleEncoding utf8`), para que no dependa de la consola.
- **Para Scala:** el README de Scala dice "Probar con el JSON completo de Haskell (76 eventos cargados sin rechazos)". Ese JSON es el generado sin UTF-8. Conviene repetir la prueba con el de 75 eventos.

## 2. Cómo le llega a C2 la evidencia nueva (C3 → C5 → C2)

Hoy Java (C3) reenvía cada lectura a `POST /evidencia` de Scala, y Scala la custodia. C2 necesita el **conjunto completo** de eventos con sus 14 campos para generar una versión nueva de los hechos. Pero `GET /evidencia` de Scala solo devuelve `id` y `hash`.

**Falta en Scala** una de estas dos opciones:

- **A (preferida): empujar.** En `Custodia`, el `alRegistrar` (hoy `consultas.alRegistrar`) también hace `POST http://localhost:8070/evidencia` con el arreglo completo de eventos vigentes, en el formato de C1. C2 responde `201 {"version", "modulo", "eventos"}`, y Scala guarda la pareja (versión de la custodia N ↔ versión de C2).
- **B: traer.** Agregar un `GET /evidencia?completo=1` que devuelva los eventos con sus 14 campos (las correcciones reemplazando al original). C2 lo consultaría y llamaría a su propio `POST /evidencia`.

C2 ya tiene `POST /evidencia`. Con la opción A no hace falta nada más del lado de Prolog.

## 3. Cómo le pasa C4 las preguntas a C2

`GET /consulta` de Scala cuenta eventos por tipo y persona. Las preguntas del enunciado (quién pudo estar, dónde, recorridos, tarjetas) las responde C2 en `POST /pregunta`.

**Propuesta:** C4 reenvía la pregunta tal cual a `http://localhost:8070/pregunta`, en JSON con `texto`, o con `tipo` y sus campos (ver `prolog/README.md`, sección 8). Luego guarda la respuesta junto con su `version`.

- **Reconstruir una respuesta pasada:** C5 vuelve a preguntar con `"version": "<hash>"`. Cada versión de C2 es inmutable, así que la respuesta es la misma.
- **Suscripciones:** cuando llega evidencia nueva (punto 2), C4 vuelve a preguntar con la versión nueva y compara `valor` y `evidencia` para avisar si la respuesta cambió.
- **Consultas simultáneas:** C2 no tiene estado compartido entre peticiones (usa 8 hilos de `thread_httpd`), así que no hace falta coordinar del lado de Scala.

Esto es un endpoint nuevo en Scala (por ejemplo `POST /pregunta` que haga de proxy). No lo agregué: queda para acordarlo con quien lleva Scala.

## 4. Puertos

C2 usa **8070**, que no choca con Scala (8080), Java (8090) ni MySQL (3308). Se cambia con la variable de entorno `C2_PUERTO`.

## 5. Lecturas en vivo (C3)

Para que una lectura en vivo sirva en C2 basta con que llegue con los 14 campos del contrato de C1. C2 calcula la precisión de la hora con `ts_original`:
- con segundos o epoch, es un instante;
- `HH:MM`, vale para todo el minuto;
- con `precision_temporal=` en `motivo`, sigue esa marca.

La duda de `linea_original` que ya señaló C1 (sección 8 de su README) no afecta a C2.
