:- module(servidor, [
       iniciar/1,
       main/0,
       preguntar/1,
       version_actual/1,
       cargar_version/2,
       pregunta_json/2,
       respuesta_json/5
   ]).
:- encoding(utf8).

/** <module> C2 como servicio HTTP

    POST /pregunta    {"texto": "¿Quién pudo estar en ALM entre 01:40 y 02:15?"}
                      {"tipo": "donde_pudo_estar", "persona": "irene", "hora": "01:30"}
                      o el texto plano de la pregunta (Content-Type text/plain).
                      Campo opcional "version" para responder con una versión
                      anterior de la evidencia.
    POST /evidencia   arreglo JSON con los eventos de C1 (14 campos). Genera
                      una versión nueva de los hechos y la deja como actual.
    GET  /version     versión actual y versiones cargadas.
    GET  /salud       {"estado": "ok"}.

Puerto por defecto 8070 (no choca con Scala 8080, Java 8090 ni MySQL
3308); se cambia con la variable de entorno C2_PUERTO.

Cada versión de la evidencia es un módulo ev_<version> que no cambia
después de cargarse: la misma pregunta con la misma versión da siempre
la misma respuesta. El servidor solo guarda en disco cuál es la actual
(hechos/actual.txt); la lógica no tiene estado.
*/

:- use_module(library(http/thread_httpd)).
:- use_module(library(http/http_dispatch)).
:- use_module(library(http/http_json)).
:- use_module(library(http/http_client)).
:- if(exists_source(library(json))).
:- use_module(library(json)).
:- else.
:- use_module(library(http/json)).
:- endif.
:- use_module(library(lists)).
:- use_module(library(apply)).
:- use_module(library(filesex)).
:- use_module(library(utf8)).
:- use_module(generar_hechos, [generar/5]).
:- use_module(preguntas).
:- use_module(parser).
:- use_module(sensores, []).

:- http_handler(root(pregunta), atender_pregunta, [methods([post])]).
:- http_handler(root(evidencia), atender_evidencia, [methods([post])]).
:- http_handler(root(version), atender_version, [methods([get])]).
:- http_handler(root(salud), atender_salud, [methods([get])]).

limite_segundos(5).

% --- Rutas y versiones ---------------------------------------------------------

dir_c2(D) :-
    module_property(servidor, file(F)),
    file_directory_name(F, D).

dir_hechos(D) :- dir_c2(C), directory_file_path(C, hechos, D).

dir_referencias(D) :-
    (   getenv('C2_REFERENCIAS', D0) -> D = D0
    ;   dir_c2(C), directory_file_path(C, '../haskell/datos', D)
    ).

%!  version_actual(-Modulo)
version_actual(M) :-
    dir_hechos(D),
    directory_file_path(D, 'actual.txt', F),
    exists_file(F),
    read_file_to_string(F, S, [encoding(utf8)]),
    split_string(S, "\n", "\r ", [A|_]), A \== "",
    atom_string(M, A),
    cargar_version(M, _).

%!  cargar_version(+Modulo, -Version)
%   Carga hechos/<Modulo>.pl si no estaba cargado.
cargar_version(M, V) :-
    (   current_module(M), catch(M:version_evidencia(V), _, fail)
    ->  true
    ;   dir_hechos(D),
        atom_concat(M, '.pl', B),
        directory_file_path(D, B, F),
        exists_file(F),
        load_files(F, [if(not_loaded), silent(true)]),
        M:version_evidencia(V),
        % Calcula una vez los puntos de control de los sensores (tabla
        % compartida entre hilos) para que la primera pregunta sea rápida.
        ignore(catch(sensores:puntos_control(M, _), _, true))
    ).

modulo_de_version(V, M) :-
    atom_concat(ev_, V, M),
    cargar_version(M, V).

versiones(Vs) :-
    dir_hechos(D),
    (   exists_directory(D)
    ->  directory_files(D, Fs),
        findall(V, ( member(F, Fs), atom_concat(ev_, R, F), file_name_extension(V, pl, R) ), Vs0),
        sort(Vs0, Vs)
    ;   Vs = []
    ).

% --- Servidor ----------------------------------------------------------------

main :-
    (   getenv('C2_PUERTO', P0), atom_number(P0, P) -> true ; P = 8070 ),
    iniciar(P),
    thread_get_message(_).

iniciar(Puerto) :-
    (   version_actual(M)
    ->  M:version_evidencia(V),
        format(user_error, "C2 escuchando en http://localhost:~w (evidencia ~w)~n", [Puerto, V])
    ;   format(user_error, "C2 escuchando en http://localhost:~w (sin evidencia: genere los hechos)~n", [Puerto])
    ),
    http_server(http_dispatch, [port(Puerto), workers(8)]).

atender_salud(_) :- reply_json_dict(_{estado: ok}).

atender_version(_) :-
    versiones(Vs),
    (   version_actual(M) -> M:version_evidencia(V) ; V = null ),
    reply_json_dict(_{actual: V, versiones: Vs}).

atender_pregunta(Request) :-
    catch(leer_pregunta(Request, Pregunta, Texto, VersionPedida), E,
          ( Pregunta = no_entendida("", "el cuerpo de la petición no es JSON ni texto válido"),
            Texto = null, VersionPedida = null, print_message(warning, E) )),
    (   elegir_version(VersionPedida, M, Error)
    ->  (   var(Error)
        ->  limite_segundos(L),
            responder_con_limite(M, Pregunta, L, R, Info),
            M:version_evidencia(V),
            respuesta_json(V, Texto, Pregunta, R-Info, Dict),
            responder_json(Dict)
        ;   reply_json_dict(Error, [status(404)])
        )
    ;   reply_json_dict(_{valor: no_se_puede_saber,
                          resumen: "No se puede saber: C2 todavía no tiene evidencia cargada.",
                          evidencia: [_{id: sistema, explicacion: "no hay hechos generados (corra run.sh hechos)"}]},
                        [status(503)])
    ).

elegir_version(null, M, _) :- !, version_actual(M).
elegir_version(V0, M, Error) :-
    atom_string(V, V0),
    (   modulo_de_version(V, M) -> true
    ;   version_actual(M),
        format(string(T), "la versión ~w de la evidencia no existe en C2", [V]),
        Error = _{valor: no_se_puede_saber, resumen: T,
                  evidencia: [_{id: sistema, explicacion: T}]}
    ).

leer_pregunta(Request, Pregunta, Texto, Version) :-
    (   memberchk(content_type(CT), Request), sub_atom(CT, 0, _, _, 'application/json')
    ->  http_read_json_dict(Request, D, [value_string_as(string)]),
        ( get_dict(version, D, Version0) -> Version = Version0 ; Version = null ),
        pregunta_json(D, Pregunta),
        ( get_dict(texto, D, Texto) -> true ; Texto = null )
    ;   leer_texto_utf8(Request, Datos),
        Texto = Datos, Version = null,
        pregunta_texto(Datos, Pregunta)
    ).

% El cuerpo en texto se lee siempre como UTF-8 (aunque no traiga charset).
leer_texto_utf8(Request, Texto) :-
    memberchk(input(In), Request),
    set_stream(In, encoding(octet)),
    (   memberchk(content_length(Len), Request) -> true ; Len = inf ),
    leer_bytes(In, Len, Bytes),
    phrase(utf8_codes(Codes), Bytes),
    string_codes(Texto, Codes).

leer_bytes(_, 0, []) :- !.
leer_bytes(In, N, Bs) :-
    get_byte(In, B),
    (   B < 0
    ->  Bs = []
    ;   Bs = [B|Bs1],
        ( N == inf -> N1 = inf ; N1 is N - 1 ),
        leer_bytes(In, N1, Bs1)
    ).

%!  pregunta_json(+Dict, -Pregunta)
%   {"texto": ...} pasa por el parser; {"tipo": ...} se arma con sus campos.
pregunta_json(D, P) :-
    get_dict(texto, D, T), !,
    pregunta_texto(T, P).
pregunta_json(D, P) :-
    get_dict(tipo, D, Tipo0), atom_string(Tipo, Tipo0),
    campos(Tipo, Campos), !,
    (   maplist(campo_json(D), Campos, Args)
    ->  P =.. [Tipo|Args]
    ;   atomic_list_concat(Campos, ', ', L),
        format(string(M), "faltan campos para ~w (se esperan: ~w)", [Tipo, L]),
        P = no_entendida(Tipo0, M)
    ).
pregunta_json(D, no_entendida(T, "falta \"texto\" o un \"tipo\" conocido")) :-
    with_output_to(string(T), json_write_dict(current_output, D, [width(0)])).

campos(quien_pudo_estar,     [lugar, desde, hasta]).
campos(donde_pudo_estar,     [persona, hora]).
campos(pudo_estar,           [persona, lugar, desde, hasta]).
campos(recorrido_en,         [persona, origen, destino, minutos]).
campos(recorrido_entre,      [persona, origen, hora_salida, destino, hora_llegada]).
campos(cruzar,               [persona, origen, destino, hora]).
campos(quien_uso_tarjeta,    [tarjeta]).
campos(quien_uso_tarjeta_en, [tarjeta, puerta]).
campos(quien_uso_registro,   [registro]).
campos(puerta_abierta,       [puerta, desde, hasta]).
campos(fuera_de_modulos,     [hora]).

% "hora" sirve como desde y hasta a la vez.
campo_json(D, C, V) :- get_dict(C, D, V), !.
campo_json(D, C, V) :- memberchk(C, [desde, hasta]), get_dict(hora, D, V).

%!  respuesta_json(+Version, +Texto, +Pregunta, +Respuesta-Info, -Dict)
respuesta_json(V, Texto, Pregunta, respuesta(Valor, Evid)-info(Resumen, Detalle), Dict) :-
    maplist(ev_json, Evid, EvJ),
    maplist(detalle_json, Detalle, DetJ),
    format(string(PT), "~q", [Pregunta]),
    Dict = _{version: V, texto: Texto, pregunta: PT, valor: Valor,
             resumen: Resumen, evidencia: EvJ, detalle: DetJ}.

%   Respuesta en UTF-8 explícito, sin depender de la codificación del hilo.
responder_json(Dict) :-
    format("Content-type: application/json; charset=UTF-8~n~n"),
    current_output(Out), set_stream(Out, encoding(utf8)),
    json_write_dict(Out, Dict, [width(0)]).

ev_json(ev(Id, T), _{id: Id, explicacion: T}).
detalle_json(S-respuesta(V, E), _{sujeto: S, valor: V, evidencia: EJ}) :-
    maplist(ev_json, E, EJ).

% --- Evidencia nueva -------------------------------------------------------------

atender_evidencia(Request) :-
    catch(( http_read_json_dict(Request, Eventos, [value_string_as(string)]),
            is_list(Eventos) ), _, fail),
    !,
    with_mutex(c2_evidencia, nueva_version(Eventos, M, V)),
    length(Eventos, N),
    reply_json_dict(_{version: V, modulo: M, eventos: N}, [status(201)]).
atender_evidencia(_) :-
    reply_json_dict(_{error: "se espera un arreglo JSON con los eventos de C1"}, [status(400)]).

nueva_version(Eventos, M, V) :-
    dir_hechos(D), make_directory_path(D),
    directory_file_path(D, 'entrada.json', FJ),
    setup_call_cleanup(open(FJ, write, S, [encoding(utf8)]),
                       json_write_dict(S, Eventos, [width(0)]),
                       close(S)),
    dir_referencias(R),
    generar(FJ, R, D, [], M),
    cargar_version(M, V).

% --- Línea de comandos ------------------------------------------------------------

%!  preguntar(+Texto)
%   Responde una pregunta en texto y la imprime (para probar sin HTTP).
preguntar(Texto) :-
    (   version_actual(M)
    ->  pregunta_texto(Texto, P),
        limite_segundos(L),
        responder_con_limite(M, P, L, R, Info),
        M:version_evidencia(V),
        respuesta_json(V, Texto, P, R-Info, Dict),
        catch(set_stream(user_output, encoding(utf8)), _, true),
        json_write_dict(user_output, Dict, [width(100)]), nl
    ;   format(user_error, "No hay hechos generados; corra run.sh hechos~n", [])
    ).
