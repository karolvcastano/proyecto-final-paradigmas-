package custodia

// La evidencia vigente: de cada id, su última versión. El orden es el de la primera aparición.
object Vigentes:
  def de(registros: List[Registro]): List[Evento] =
    val ultimo = registros.foldLeft(Map.empty[String, Evento])((m, r) => m.updated(r.evento.id, r.evento))
    registros.map(_.evento.id).distinct.map(ultimo)
