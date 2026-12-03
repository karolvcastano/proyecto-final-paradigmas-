:- module(sensores, [
       lecturas/2,
       instantes/4,
       lugares/2,
       dominio/5,
       asignaciones_validas/4,
       puntos_control/2
   ]).
:- encoding(utf8).

/** <module> Sensores de presencia

Los sensores cuentan personas por módulo sin identificarlas (regla 5).
Una lectura de presencia.csv solo trae HH.MM, así que vale para algún
instante de ese minuto (la misma precisión que C1 marca en la bitácora).
Todas las filas de una misma hora son una sola lectura de la estación.

Para cada lectura se buscan, por backtracking, las asignaciones de las
personas a lugares que cumplen todos los conteos. El dominio de cada
persona son solo los lugares donde pudo estar según sus anclas, y la
búsqueda poda en cuanto un módulo se pasa de su conteo o ya no quedan
personas para completar los que faltan. Los lugares que aparecen en
alguna asignación válida se vuelven "puntos de control" de la persona.
*/

:- use_module(library(lists)).
:- use_module(library(apply)).
:- use_module(library(pairs)).
:- use_module(library(assoc)).
:- use_module(estacion).
:- use_module(recorridos).

:- table puntos_control/2 as shared.

%!  lecturas(+Ev, -Lecturas)
%   Lecturas = [lectura(Ini, Fin, Conteos)], Conteos = [M-N-Id].
lecturas(Ev, Lecturas) :-
    findall(Ini-Fin-(M-N-Id),
            ( Ev:evento(Id, _, _, presencia, _, _, _, M, _, _, _, V, valido, _),
              number(V), M \== '*', N is round(V),
              Ev:ventana(Id, Ini, Fin) ),
            Filas),
    findall(Ini-Fin, member(Ini-Fin-_, Filas), Vs0), sort(Vs0, Vs),
    findall(lectura(Ini, Fin, Cs),
            ( member(Ini-Fin, Vs),
              findall(C, member(Ini-Fin-C, Filas), Cs0), msort(Cs0, Cs) ),
            Lecturas).

%!  instantes(+Ev, +Ini, +Fin, -Ss)
%   Instantes del minuto de la lectura en los que alguien cambia de
%   lugar por un registro (sale de un módulo o llega a otro). Entre esos
%   instantes nadie cambia por registro, así que basta revisarlos.
instantes(Ev, Ini, Fin, Ss) :-
    pasillo(D),
    findall(S, ( S = Ini
               ; cruce(Ev, _, _, _, _, _, T, Est), Est \== denegado,
                 ( S is T + 1 ; S is T + D ),
                 Ini =< S, S =< Fin ),
            Ss0),
    sort(Ss0, Ss).

lugares(Ev, Ls) :-
    findall(en(L), lugar(Ev, L), L1),
    findall(pasillo(P), Ev:puerta(P, _, _, _), L2),
    append(L1, L2, Ls).

%!  dominio(+Ev, +X, +S, -Ops)
%   Lugares donde X pudo estar en el instante S según sus anclas, con
%   su nivel (cierto o amplio).
dominio(Ev, X, S, Ops, Lugares) :-
    findall(L-Nivel,
            ( member(L, Lugares),
              posible_valor(Ev, X, [], item(L, S, S, []), V),
              nivel(V, Nivel) ),
            Ops).

nivel(si, cierto).
nivel(no_se_puede_saber, amplio).

%!  asignaciones_validas(+Ev, +Lectura, +Dominios, -Validas)
%   Dominios = [X-[L-Nivel]] para un instante. Validas = [X-L-Nivel]
%   para cada lugar de X que aparece en alguna asignación que cumple
%   los conteos (Nivel cierto si existe una con solo opciones ciertas).
asignaciones_validas(_, Conteos, Dominios, Validas) :-
    list_to_assoc_conteos(Conteos, Meta),
    findall(X-L-Nivel,
            ( member(X-Dom, Dominios),
              member(L-_, Dom),
              (   asignar_con(X, L, cierto, Dominios, Meta) -> Nivel = cierto
              ;   asignar_con(X, L, amplio, Dominios, Meta) -> Nivel = amplio
              ) ),
            Validas).

list_to_assoc_conteos(Conteos, Meta) :-
    findall(M-N, member(M-N-_, Conteos), Pares),
    list_to_assoc(Pares, Meta).

asignar_con(X, L, Modo, Dominios, Meta) :-
    maplist(fijar(X, L, Modo), Dominios, Doms),
    empty_assoc(Cuenta0),
    asignar(Doms, Meta, Cuenta0).

fijar(X, L, Modo, Y-Dom, Ops) :-
    (   X == Y
    ->  memberchk(L-N, Dom), admite(Modo, N), Ops = [L]
    ;   findall(L1, ( member(L1-N1, Dom), admite(Modo, N1) ), Ops)
    ).

admite(amplio, _).
admite(cierto, cierto).

%   Backtracking con poda: un módulo no puede pasar de su conteo y las
%   personas que quedan deben alcanzar para completar los que faltan.
asignar([], Meta, Cuenta) :-
    forall(gen_assoc(M, Meta, N), cuenta(Cuenta, M, N)).
asignar([Ops|Resto], Meta, Cuenta) :-
    faltan(Meta, Cuenta, Faltan),
    length([Ops|Resto], Quedan),
    Faltan =< Quedan,
    member(L, Ops),
    sumar(L, Meta, Cuenta, Cuenta1),
    asignar(Resto, Meta, Cuenta1).

sumar(en(M), Meta, C0, C1) :-
    get_assoc(M, Meta, Max), !,
    cuenta(C0, M, N0), N is N0 + 1, N =< Max,
    put_assoc(M, C0, N, C1).
sumar(_, _, C, C).

cuenta(C, M, N) :- ( get_assoc(M, C, N0) -> N = N0 ; N = 0 ).

faltan(Meta, Cuenta, F) :-
    aggregate_all(sum(D), ( gen_assoc(M, Meta, N), cuenta(Cuenta, M, K), D is N - K ), F).

%!  puntos_control(+Ev, -PorPersona)
%   PorPersona = [X-Items]: un ítem opciones(...) por cada lectura en la
%   que los conteos se pueden cumplir.
puntos_control(Ev, PorPersona) :-
    findall(X, persona_c2(Ev, X), Xs),
    lugares(Ev, Lugares),
    lecturas(Ev, Lecturas),
    findall(Lec-Validas,
            ( member(Lec, Lecturas),
              Lec = lectura(Ini, Fin, Conteos),
              instantes(Ev, Ini, Fin, Ss),
              findall(S-Vs,
                      ( member(S, Ss),
                        findall(X-Dom, ( member(X, Xs), dominio(Ev, X, S, Dom, Lugares) ), Doms),
                        asignaciones_validas(Ev, Conteos, Doms, Vs),
                        Vs \== [] ),
                      Validas) ),
            PorLectura),
    findall(X-Items,
            ( member(X, Xs),
              findall(Item, ( member(Lec-Validas, PorLectura),
                              item_control(X, Lec, Validas, Item) ),
                      Items) ),
            PorPersona).

item_control(X, lectura(Ini, Fin, Conteos), Validas, item(opciones(Ops), Ini, Fin, EvC)) :-
    findall(op(L, S, Nivel, [ev(sensores, T)]),
            ( member(S-Vs, Validas), member(X-L-Nivel, Vs),
              lugar_texto(L, LT), hora_texto(S, H),
              format(string(T), "con los conteos de los sensores, ~w pudo estar en ~w a las ~w", [X, LT, H]) ),
            Ops),
    Ops \== [],
    hora_texto(Ini, HI), hora_texto(Fin, HF),
    findall(ev(Id, T),
            ( member(M-N-Id, Conteos),
              format(string(T), "sensor de ~w: ~d persona(s) en algún instante entre ~w y ~w (presencia.csv solo trae HH.MM: la lectura vale para todo el minuto)", [M, N, HI, HF]) ),
            EvC).
