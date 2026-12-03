package custodia

class VigentesSpec extends munit.FunSuite:

  private def evento(id: String, valor: Option[Double]): Evento =
    Evento(id, "c1", 1, "tarjeta", None, None, None, None, None, None, None, valor, "valido", None)

  test("la versión vigente es la última de cada id, en orden de llegada") {
    val registros = List(
      Registro(evento("a", Some(1.0)), "h1"),
      Registro(evento("b", Some(2.0)), "h2"),
      Registro(evento("a", Some(9.0)), "h3")
    )
    val vigentes = Vigentes.de(registros)
    assertEquals(vigentes.map(_.id), List("a", "b"))
    assertEquals(vigentes.head.valor, Some(9.0))
  }
