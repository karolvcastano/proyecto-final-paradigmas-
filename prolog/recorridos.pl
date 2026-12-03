:- module(recorridos, [
       anclas/3,
       llegada/9,
       posible/7,
       posible_valor/5,
       lugar_texto/2
   ]).
:- encoding(utf8).

/** <module> Dónde pudo estar cada persona

Una persona tiene una línea de tiempo de "anclas": lugares donde la
evidencia la pone, cada uno con una ventana [Ini, Fin]. Preguntar si X
pudo estar en un lugar es insertar ese lugar como un ancla más y ver si
existe un recorrido que pase por todas en orden.

El recorrido entre dos anclas se calcula con el tiempo mínimo de llegada
sobre caminos SIMPLES (lista de visitados). Como se puede esperar en
cualquier módulo, volver a pasar por un módulo nunca hace llegar antes;
por eso basta con caminos simples y la búsqueda termina aunque la
estación tenga ciclos (el anillo COM-DOR-LAB-A-LAB-B-GEN-RAD-COM).
*/

:- use_module(library(lists)).
:- use_module(library(apply)).
:- use_module(library(pairs)).
:- use_module(library(assoc)).
:- use_module(estacion).

:- table anclas/3.

% --- Anclas ----------------------------------------------------------------

%!  anclas(+Ev, +X, -Items)
%   Items = [item(en(Lugar), Ini, Fin, Evidencia)], ordenados por Ini.
%   Vienen de los registros de la tarjeta propia (si no fue reportada
%   perdida) y de lo que X dice de sí mismo con módulo (radio, bitácora).
anclas(Ev, X, Items) :-
    findall(Ini-item(L, Ini, Fin, E), ancla(Ev, X, L, Ini, Fin, E), Pares),
    keysort(Pares, Ordenados),
    pairs_values(Ordenados, Items).

ancla(Ev, X, en(A), T, T, [ev(Id, Txt)]) :-
    cruce(Ev, Id, X, P, A, B, T, Estado),
    \+ tarjeta_perdida(Ev, X, _),
    hora_texto(T, H),
    (   Estado == denegado
    ->  format(string(Txt), "~w intenta ~w de ~w a ~w a las ~w y el lector lo deniega: sigue en ~w", [X, P, A, B, H, A])
    ;   format(string(Txt), "~w sale de ~w por ~w a las ~w (el registro marca la salida)", [X, A, P, H])
    ).
ancla(Ev, X, en(B), T2, T2, [ev(Id, Txt)]) :-
    cruce(Ev, Id, X, P, A, B, T, valido),
    \+ tarjeta_perdida(Ev, X, _),
    pasillo(D), T2 is T + D,
    hora_texto(T2, H),
    format(string(Txt), "~w llega a ~w a las ~w: sale de ~w por ~w y el pasillo toma 2 minutos", [X, B, H, A, P]).
ancla(Ev, X, en(M), Ini, Fin, [ev(Id, Txt)]) :-
    Ev:evento(Id, _, _, Tipo, _, _, X, M, _, _, _, _, valido, _),
    memberchk(Tipo, [radio, bitacora]), M \== null,
    Ev:ventana(Id, Ini, Fin),
    intervalo_texto(Ini, Fin, Int),
    format(string(Txt), "~w dice de sí mismo que está en ~w (~w ~w)", [X, M, Tipo, Int]).

% --- Tiempo mínimo de llegada ----------------------------------------------

%!  llegada(+Ev, +Modo, +X, +A, +E, +B, +Limite, -Llegada, -Evidencia)
%   X está en A desde E. Llegada es el primer instante en que puede estar
%   en B sin pasar de Limite.
%
%   Búsqueda en profundidad por caminos simples (lista de visitados) con
%   poda: Mejores es un assoc Módulo -> Tiempo-Evidencia que se pasa como
%   acumulador (no es estado global). Un camino que llega a un módulo no
%   antes que lo ya conocido se abandona, porque esperar nunca empeora la
%   llegada. Termina aunque haya ciclos: cada rama visita cada módulo una
%   sola vez y hay finitos módulos.
llegada(_, _, _, A, E, A, Lim, E, []) :- !, E =< Lim.
llegada(Ev, Modo, X, A, E, B, Lim, Arr, Evid) :-
    empty_assoc(M0),
    put_assoc(A, M0, E-[], M1),
    explorar(Ev, Modo, X, A, E, Lim, [A], [], M1, M),
    get_assoc(B, M, Arr-Evid0),
    reverse(Evid0, EvidR), append(EvidR, Evid).

%!  mejores_llegadas(+Ev, +Modo, +X, +A, +E, +Limite, -Pares)
%   Pares = [Módulo-Llegada] alcanzables desde A antes de Limite.
mejores_llegadas(Ev, Modo, X, A, E, Lim, Pares) :-
    empty_assoc(M0),
    put_assoc(A, M0, E-[], M1),
    explorar(Ev, Modo, X, A, E, Lim, [A], [], M1, M),
    findall(N-T, gen_assoc(N, M, T-_), Pares).

explorar(Ev, Modo, X, A, E, Lim, Vis, Camino, M0, M) :-
    pasillo(D), TMax is Lim - D,
    findall(paso(P, N, Tau, EvP), mejor_paso(Ev, Modo, X, A, E, TMax, P, N, Tau, EvP), Pasos),
    foldl(seguir(Ev, Modo, X, A, Lim, Vis, Camino), Pasos, M0, M).

seguir(Ev, Modo, X, A, Lim, Vis, Camino, paso(P, N, Tau, EvP), M0, M) :-
    pasillo(D), T2 is Tau + D,
    (   memberchk(N, Vis)
    ->  M = M0
    ;   get_assoc(N, M0, T0-_), T0 =< T2
    ->  M = M0
    ;   paso_texto(X, P, A, N, Tau, T2, Paso),
        append(EvP, [Paso], EvT),
        Camino1 = [EvT|Camino],
        put_assoc(N, M0, T2-Camino1, M1),
        (   N == 'EXT'
        ->  M = M1
        ;   explorar(Ev, Modo, X, N, T2, Lim, [N|Vis], Camino1, M1, M)
        )
    ).

%   Para cada puerta y vecino, el primer instante posible entre todas las
%   razones (sin lector, corte, registro, palanca...).
mejor_paso(Ev, Modo, X, A, E, TMax, P, N, Tau, EvP) :-
    vecinos(Ev, A, Vecinos),
    member(P-N, Vecinos),
    findall(T-EvT, paso(Ev, Modo, X, P, A, N, E, TMax, T, EvT), Ops),
    keysort(Ops, [Tau-EvP|_]).

paso_texto(X, P, A, N, Tau, T2, ev(recorrido, Txt)) :-
    hora_texto(Tau, H1), hora_texto(T2, H2),
    format(string(Txt), "~w cruza ~w de ~w a ~w: sale a las ~w y llega a las ~w", [X, P, A, N, H1, H2]).

% --- Posibilidad de un lugar ------------------------------------------------

%!  posible(+Ev, +X, +Extra, +Q, -Valor, -Evidencia, -Nivel)
%   Q = item(en(L) | pasillo(P), Ini, Fin, EvQ), o una lista de ítems que
%   deben cumplirse seguidos (un recorrido de A a B). Extra son ítems
%   adicionales (los puntos de control de los sensores) y excluir(Id)
%   para no usar las anclas que vienen de un registro (se usa al
%   preguntar quién hizo ese registro). Valor es si | no | no_se_puede_saber:
%     - si: hay un recorrido que respeta las reglas y toda la evidencia;
%     - no_se_puede_saber: solo lo hay si se acepta algo que no se puede
%       descartar (palanca desde afuera, registro corrupto);
%     - no: no hay ninguno; la evidencia dice qué lo impide.
posible(Ev, X, Extra, Q, Valor, Evid, Modo) :-
    items(Ev, X, Extra, Items),
    lista_q(Q, Qs),
    (   factible(Ev, cierto, X, Items, Qs, Evid)
    ->  Valor = si, Modo = cierto
    ;   factible(Ev, amplio, X, Items, Qs, Evid)
    ->  Valor = no_se_puede_saber, Modo = amplio
    ;   Valor = no, Modo = ninguno,
        explicar_no(Ev, X, Items, Qs, Evid)
    ).

%!  posible_valor(+Ev, +X, +Extra, +Q, -Valor)
%   Como posible/7 pero sin armar la explicación (más rápido; lo usan
%   los sensores para calcular dominios).
posible_valor(Ev, X, Extra, Q, Valor) :-
    items(Ev, X, Extra, Items),
    lista_q(Q, Qs),
    (   factible(Ev, cierto, X, Items, Qs, _) -> Valor = si
    ;   factible(Ev, amplio, X, Items, Qs, _) -> Valor = no_se_puede_saber
    ;   Valor = no
    ).

lista_q(Q, Qs) :- ( is_list(Q) -> Qs = Q ; Qs = [Q] ).

items(Ev, X, Extra, Items) :-
    anclas(Ev, X, Anclas0),
    findall(Id, member(excluir(Id), Extra), Excluir),
    exclude([item(_, _, _, E)]>>( member(ev(Id, _), E), memberchk(Id, Excluir) ), Anclas0, Anclas),
    exclude([T]>>(T = excluir(_)), Extra, Extra1),
    append(Anclas, Extra1, Items0),
    ordenar_items(Items0, Items).

ordenar_items(Items0, Items) :-
    map_list_to_pairs([item(_, I, _, _), I]>>true, Items0, Pares),
    keysort(Pares, Ord),
    pairs_values(Ord, Items).

factible(Ev, Modo, X, Items, Qs, Evid) :-
    insertar(Items, Antes, Despues),
    append([Antes, Qs, Despues], Todos),
    length(Antes, K), length(Qs, NQ),
    estados(Ev, Modo, X, Todos, [st(none, [])], [st(_, SegsR)|_]),
    reverse(SegsR, Segs),
    relevante(K, NQ, Segs, Evid0),
    list_to_set(Evid0, Evid),
    !.

%!  estados(+Ev, +Modo, +X, +Items, +Estados0, -Estados)
%   Avanza ítem por ítem el conjunto de estados posibles st(Estado, Segs)
%   con Estado = estado(Lugar, Desde). De varios estados en el mismo lugar
%   se conserva el que llega antes: se puede esperar, así que llegar antes
%   nunca empeora lo que sigue. Así la propagación es lineal en los ítems
%   en vez de probar todas las combinaciones de opciones de los sensores.
estados(_, _, _, [], S, S).
estados(Ev, Modo, X, [It|Its], S0, S) :-
    findall(st(E1, [seg(EvI, EvC)|Sg]),
            ( member(st(E0, Sg), S0),
              avanzar(Ev, Modo, X, E0, It, E1, EvI, EvC) ),
            S1),
    S1 \== [],
    podar(S1, S2),
    estados(Ev, Modo, X, Its, S2, S).

podar(S1, S2) :-
    findall(L-T-St, ( member(St, S1), St = st(estado(L, T), _) ), Ps),
    msort_claves(Ps, Ord),
    primeros_por_lugar(Ord, S2).

msort_claves(Ps, Ord) :-
    map_list_to_pairs([L-T-_, L-T]>>true, Ps, Kp),
    keysort(Kp, Ord0),
    pairs_values(Ord0, Ord).

primeros_por_lugar([], []).
primeros_por_lugar([L-_-St|R], [St|S]) :-
    exclude([L1-_-_]>>(L1 == L), R, R1),
    primeros_por_lugar(R1, S).

% Todas las posiciones posibles de Q entre los ítems (backtracking). La
% propagación descarta las que no respetan el orden del tiempo.
insertar(Items, [], Items).
insertar([I|Is], [I|As], Ds) :- insertar(Is, As, Ds).

%   avanzar(+Ev, +Modo, +X, +Estado0, +Item, -Estado, -EvItem, -EvCamino)
avanzar(Ev, Modo, X, Estado, item(opciones(Ops), _, _, EvO), Estado2, EvI, EvC) :- !,
    member(op(L, S, Nivel, EvOp), Ops),
    ( Modo == amplio -> true ; Nivel == cierto ),
    append(EvO, EvOp, EvI0),
    avanzar(Ev, Modo, X, Estado, item(L, S, S, EvI0), Estado2, EvI, EvC).
avanzar(_, _, _, none, item(en(L), I, _, EvI), estado(L, I), EvI, []) :- !.
avanzar(Ev, Modo, X, estado(L0, E), item(en(L), I, F, EvI), estado(L, E2), EvI, EvC) :-
    llegada(Ev, Modo, X, L0, E, L, F, Arr, EvC),
    E2 is max(Arr, I).
avanzar(Ev, Modo, X, Estado, item(pasillo(P), I, F, EvI), estado(B, T2), EvI, EvC) :-
    pasillo(D),
    conecta(Ev, P, A, B, _),
    Lo0 is I - D + 1, Hi is F - 1,
    (   Estado = estado(L0, E)
    ->  llegada(Ev, Modo, X, L0, E, A, Hi, ArrA, EvA)
    ;   ArrA = Lo0, EvA = []
    ),
    Lo is max(ArrA, Lo0),
    findall(T-EvT, paso(Ev, Modo, X, P, A, B, Lo, Hi, T, EvT), Ops),
    keysort(Ops, [Tau-EvP|_]),
    T2 is Tau + D,
    paso_texto(X, P, A, B, Tau, T2, Paso),
    append([EvA, EvP, [Paso]], EvC).

% Evidencia que sostiene la respuesta: el ítem anterior a los Q, los
% caminos hasta y entre los Q, los Q, el camino al ítem siguiente y ese ítem.
relevante(K, NQ, Segs, Evid) :-
    (   K > 0, K0 is K - 1, nth0(K0, Segs, seg(EvAnt, _)) -> true ; EvAnt = [] ),
    KF is K + NQ - 1,
    findall(E, ( between(K, KF, J), nth0(J, Segs, seg(EvQ, EvIn)), append(EvIn, EvQ, E) ), Es),
    append(Es, EvQs),
    (   K1 is KF + 1, nth0(K1, Segs, seg(EvSig, EvOut)) -> true ; EvSig = [], EvOut = [] ),
    append([EvAnt, EvQs, EvOut, EvSig], Evid).

% --- Explicación de un "no" ---------------------------------------------

%   Se toma el orden natural (Q después de los ítems que empiezan antes)
%   y se explica el tramo que falla: qué lugares eran alcanzables y por
%   qué cada puerta de salida de esa región estaba cerrada o no daba el
%   tiempo.
explicar_no(Ev, X, Items, [Q1, item(en(B), _, F2, EvQ2)], Evid) :- !,
    Q1 = item(en(A), I1, _, EvQ1),
    (   posible_valor_items(Ev, X, Items, Q1, no)
    ->  explicar_no(Ev, X, Items, [Q1], Evid)
    ;   \+ llegada(Ev, amplio, X, A, I1, B, F2, _, _)
    ->  bloqueo_region(Ev, X, A, I1, F2, [B], EvB),
        append([EvQ1, EvQ2, EvB], Evid0), list_to_set(Evid0, Evid)
    ;   % Llega a B a tiempo: lo que falla es seguir desde B hasta la
        % evidencia posterior.
        explicar_no(Ev, X, Items, [item(en(B), I1, F2, EvQ2)], Evid1),
        append(EvQ1, Evid1, Evid0), list_to_set(Evid0, Evid)
    ).
explicar_no(Ev, X, Items, [Q], Evid) :-
    Q = item(LQ, IQ, _, EvQ),
    partition([item(_, I, _, _)]>>(I =< IQ), Items, Antes, Despues),
    (   estados(Ev, amplio, X, Antes, [st(none, [])], [st(Estado, _)|_])
    ->  true
    ;   Estado = none
    ),
    lugar_texto(LQ, TQ),
    (   Antes = [], Despues = []
    ->  format(string(T), "~w no pudo estar en ~w", [X, TQ]), Evid = [ev(recorrido, T)|EvQ]
    ;   tramo_falla(Ev, X, Estado, Q, Antes, Despues, Evid0),
        append(EvQ, Evid0, Evid1),
        list_to_set(Evid1, Evid)
    ).

posible_valor_items(Ev, X, Items, Q, Valor) :-
    (   factible(Ev, amplio, X, Items, [Q], _) -> Valor = posible ; Valor = no ).

tramo_falla(Ev, X, Estado, Q, Antes, _Despues, Evid) :-
    Estado = estado(L0, E),
    \+ avanzar(Ev, amplio, X, Estado, Q, _, _, _), !,
    last(Antes, item(_, _, _, EvAnt)),
    Q = item(LQ, _, FQ, _),
    objetivo(Ev, LQ, Objetivos),
    bloqueo_region(Ev, X, L0, E, FQ, Objetivos, EvB),
    append(EvAnt, EvB, Evid).
tramo_falla(Ev, X, _, Q, _, Despues, Evid) :-
    Q = item(LQ, IQ, _, _),
    Despues = [Sig|_], !,
    Sig = item(LS, _, FS, EvSig0),
    (   LS = opciones(Ops)
    ->  findall(O, ( member(op(L, _, _, _), Ops), objetivo(Ev, L, Os), member(O, Os) ), Objs0),
        sort(Objs0, Objs),
        findall(E1, member(op(_, _, _, E1), Ops), Es), append(Es, EvOps),
        append(EvSig0, EvOps, EvSig),
        Ops = [op(_, S, _, _)|_], Lim = S
    ;   objetivo(Ev, LS, Objs), EvSig = EvSig0, Lim = FS
    ),
    (   LQ = en(L0) -> Origenes = [L0] ; objetivo(Ev, LQ, Origenes) ),
    findall(EvB, ( member(O, Origenes), bloqueo_region(Ev, X, O, IQ, Lim, Objs, EvB) ), EvBs),
    append(EvBs, EvB1),
    append(EvSig, EvB1, Evid).
tramo_falla(_, X, _, Q, _, _, [ev(recorrido, T)]) :-
    Q = item(LQ, _, _, _), lugar_texto(LQ, TQ),
    format(string(T), "ningún recorrido de ~w pasa por ~w respetando la evidencia", [X, TQ]).

objetivo(_, en(L), [L]).
objetivo(Ev, pasillo(P), Ls) :- findall(L, conecta(Ev, P, L, _, _), Ls).

%   Región alcanzable desde L0 (en E) antes de Lim, y por qué cada puerta
%   de su frontera no deja llegar a tiempo.
bloqueo_region(Ev, X, L0, E, Lim, Objetivos, Evid) :-
    mejores_llegadas(Ev, amplio, X, L0, E, Lim, Alc0), keysort(Alc0, Alc),
    pairs_keys(Alc, Region),
    intervalo_texto(E, Lim, Int),
    atomic_list_concat(Region, ', ', RT),
    atomic_list_concat(Objetivos, ' o ', OT),
    format(string(T0), "desde ~w ~w, ~w solo pudo llegar a: ~w; no a ~w", [L0, Int, X, RT, OT]),
    findall(EvP,
            ( member(A-TA, Alc),
              conecta(Ev, P, A, B, _), \+ memberchk(B, Region),
              frontera(Ev, X, P, A, B, TA, Lim, EvP) ),
            EvPs),
    append(EvPs, EvF),
    append([ev(recorrido, T0)], EvF, Evid).

frontera(Ev, X, P, A, B, TA, Lim, Evid) :-
    pasillo(D),
    (   paso(Ev, amplio, X, P, A, B, TA, Lim, Tau, _)
    ->  T2 is Tau + D, hora_texto(T2, H), hora_texto(Lim, HL),
        format(string(T), "por ~w llegaría a ~w a las ~w, después de ~w: no alcanza el tiempo (2 minutos por pasillo)", [P, B, H, HL]),
        Evid = [ev(enunciado, T)]
    ;   motivo_bloqueo(Ev, X, P, A, B, TA, Lim, Evid)
    ->  true
    ;   Evid = []
    ).

lugar_texto(en(L), L).
lugar_texto(pasillo(P), T) :- format(atom(T), "el pasillo de ~w", [P]).
lugar_texto(opciones(_), 'los lugares que permiten los sensores').
