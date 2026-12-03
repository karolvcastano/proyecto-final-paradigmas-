# Halley-7 — Informe de sustentación

## Introducción

Halley-7 es un sistema forense que ayuda a reconstruir lo ocurrido en la estación durante la noche del 14 de junio de 2041. El caso combina registros de tarjetas, sensores, radio y bitácora. Como algunas fuentes contienen registros incompletos, duplicados o contradictorios, el sistema conserva la evidencia y explica qué conclusiones permiten sacar los datos.

## Objetivos

- Integrar los archivos del caso en un formato común y ordenarlos en una línea de tiempo.
- Incorporar lecturas en vivo y conservar el historial de la evidencia y sus correcciones.
- Responder preguntas sobre personas, lugares y recorridos con la evidencia que sustenta cada respuesta.
- Reunir la línea de tiempo, las anomalías y las respuestas para presentar el caso.

## Cómo hicimos el sistema

Dividimos el sistema en cuatro componentes. Acordamos un contrato de **14 campos por evento** para que todos interpretaran la evidencia de la misma forma.

| Componente | Qué hace en el sistema |
| --- | --- |
| **Haskell** | Lee los ocho archivos del Anexo A, normaliza horas e identidades y genera **75 eventos** en JSON. Marca las anomalías para que queden visibles al revisar el caso. |
| **Java** | Valida las lecturas en vivo y las guarda en una cola en disco. Si Scala está temporalmente fuera de servicio, conserva las lecturas pendientes y vuelve a intentar el envío. |
| **Scala y MySQL** | Custodian los eventos con hashes encadenados. Una corrección agrega un registro y conserva el original. Scala envía la evidencia vigente a Prolog y reenvía las preguntas de los investigadores. |
| **Prolog** | Combina hechos y reglas sobre la estación. Devuelve `si`, `no` o `no_se_puede_saber` y cita la evidencia que respalda la respuesta. |

## Demostración

Desde la raíz de `main`, con Docker abierto, ejecutamos `./run-todo.sh --conservar-datos --sin-simulador`. Al enviar «¿Dónde estaba Irene a la 01:30?» a `POST /pregunta` de Scala, con la evidencia original Prolog concluye que estaba en **GEN**. La respuesta muestra la versión de la evidencia y las pistas con las que llegó a esa conclusión. Para mostrar la recepción en vivo, podemos enviar una lectura a Java y seguir su identificador hasta la custodia.
