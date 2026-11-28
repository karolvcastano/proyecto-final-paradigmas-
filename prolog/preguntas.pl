:- module(preguntas, [
       responder/3,
       responder/4,
       responder_con_limite/5,
       resolver_persona/3,
       resolver_lugar/3,
       ventana_hora/3
   ]).
:- encoding(utf8).

/** <module> Preguntas sobre la noche

Toda pregunta termina en respuesta(Valor, Evidencia), con Valor en
si | no | no_se_puede_saber y Evidencia una lista de ev(Id, Explicación),
donde Id es un evento de C1, un archivo de referencia, "enunciado" (una
regla), "supuesto", "sensores", "recorrido" o "contraste".

Preguntas (los argumentos son textos; se validan aquí):

  - quien_pudo_estar(Lugar, Desde, Hasta)
  - donde_pudo_estar(Persona, Hora)
  - pudo_estar(Persona, Lugar, Desde, Hasta)
  - recorrido_en(Persona, Origen, Destino, Minutos)
  - recorrido_entre(Persona, Origen, HoraSalida, Destino, HoraLlegada)
  - cruzar(Persona, Origen, Destino, Hora)
  - quien_uso_tarjeta(Tarjeta)
  - quien_uso_tarjeta_en(Tarjeta, Puerta)
  - quien_uso_registro(IdRegistro)
  - puerta_abierta(Puerta, Desde, Hasta)
  - fuera_de_modulos(Hora)
  - no_entendida(Texto, Motivo)

Una hora HH:MM vale para todo ese minuto; HH:MM:SS es un instante; la
palabra "corte" como hora es el intervalo del corte de energía.
"Entre H1 y H2" va del inicio de H1 al final de H2.

"no" solo sale cuando la evidencia lo descarta; la ausencia de un
registro solo cuenta donde una regla garantiza que habría registro
(puerta con lector y con energía). Nunca se usa \+ sobre lo que la
evidencia no cubre para responder "no".
*/

:- use_module(library(lists)).
:- use_module(library(apply)).
:- use_module(library(pairs)).
:- use_module(library(time)).
:- use_module(estacion).
:- use_module(recorridos).
:- use_module(sensores).

:- discontiguous resolver/4.

%!  responder_con_limite(+Ev, +Pregunta, +Segundos, -Respuesta, -Info)
%   Ninguna pregunta queda sin respuesta: si se pasa del límite o falla
%   algo inesperado, la respuesta es no_se_puede_saber y dice por qué.
responder_con_limite(Ev, Pregunta, Segundos, Respuesta, Info) :-
    catch(call_with_time_limit(Segundos, responder(Ev, Pregunta, Respuesta, Info)),
          Error, true),
    (   var(Error)
    ->  true
    ;   Error == time_limit_exceeded
    ->  format(string(T), "la consulta superó el límite de ~w s; no se afirma nada", [Segundos]),
        Respuesta = respuesta(no_se_puede_saber, [ev(sistema, T)]),
        Info = info("No se puede saber: la consulta tardó demasiado.", [])
    ;   message_to_codes(Error, T),
        Respuesta = respuesta(no_se_puede_saber, [ev(sistema, T)]),
        Info = info("No se puede saber: hubo un error al responder.", [])
    ).

message_to_codes(Error, T) :-
    format(string(T), "error interno al responder: ~q", [Error]).

responder(Ev, Pregunta, Respuesta) :-
    responder(Ev, Pregunta, Respuesta, _).

%!  responder(+Ev, +Pregunta, -Respuesta, -Info)
%   Info = info(Resumen, Detalle); Detalle = [Sujeto-respuesta(V, E)].
responder(Ev, Pregunta, Respuesta, Info) :-
    (   validar(Ev, Pregunta, Interna)
    ->  (   Interna = error(V, Ev0, Txt)
        ->  Respuesta = respuesta(V, Ev0), Info = info(Txt, [])
        ;   once(resolver(Ev, Interna, Respuesta, Info))
        )
    ;   Respuesta = respuesta(no_se_puede_saber, [ev(sistema, "la pregunta no tiene una forma conocida")]),
        Info = info("No entendí la pregunta.", [])
    ).

% --- Validación ------------------------------------------------------------

validar(_, no_entendida(Texto, Motivo), error(no_se_puede_saber, [ev(sistema, T)], R)) :- !,
    format(string(T), "no entendí \"~w\": ~w", [Texto, Motivo]),
    format(string(R), "No se puede saber: no entendí la pregunta (~w).", [Motivo]).
validar(Ev, Pregunta, Interna) :-
    Pregunta =.. [Tipo|Args],
    tipo_args(Tipo, Clases),
    length(Clases, N), length(Args, N),
    validar_args(Ev, Clases, Args, Vals),
    (   memberchk(error(V, E, R), Vals)
    ->  Interna = error(V, E, R)
    ;   Interna =.. [Tipo|Vals]
    ).

tipo_args(quien_pudo_estar,  [lugar, desde, hasta]).
tipo_args(donde_pudo_estar,  [persona, hora]).
tipo_args(pudo_estar,        [persona, lugar, desde, hasta]).
tipo_args(recorrido_en,      [persona, lugar, lugar, minutos]).
tipo_args(recorrido_entre,   [persona, lugar, desde, lugar, hasta]).
tipo_args(cruzar,            [persona, lugar, lugar, hora]).
tipo_args(quien_uso_tarjeta, [tarjeta]).
tipo_args(quien_uso_tarjeta_en, [tarjeta, puerta]).
tipo_args(quien_uso_registro,[registro]).
tipo_args(puerta_abierta,    [puerta, desde, hasta]).
tipo_args(fuera_de_modulos,  [hora]).

validar_args(_, [], [], []).
validar_args(Ev, [C|Cs], [A|As], [V|Vs]) :-
    validar_arg(Ev, C, A, V),
    validar_args(Ev, Cs, As, Vs).

validar_arg(Ev, persona, A, V) :- !,
    resolver_persona(Ev, A, R), resultado_arg(R, V).
validar_arg(Ev, lugar, A, V) :- !,
    resolver_lugar(Ev, A, R), resultado_arg(R, V).
validar_arg(Ev, puerta, A, V) :- !,
    resolver_puerta(Ev, A, R), resultado_arg(R, V).
validar_arg(Ev, tarjeta, A, V) :- !,
    resolver_persona(Ev, A, R), resultado_arg(R, V).
validar_arg(_, registro, A, V) :- !,
    texto_norm(A, T), atom_string(V, T).
validar_arg(_, minutos, A, V) :- !,
    (   number(A) -> N = A
    ;   catch(number_string(N, A), _, fail) -> true
    ;   N = invalido
    ),
    (   number(N), N >= 0
    ->  V = N
    ;   format(string(T), "\"~w\" no es una cantidad de minutos", [A]),
        V = error(no_se_puede_saber, [ev(sistema, T)], "No se puede saber: los minutos no son un número válido.")
    ).
validar_arg(Ev, Clase, A, V) :-
    memberchk(Clase, [desde, hasta, hora]),
    (   ( ventana_corte(Ev, A, I, F) ; ventana_hora(A, I, F) )
    ->  ( Clase == desde -> V = I ; Clase == hasta -> V = F ; V = I-F )
    ;   format(string(T), "\"~w\" no es una hora válida (use HH:MM o HH:MM:SS, de 00:00 a 23:59)", [A]),
        V = error(no_se_puede_saber, [ev(sistema, T)], "No se puede saber: la hora no es válida.")
    ).

resultado_arg(ok(X), X).
resultado_arg(error(V, E, R), error(V, E, R)).

%   "corte": desde el primer corte de energía hasta que vuelve.
ventana_corte(Ev, A, I, F) :-
    texto_norm(A, "corte"),
    aggregate_all(min(T), ( Ev:evento(Id, _, _, energia_corte, _, _, _, _, _, _, _, _, valido, _),
                            Ev:ventana(Id, T, _) ), I),
    number(I),
    aggregate_all(min(T), ( Ev:evento(Id, _, _, energia_restablecido, _, _, _, _, _, _, _, _, valido, _),
                            Ev:ventana(Id, T, _), T > I ), F0),
    ( number(F0) -> F is F0 - 1 ; F = 86399 ).

%!  ventana_hora(+Texto, -Ini, -Fin)
%   "01:30" -> todo el minuto; "01:30:15" -> ese instante. Acepta ':' y '.'.
ventana_hora(A, I, F) :-
    number(A), !, I is round(A), F = I.
ventana_hora(A, I, F) :-
    texto_norm(A, T),
    split_string(T, ":.", "", Partes),
    maplist([S, N]>>( S \== "", string_length(S, L), L =< 2, number_string(N, S), integer(N) ), Partes, Ns),
    (   Ns = [H, M], H >= 0, H =< 23, M >= 0, M =< 59
    ->  I is H*3600 + M*60, F is I + 59
    ;   Ns = [H, M, S], H >= 0, H =< 23, M >= 0, M =< 59, S >= 0, S =< 59
    ->  I is H*3600 + M*60 + S, F = I
    ).

texto_norm(A, T) :-
    (   atom(A) -> atom_string(A, S0) ; string(A) -> S0 = A ; term_string(A, S0) ),
    normalize_space(string(S1), S0),
    string_lower(S1, S2),
    sin_tildes(S2, T).

sin_tildes(S, T) :-
    string_chars(S, Cs),
    maplist([C, D]>>( tilde(C, D0) -> D = D0 ; D = C ), Cs, Ds),
    string_chars(T, Ds).

tilde('á', a). tilde('é', e). tilde('í', i). tilde('ó', o). tilde('ú', u).
tilde('ü', u). tilde('Á', a). tilde('É', e). tilde('Í', i). tilde('Ó', o). tilde('Ú', u).

%!  resolver_persona(+Ev, +Texto, -R)
%   Código (IV-07), nombre (irene), apellido (Valcárcel) o nombre
%   completo, sin importar mayúsculas ni tildes. R = ok(X) | error(...).
resolver_persona(Ev, A, R) :-
    texto_norm(A, T),
    findall(X, nombra(Ev, T, X), Xs0), sort(Xs0, Xs),
    (   Xs = [X]
    ->  R = ok(X)
    ;   Xs = []
    ->  format(string(E), "no hay ninguna persona \"~w\" en personal.csv (se puede usar código, nombre o apellido)", [A]),
        format(string(Rs), "No: \"~w\" no es nadie de la estación.", [A]),
        R = error(no, [ev('personal.csv', E)], Rs)
    ;   atomic_list_concat(Xs, ', ', L),
        format(string(E), "\"~w\" puede ser cualquiera de: ~w", [A, L]),
        format(string(Rs), "No se puede saber: \"~w\" nombra a más de una persona.", [A]),
        R = error(no_se_puede_saber, [ev('personal.csv', E)], Rs)
    ).

nombra(Ev, T, X) :-
    Ev:persona(X, Nombre, _),
    (   atom_string(X, SX), string_lower(SX, T)
    ;   texto_norm(Nombre, NT), NT == T
    ;   texto_norm(Nombre, NT), split_string(NT, " ", "", Ps), memberchk(T, Ps)
    ).

%!  resolver_lugar(+Ev, +Texto, -R)
resolver_lugar(Ev, A, R) :-
    texto_norm(A, T0),
    (   sinonimo(T0, L0) -> true ; string_upper(T0, U), atom_string(L0, U) ),
    (   L0 == 'LAB_A' -> L = 'LAB-A' ; L0 == 'LAB_B' -> L = 'LAB-B' ; L = L0 ),
    (   lugar(Ev, L)
    ->  R = ok(L)
    ;   findall(M, lugar(Ev, M), Ms), atomic_list_concat(Ms, ', ', LM),
        format(string(E), "no existe el módulo \"~w\"; los lugares son: ~w", [A, LM]),
        format(string(Rs), "No: \"~w\" no es un módulo de la estación.", [A]),
        R = error(no, [ev('estacion.csv', E)], Rs)
    ).

sinonimo("comedor", 'COM').       sinonimo("dormitorios", 'DOR').
sinonimo("dormitorio", 'DOR').    sinonimo("laboratorio a", 'LAB-A').
sinonimo("lab a", 'LAB-A').       sinonimo("laboratorio b", 'LAB-B').
sinonimo("lab b", 'LAB-B').       sinonimo("generadores", 'GEN').
sinonimo("generador", 'GEN').     sinonimo("radio", 'RAD').
sinonimo("almacen", 'ALM').       sinonimo("exterior", 'EXT').
sinonimo("afuera", 'EXT').        sinonimo("fuera", 'EXT').

resolver_puerta(Ev, A, R) :-
    texto_norm(A, T), string_upper(T, U), atom_string(P, U),
    (   Ev:puerta(P, _, _, _)
    ->  R = ok(P)
    ;   format(string(E), "no existe la puerta \"~w\" en estacion.csv", [A]),
        format(string(Rs), "No: la puerta \"~w\" no existe.", [A]),
        R = error(no, [ev('estacion.csv', E)], Rs)
    ).

% --- Resolución ---------------------------------------------------------------

control(Ev, X, Extra) :-
    puntos_control(Ev, PP),
    (   memberchk(X-Extra, PP) -> true ; Extra = [] ).

personas(Ev, Xs) :-
    findall(X, persona_c2(Ev, X), Xs0), sort(Xs0, Xs).

%   Valor de conjunto: si alguno es si; si no, no_se_puede_saber si
%   alguno lo es; si todos son no, no.
valor_conjunto(Rs, V) :-
    (   memberchk(_-respuesta(si, _), Rs) -> V = si
    ;   memberchk(_-respuesta(no_se_puede_saber, _), Rs) -> V = no_se_puede_saber
    ;   V = no
    ).

sujetos(Rs, Valor, Nombres) :-
    findall(S, member(S-respuesta(Valor, _), Rs), Nombres).

evid_de(Rs, Valores, Evid) :-
    findall(E, ( member(_-respuesta(V, Es), Rs), memberchk(V, Valores), member(E, Es) ), E0),
    list_to_set(E0, Evid).

lista_texto([], "nadie") :- !.
lista_texto(L, T) :- atomic_list_concat(L, ', ', A), atom_string(A, T).

resolver(Ev, quien_pudo_estar(L, I, F), respuesta(V, Evid), info(Resumen, Rs)) :-
    personas(Ev, Xs),
    findall(X-respuesta(VX, EX),
            ( member(X, Xs), control(Ev, X, Extra),
              posible(Ev, X, Extra, item(en(L), I, F, []), VX, EX0, _),
              con_contraste(Ev, X, I, F, EX0, EX) ),
            Rs),
    valor_conjunto(Rs, V),
    evid_de(Rs, [V], Evid),
    sujetos(Rs, si, Si), sujetos(Rs, no_se_puede_saber, Nsps), sujetos(Rs, no, No),
    intervalo_texto(I, F, Int),
    maplist(lista_texto, [Si, Nsps, No], [TS, TN, TNo]),
    format(string(Resumen), "En ~w ~w pudieron estar: ~w. No se puede saber: ~w. Descartados: ~w.",
           [L, Int, TS, TN, TNo]).

resolver(Ev, donde_pudo_estar(X, I-F), respuesta(V, Evid), info(Resumen, Rs)) :-
    control(Ev, X, Extra),
    lugares(Ev, Ls),
    findall(LT-respuesta(VL, EL),
            ( member(L, Ls), posible(Ev, X, Extra, item(L, I, F, []), VL, EL, _),
              lugar_texto(L, LT) ),
            Rs),
    valor_conjunto(Rs, V),
    sujetos(Rs, si, Si), sujetos(Rs, no_se_puede_saber, Nsps),
    intervalo_texto(I, F, Int),
    (   Si = [Unico], Nsps = []
    ->  evid_de(Rs, [si], EvSi), evid_de(Rs, [no], EvNo0),
        exclude([ev(recorrido, T)]>>sub_string(T, 0, _, _, "desde "), EvNo0, EvNo),
        (   member(ev(recorrido, TR), EvNo0), sub_string(TR, 0, _, _, "desde ") -> EvR = [ev(recorrido, TR)] ; EvR = [] ),
        sujetos(Rs, no, NoL), lista_texto(NoL, TNoL),
        format(string(TDesc), "descartados: ~w", [TNoL]),
        append([EvSi, EvR, EvNo, [ev(recorrido, TDesc)]], Evid00), list_to_set(Evid00, Evid0),
        format(string(Resumen), "~w estaba con certeza en ~w ~w: es el único lugar que la evidencia permite.", [X, Unico, Int])
    ;   evid_de(Rs, [si, no_se_puede_saber], Evid0),
        maplist(lista_texto, [Si, Nsps], [TS, TN]),
        format(string(Resumen), "~w ~w pudo estar en: ~w. No se puede saber si en: ~w.", [X, Int, TS, TN])
    ),
    con_contraste(Ev, X, I, F, Evid0, Evid).

resolver(Ev, pudo_estar(X, L, I, F), respuesta(V, Evid), info(Resumen, [])) :-
    control(Ev, X, Extra),
    posible(Ev, X, Extra, item(en(L), I, F, []), V, Evid0, _),
    con_contraste(Ev, X, I, F, Evid0, Evid),
    intervalo_texto(I, F, Int),
    format(string(Accion), "estar en ~w ~w", [L, Int]),
    frase(V, X, Accion, Resumen).

resolver(Ev, recorrido_en(X, A, B, Min), R, Info) :-
    pasillo(D),
    (   distancia(Ev, A, B, N), N * D > Min * 60
    ->  T is N * D // 60,
        format(string(E1), "el camino más corto de ~w a ~w cruza ~d pasillo(s) y cada uno toma 2 minutos: ~d minutos, más que ~w", [A, B, N, T, Min]),
        R = respuesta(no, [ev('estacion.csv', E1), ev(enunciado, "recorrer el pasillo entre dos módulos conectados toma 2 minutos (regla 1)")]),
        format(string(Res), "No: ~w no puede ir de ~w a ~w en ~w minutos; se necesitan al menos ~d.", [X, A, B, Min, T]),
        Info = info(Res, [])
    ;   control(Ev, X, Extra),
        candidatos_salida(Ev, X, Extra, Ts),
        Seg is round(Min * 60),
        recorrido_en_tiempos(Ev, X, Extra, A, B, Seg, Ts, R, Info)
    ).

resolver(Ev, recorrido_entre(X, A, I, B, F), respuesta(V, Evid), info(Resumen, [])) :-
    control(Ev, X, Extra),
    posible(Ev, X, Extra, [item(en(A), I, F, []), item(en(B), I, F, [])], V, Evid, _),
    intervalo_texto(I, F, Int),
    format(string(Accion), "ir de ~w a ~w ~w", [A, B, Int]),
    frase(V, X, Accion, Resumen).

resolver(Ev, cruzar(X, A, B, I-F), respuesta(V, Evid), info(Resumen, [])) :-
    (   conecta(Ev, P, A, B, _)
    ->  pasillo(D), I2 is I + D, F2 is F + D,
        control(Ev, X, Extra),
        posible(Ev, X, Extra, [item(en(A), I, F, []), item(en(B), I2, F2, [])], V, Evid0, _),
        findall(ev(Id, T),
                ( cruce(Ev, Id, Tar, P, A, B, TR, Est), I - 60 =< TR, TR =< F + 60,
                  hora_texto(TR, H),
                  format(string(T), "el lector de ~w registra a la tarjeta ~w a las ~w: ~w", [P, Tar, H, Est]) ),
                EvR),
        append(Evid0, EvR, Evid1), list_to_set(Evid1, Evid),
        intervalo_texto(I, F, Int),
        format(string(Accion), "pasar de ~w a ~w por ~w ~w", [A, B, P, Int]),
        frase(V, X, Accion, Resumen)
    ;   format(string(T), "ninguna puerta une ~w y ~w directamente", [A, B]),
        V = no, Evid = [ev('estacion.csv', T)],
        format(string(Resumen), "No: ~w y ~w no tienen una puerta en común.", [A, B])
    ).

resolver(Ev, quien_uso_registro(Id), R, Info) :-
    uso_registro(Ev, Id, R, Info).

resolver(Ev, quien_uso_tarjeta(Tar), R, Info) :-
    uso_tarjeta(Ev, Tar, _, R, Info).
resolver(Ev, quien_uso_tarjeta_en(Tar, P), R, Info) :-
    uso_tarjeta(Ev, Tar, P, R, Info).

uso_tarjeta(Ev, Tar, P, respuesta(V, Evid), info(Resumen, Rs)) :-
    findall(T-Id, ( cruce(Ev, Id, Tar, P, _, _, T, _) ), Ps0), keysort(Ps0, Ps),
    (   Ps == []
    ->  V = no, ( var(P) -> PT = "" ; format(string(PT), " en ~w", [P]) ),
        format(string(E), "no hay ningún registro de la tarjeta ~w~w en tarjetas.csv", [Tar, PT]),
        Evid = [ev('tarjetas.csv', E)], Rs = [],
        format(string(Resumen), "No: no hay registros de la tarjeta ~w~w.", [Tar, PT])
    ;   findall(Id-R1-Txt, ( member(_-Id, Ps), uso_registro(Ev, Id, R1, info(Txt, _)) ), Rs0),
        findall(Id-R1, member(Id-R1-_, Rs0), Rs),
        findall(Txt, member(_-_-Txt, Rs0), Txts),
        valor_conjunto(Rs, V),
        evid_de(Rs, [si, no_se_puede_saber, no], Evid),
        atomic_list_concat(Txts, ' ', A), atom_string(A, Resumen)
    ).

resolver(Ev, puerta_abierta(P, I, F), R, Info) :-
    puerta_abierta(Ev, P, I, F, R, Info).

resolver(Ev, fuera_de_modulos(I-F), R, Info) :-
    fuera(Ev, I, F, R, Info).

frase(si, X, Accion, R) :- format(string(R), "Sí: ~w pudo ~w.", [X, Accion]).
frase(no, X, Accion, R) :- format(string(R), "No: ~w no pudo ~w.", [X, Accion]).
frase(no_se_puede_saber, X, Accion, R) :-
    format(string(R), "No se puede saber si ~w pudo ~w: solo es posible aceptando algo que la evidencia no confirma.", [X, Accion]).

% --- Recorridos --------------------------------------------------------

%!  distancia(+Ev, +A, +B, -N)
%   Mínimo de pasillos entre A y B por caminos simples.
distancia(_, A, A, 0) :- !.
distancia(Ev, A, B, N) :-
    aggregate_all(min(L), ( camino_simple(Ev, A, B, [A], C), length(C, L) ), N),
    number(N).

camino_simple(Ev, A, B, Vis, [P]) :- conecta(Ev, P, A, B, _), \+ memberchk(B, Vis).
camino_simple(Ev, A, B, Vis, [P|Ps]) :-
    conecta(Ev, P, A, N, _), N \== B, \+ memberchk(N, Vis),
    camino_simple(Ev, N, B, [N|Vis], Ps).

%   Instantes de salida que vale la pena probar: entre dos de ellos no
%   cambia ninguna regla (registros, corte, anclas, sensores).
candidatos_salida(Ev, X, Extra, Ts) :-
    pasillo(D),
    anclas(Ev, X, Anclas),
    findall(T, ( member(item(_, I, F, _), Anclas), member(T, [I, F])
               ; cruce(Ev, _, _, _, _, _, T0, _), member(T, [T0, T0 + D])
               ; Ev:evento(Id, _, _, Tipo, _, _, _, _, _, _, _, _, valido, _),
                 memberchk(Tipo, [energia_corte, energia_restablecido]),
                 Ev:ventana(Id, T, _)
               ; member(item(opciones(Ops), _, _, _), Extra), member(op(_, T, _, _), Ops)
               ; T = 0 ),
            Ts0),
    findall(T, ( member(T0, Ts0), T is T0, T >= 0, T < 86400 ), Ts1),
    sort(Ts1, Ts).

recorrido_en_tiempos(Ev, X, Extra, A, B, Seg, Ts, respuesta(V, Evid), info(Resumen, [])) :-
    (   member(T, Ts), Lim is T + Seg,
        posible(Ev, X, Extra, [item(en(A), T, T, []), item(en(B), T, Lim, [])], si, Evid, _)
    ->  V = si, hora_texto(T, H), Min is Seg // 60,
        format(string(Resumen), "Sí: ~w pudo ir de ~w a ~w en ~w minutos; por ejemplo saliendo a las ~w.", [X, A, B, Min, H])
    ;   member(T, Ts), Lim is T + Seg,
        posible(Ev, X, Extra, [item(en(A), T, T, []), item(en(B), T, Lim, [])], no_se_puede_saber, Evid, _)
    ->  V = no_se_puede_saber, hora_texto(T, H),
        format(string(Resumen), "No se puede saber: solo saliendo a las ~w y aceptando algo que la evidencia no confirma.", [H])
    ;   V = no,
        (   member(T, Ts), posible_valor(Ev, X, Extra, item(en(A), T, T, []), si)
        ->  Lim is T + Seg,
            posible(Ev, X, Extra, [item(en(A), T, T, []), item(en(B), T, Lim, [])], no, Evid0, _),
            hora_texto(T, H),
            format(string(T1), "se probaron todas las horas de salida en las que cambia alguna regla o dato; por ejemplo desde ~w a las ~w", [A, H]),
            Evid = [ev(recorrido, T1)|Evid0]
        ;   format(string(T1), "~w no pudo estar en ~w en ningún momento según la evidencia", [X, A]),
            Evid = [ev(recorrido, T1)]
        ),
        Min is Seg // 60,
        format(string(Resumen), "No: en ningún momento de la noche ~w pudo ir de ~w a ~w en ~w minutos.", [X, A, B, Min])
    ).

% --- Quién usó un registro -----------------------------------------------

uso_registro(Ev, Id, R, Info) :-
    (   cruce(Ev, Id, Tar, P, A, B, T, Est)
    ->  uso_cruce(Ev, Id, Tar, P, A, B, T, Est, R, Info)
    ;   registro_corrupto(Ev, Id, Tars, P, A, B, _)
    ->  lista_texto(Tars, TT),
        format(string(E), "registro corrupto: la tarjeta solo puede ser ~w (única en personal.csv que encaja con el patrón), en ~w de ~w a ~w; la hora y el resultado no se pueden leer", [TT, P, A, B]),
        R = respuesta(no_se_puede_saber, [ev(Id, E), ev('personal.csv', "códigos de tarjeta usados para completar el patrón")]),
        format(string(Res), "No se puede saber: ~w está corrupto; solo puede ser la tarjeta ~w en ~w, pero no se sabe cuándo ni si abrió.", [Id, TT, P]),
        Info = info(Res, [])
    ;   Ev:evento(Id, _, _, tarjeta, _, _, _, _, _, _, _, _, duplicado, Motivo)
    ->  format(string(E), "es un duplicado y no es otro movimiento: ~w", [Motivo]),
        R = respuesta(no_se_puede_saber, [ev(Id, E)]),
        Info = info("No se puede saber por sí mismo: es un duplicado; pregunte por el registro original.", [])
    ;   format(string(E), "no existe el registro de tarjeta \"~w\"", [Id]),
        R = respuesta(no, [ev('tarjetas.csv', E)]),
        format(string(Res), "No: no hay ningún registro ~w.", [Id]),
        Info = info(Res, [])
    ).

uso_cruce(Ev, Id, Tar, P, A, B, T, Est, respuesta(V, Evid), info(Resumen, Rs)) :-
    hora_texto(T, H),
    format(string(E0), "la tarjeta ~w en ~w de ~w a ~w a las ~w (~w): quien la usó estaba en ~w a esa hora", [Tar, P, A, B, H, Est, A]),
    (   tarjeta_perdida(Ev, Tar, EvP)
    ->  personas(Ev, Xs),
        findall(X-respuesta(VX, EX),
                ( member(X, Xs), control(Ev, X, Extra),
                  posible(Ev, X, [excluir(Id)|Extra], item(en(A), T, T, []), VX, EX, _) ),
                Rs),
        valor_conjunto(Rs, V),
        evid_de(Rs, [si, no_se_puede_saber, no], Ev1),
        append([[ev(Id, E0)], EvP, Ev1], Ev2), list_to_set(Ev2, Evid),
        sujetos(Rs, si, Si), sujetos(Rs, no_se_puede_saber, Ns), sujetos(Rs, no, No),
        maplist(lista_texto, [Si, Ns, No], [TS, TN, TNo]),
        (   Si = [Solo], Ns = []
        ->  format(string(Resumen), "~w: la tarjeta ~w estaba reportada perdida y solo pudo usarla ~w. Descartados: ~w.", [Id, Tar, Solo, TNo])
        ;   format(string(Resumen), "~w: la tarjeta ~w estaba reportada perdida; pudieron usarla: ~w. No se puede saber: ~w. Descartados: ~w.", [Id, Tar, TS, TN, TNo])
        )
    ;   control(Ev, Tar, Extra),
        posible(Ev, Tar, [excluir(Id)|Extra], item(en(A), T, T, []), VT, EvT, _),
        (   VT == si
        ->  V = si, Rs = [Tar-respuesta(si, EvT)],
            append([[ev(Id, E0)], EvT, [ev(supuesto, "una tarjeta que no fue reportada perdida la usa su titular")]], Ev2),
            format(string(Resumen), "~w: la usó su titular ~w (estaba en ~w y la tarjeta no fue reportada perdida).", [Id, Tar, A])
        ;   V = no_se_puede_saber, Rs = [Tar-respuesta(VT, EvT)],
            append([[ev(Id, E0)], EvT, [ev(recorrido, "el titular no pudo estar en el origen: la evidencia se contradice y la tarjeta pudo usarla otra persona")]], Ev2),
            format(string(Resumen), "No se puede saber: el titular ~w no pudo estar en ~w a las ~w; la evidencia se contradice.", [Tar, A, H])
        ),
        list_to_set(Ev2, Evid)
    ).

% --- Puertas -------------------------------------------------------------

puerta_abierta(Ev, P, I, F, respuesta(V, Evid), info(Resumen, [])) :-
    intervalo_texto(I, F, Int),
    findall(E, razon_apertura(Ev, P, I, F, E), Razones0),
    append(Razones0, Razones),
    indicios(Ev, P, I, F, Indicios, TxtIndicio),
    (   Razones \== []
    ->  V = si, append(Razones, Indicios, Evid0),
        format(string(Resumen), "Sí: ~w pudo abrirse ~w.~w", [P, Int, TxtIndicio])
    ;   razon_incierta(Ev, P, I, F, EvI)
    ->  V = no_se_puede_saber, append(EvI, Indicios, Evid0),
        format(string(Resumen), "No se puede saber si ~w se abrió ~w: hay un registro ilegible que pudo ser de esa puerta.", [P, Int])
    ;   V = no, Ev:puerta(P, A, B, _),
        format(string(T1), "~w tiene lector y solo abre a tarjetas autorizadas (regla 2)", [P]),
        format(string(T2), "no hay ningún registro en ~w ~w; con energía el lector registra toda apertura", [P, Int]),
        findall(ev(Id, TD), ( cruce(Ev, Id, Tar, P, _, _, TR, denegado), I =< TR, TR =< F,
                              format(string(TD), "intento denegado de la tarjeta ~w: la puerta no abrió", [Tar]) ), EvD),
        format(string(T3), "había energía en ~w y ~w ~w", [A, B, Int]),
        append([[ev('estacion.csv', T1), ev('energia.json', T3), ev('tarjetas.csv', T2)], EvD, Indicios], Evid0),
        format(string(Resumen), "No: ~w no se abrió ~w.", [P, Int])
    ),
    list_to_set(Evid0, Evid).

razon_apertura(Ev, P, _, _, [ev('estacion.csv', T)]) :-
    Ev:puerta(P, _, _, no),
    format(string(T), "~w no tiene lector: se abre sin tarjeta en cualquier momento", [P]).
razon_apertura(Ev, P, I, F, [ev(Id, T)]) :-
    cruce(Ev, Id, Tar, P, A, B, TR, Est), Est \== denegado, I =< TR, TR =< F,
    hora_texto(TR, H),
    format(string(T), "registro de la tarjeta ~w en ~w de ~w a ~w a las ~w", [Tar, P, A, B, H]).
razon_apertura(Ev, P, I, F, Evid) :-
    puerta_en_corte(Ev, P, CI, CF, Evid), CI =< F, I < CF.
razon_apertura(Ev, P, _, _, [ev(enunciado, T), ev(supuesto, S)]) :-
    Ev:puerta(P, A, B, _), ( A == 'EXT' ; B == 'EXT' ),
    format(string(T), "~w tiene una palanca de emergencia que la abre sin tarjeta y sin dejar registro (regla 4)", [P]),
    S = "se asume que la palanca solo funciona desde adentro".

razon_incierta(Ev, P, I, F, [ev(Id, T)]) :-
    registro_corrupto(Ev, Id, Tars, P, A, _, _),
    member(X, Tars),
    paso(Ev, amplio, X, P, A, _, I, F, _, [ev(Id, _)]), !,
    format(string(T), "registro corrupto de ~w que pudo ocurrir en este intervalo", [P]).

%!  indicios(+Ev, +P, +I, +F, -Evid, -Texto)
%   Para una puerta al exterior: caídas fuertes (>= 5 °C entre lecturas
%   seguidas) de la temperatura del módulo con el exterior más frío, y
%   testimonios sobre la puerta exterior.
indicios(Ev, P, I, F, Evid, Txt) :-
    (   Ev:puerta(P, M, 'EXT', _) -> true ; Ev:puerta(P, 'EXT', M, _) ),
    !,
    temperaturas(Ev, M, TM), temperaturas(Ev, 'EXT', TE),
    findall(c(T1, C1, Id1, T2, C2, Id2),
            ( nextto(T1-C1-Id1, T2-C2-Id2, TM), C1 - C2 >= 5,
              T2 >= I, T1 =< F,
              member(T2-CE-_, TE), CE < C2 ),
            Caidas),
    (   Caidas = [c(Ta, Ca, _, _, _, _)|_]
    ->  last(Caidas, c(_, _, _, Tb, Cb, _)),
        member(Tb-CE-IdE, TE),
        hora_texto(Ta, HA), hora_texto(Tb, HB),
        format(string(T0), "~w bajó de ~w a ~w °C entre ~w y ~w con el exterior a ~w °C: indicio de que ~w se abrió", [M, Ca, Cb, HA, HB, CE, P]),
        findall(ev(Id, TT), ( member(T-C-Id, TM), T >= Ta, T =< Tb, hora_texto(T, HT),
                              format(string(TT), "temperatura de ~w a las ~w: ~w °C", [M, HT, C]) ), EvC),
        format(string(TE1), "temperatura exterior a las ~w: ~w °C", [HB, CE]),
        append([[ev('temperatura.csv', T0)], EvC, [ev(IdE, TE1)]], Ev1),
        format(string(Txt), " Hay un indicio de que se abrió: ~w bajó de ~w a ~w °C entre ~w y ~w con el exterior a ~w °C.", [M, Ca, Cb, HA, HB, CE])
    ;   Ev1 = [], Txt = ""
    ),
    findall(ev(Id, TT),
            ( Ev:evento(Id, _, _, Tipo, _, _, _, _, _, _, _, _, valido, Mot),
              memberchk(Tipo, [radio, bitacora]),
              sub_string(Mot, _, _, _, "puerta exterior"),
              texto_libre(Mot, Libre),
              format(string(TT), "testimonio sobre la puerta exterior (se contrasta, no prueba quién): ~w", [Libre]) ),
            EvT),
    append(Ev1, EvT, Evid).
indicios(_, _, _, _, [], "").

temperaturas(Ev, M, L) :-
    findall(T-C-Id, ( Ev:evento(Id, _, _, temperatura, _, _, _, M, _, _, _, C, valido, _),
                      Ev:ventana(Id, T, _) ), L0),
    msort(L0, L).

texto_libre(Mot, Libre) :-
    (   member(Marca, ["Transcripcion: ", "Nota bitacora: "]),
        sub_string(Mot, B, L, _, Marca)
    ->  B1 is B + L, sub_string(Mot, B1, _, 0, Libre)
    ;   Libre = Mot
    ).

%   Lo que otras personas dicen de X cerca de esa hora: solo contraste.
con_contraste(Ev, X, I, F, Evid0, Evid) :-
    format(string(Marca), "-> ~w", [X]),
    findall(ev(Id, T),
            ( Ev:evento(Id, _, _, Tipo, _, _, Autor, _, _, _, _, _, valido, Mot),
              memberchk(Tipo, [radio, bitacora]), Autor \== X,
              sub_string(Mot, _, _, _, "Menciones resueltas"),
              sub_string(Mot, _, _, _, Marca),
              Ev:ventana(Id, TI, _), TI >= I - 5400, TI =< F + 5400,
              texto_libre(Mot, Libre),
              format(string(T), "contraste: ~w habla de ~w (no se usa como hecho): ~w", [Autor, X, Libre]) ),
            EvC),
    append(Evid0, EvC, Evid1),
    list_to_set(Evid1, Evid).

% --- Fuera de los módulos con sensor ---------------------------------------------

fuera(Ev, I, F, respuesta(V, Evid), info(Resumen, Rs)) :-
    lecturas(Ev, Ls),
    (   member(lectura(LI, LF, Conteos), Ls), LI =< F, I =< LF
    ->  personas(Ev, Xs), length(Xs, NP),
        aggregate_all(sum(N), member(_-N-_, Conteos), Total),
        hora_texto(LI, HI), hora_texto(LF, HF),
        findall(ev(Id, T), ( member(M-N-Id, Conteos),
                             format(string(T), "sensor de ~w: ~d persona(s)", [M, N]) ), EvS),
        format(string(TP), "personal.csv lista ~d personas en la estación", [NP]),
        format(string(TPre), "presencia.csv solo trae HH.MM: la lectura vale para algún instante entre ~w y ~w", [HI, HF]),
        puntos_control(Ev, PP),
        findall(X-respuesta(VX, EX),
                ( member(X, Xs), memberchk(X-Items, PP),
                  fuera_persona(X, LI, Items, VX, EX) ),
                Rs),
        findall(S-X-LT, ( member(X-Items, PP), member(item(opciones(Ops), LI, _, _), Items),
                          member(op(L, S, _, _), Ops), fuera_lugar(L),
                          lugar_texto(L, LT) ), Fuera0),
        sort(Fuera0, Fuera),
        findall(T, ( member(S-_-_, Fuera), hora_texto(S, H),
                     findall(XT, ( member(S-X1-LT1, Fuera), format(atom(XT), "~w en ~w", [X1, LT1]) ), XL),
                     atomic_list_concat(XL, '; ', XA),
                     format(string(T), "a las ~w pudo estar fuera: ~w", [H, XA]) ), PorInstante0),
        sort(PorInstante0, PorInstante),
        findall(ev(sensores, T), member(T, PorInstante), EvI),
        (   Total < NP
        ->  V = si,
            format(string(T0), "los sensores cuentan ~d de ~d personas: al menos una estaba fuera de los módulos con sensor (en un pasillo o en el exterior)", [Total, NP])
        ;   V = no,
            format(string(T0), "los sensores cuentan ~d de ~d personas: no falta nadie", [Total, NP])
        ),
        append([[ev(sensores, T0), ev('personal.csv', TP), ev('presencia.csv', TPre)], EvS, EvI], Evid),
        sujetos(Rs, si, Si), lista_texto(Si, TS), valor_fuera(V, VF),
        format(string(Resumen), "~w ~w. Pudo ser: ~w. Quién depende del instante exacto dentro del minuto.", [VF, T0, TS])
    ;   intervalo_texto(I, F, Int),
        format(string(T), "no hay lecturas de presencia ~w; los sensores solo leen a la 01:30 y a las 02:20 y no funcionan sin energía (regla 5)", [Int]),
        V = no_se_puede_saber, Evid = [ev('presencia.csv', T)], Rs = [],
        format(string(Resumen), "No se puede saber: no hay conteo de los sensores ~w.", [Int])
    ).

fuera_persona(X, LI, Items, V, [ev(sensores, T)]) :-
    (   member(item(opciones(Ops), LI, _, _), Items),
        findall(LT, ( member(op(L, _, _, _), Ops), fuera_lugar(L), lugar_texto(L, LT) ), LTs0),
        sort(LTs0, LTs), LTs \== []
    ->  V = si, atomic_list_concat(LTs, ', ', A),
        format(string(T), "~w pudo estar fuera de los módulos con sensor: ~w", [X, A])
    ;   V = no,
        format(string(T), "con los conteos, ~w estaba dentro de un módulo con sensor", [X])
    ).

fuera_lugar(pasillo(_)).
fuera_lugar(en('EXT')).

valor_fuera(si, "Sí:") :- !.
valor_fuera(no, "No:").
