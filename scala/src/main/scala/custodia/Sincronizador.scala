package custodia

import java.util.concurrent.Executors

// Mantiene a C2 al día: cada vez que entra evidencia (alta o corrección) le envía la vigente completa.
// Corre en un hilo aparte para no frenar el registro. Si C2 todavía no está arriba, reintenta.
final class Sincronizador(repo: EvidenciaRepo, c2: ClienteC2):
  private val hilo = Executors.newSingleThreadExecutor()

  def alCambiar(): Unit =
    hilo.execute(() => sincronizar())

  private def sincronizar(): Unit =
    var intentos = 0
    var enviado = false
    while !enviado && intentos < Sincronizador.MaximoIntentos do
      try
        c2.cargarEvidencia(Vigentes.de(repo.todos))
        enviado = true
      catch
        case e: Exception =>
          intentos += 1
          System.err.println(s"No se pudo enviar la evidencia a C2 (intento $intentos): ${e.getMessage}")
          Thread.sleep(2000)

object Sincronizador:
  val MaximoIntentos = 30
