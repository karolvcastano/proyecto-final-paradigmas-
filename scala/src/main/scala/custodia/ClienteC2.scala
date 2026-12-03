package custodia

import java.net.URI
import java.net.http.{HttpClient, HttpRequest, HttpResponse}
import java.nio.charset.StandardCharsets
import java.time.Duration

// Habla con C2 (Prolog). Solo transporta: no interpreta preguntas ni decide nada.
final class ClienteC2(base: String = ClienteC2.porDefecto):
  private val cliente = HttpClient.newBuilder().connectTimeout(Duration.ofSeconds(5)).build()

  // Reenvía la pregunta tal como llegó y devuelve el estado y la respuesta de C2.
  def pregunta(cuerpo: String, contentType: String): (Int, String) =
    val req = HttpRequest.newBuilder(URI.create(s"$base/pregunta"))
      .timeout(Duration.ofSeconds(15))
      .header("Content-Type", contentType)
      .POST(HttpRequest.BodyPublishers.ofString(cuerpo, StandardCharsets.UTF_8))
      .build()
    val resp = cliente.send(req, HttpResponse.BodyHandlers.ofString(StandardCharsets.UTF_8))
    (resp.statusCode, resp.body)

  // C2 reconstruye la evidencia a partir de todo lo que recibe, así que se le envía la vigente completa.
  def cargarEvidencia(eventos: List[Evento]): Unit =
    val cuerpo = eventos.map(Hash.canonico).mkString("[", ",", "]")
    val req = HttpRequest.newBuilder(URI.create(s"$base/evidencia"))
      .timeout(Duration.ofSeconds(60))
      .header("Content-Type", "application/json; charset=utf-8")
      .POST(HttpRequest.BodyPublishers.ofString(cuerpo, StandardCharsets.UTF_8))
      .build()
    val resp = cliente.send(req, HttpResponse.BodyHandlers.ofString(StandardCharsets.UTF_8))
    if resp.statusCode != 201 then
      throw RuntimeException(s"C2 respondió ${resp.statusCode}: ${resp.body}")

object ClienteC2:
  def porDefecto: String = sys.env.getOrElse("C2_URL", "http://localhost:8070")
