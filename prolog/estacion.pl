:- module(estacion, [
       pasillo/1,
       lugar/2,
       modulo_con_sensor/2,
       conecta/5,
       vecinos/3,
       persona_c2/2,
       nombre_persona/3,
       ventana_evento/4,
       cruce/8,
       tarjeta_perdida/3,
       puede_usar/4,
       puerta_en_corte/5,
       hay_energia/4,
       registro_corrupto/7,
       paso/10,
       motivo_bloqueo/8,
       hora_texto/2,
       intervalo_texto/3
   ]).
:- encoding(utf8).

/** <module> Estación, tiempo y reglas para cruzar puertas

Todos los predicados reciben Ev, el módulo de hechos de una versión de
la evidencia (ev_<version>), y consultan sus hechos con Ev:Hecho. No hay
estado global: la misma Ev da siempre las mismas respuestas.

Convención de tiempo: segundos desde 2041-06-14T00:00:00Z. Un registro
de lector a la hora T marca la SALIDA del módulo de origen: la persona
está en el origen en T, en el pasillo durante (T, T+120) y en el destino
desde T+120 (ver README, "Convención del lector").
*/

:- use_module(library(lists)).
:- use_module(library(apply)).

% Tabling: memoriza predicados que solo leen hechos de una versión. Es
% evaluación declarativa (no assert/retract): la respuesta es la misma
% con o sin tabla, solo más rápida.
:- table lugar/2, cruce/8, tarjeta_perdida/3, sin_energia/5,
         puerta_en_corte/5, registro_corrupto/7, vecinos/3,
         horas_corrupto/3.

%!  pasillo(-Segundos)
%   Regla 1 del enunciado: recorrer un pasillo toma 2 minutos.
pasillo(120).

infinito(1000000).

% --- Lugares y puertas -------------------------------------------------

%!  lugar(+Ev, ?L)
%   Módulos de la estación y el exterior (EXT), tomados de estacion.csv.
lugar(Ev, L) :-
    setof(M, P^A^B^Lec^(Ev:puerta(P, A, B, Lec), (M = A ; M = B)), Ls),
    member(L, Ls).

%!  modulo_con_sensor(+Ev, ?M)
%   Módulos donde hay sensor de presencia (los que aparecen en presencia).
modulo_con_sensor(Ev, M) :-
    lugar(Ev, M), M \== 'EXT'.

%!  conecta(+Ev, ?P, ?A, ?B, ?Lector)
%   La puerta P une A y B en los dos sentidos.
conecta(Ev, P, A, B, L) :- Ev:puerta(P, A, B, L).
conecta(Ev, P, A, B, L) :- Ev:puerta(P, B, A, L).

%!  vecinos(+Ev, +A, -Vecinos)
%   Vecinos = [P-B] de A, ordenados.
vecinos(Ev, A, Vs) :-
    (   setof(P-B, L^conecta(Ev, P, A, B, L), Vs0) -> Vs = Vs0 ; Vs = [] ).

persona_c2(Ev, X) :- Ev:persona(X, _, _).

nombre_persona(Ev, X, Nombre) :-
    (   Ev:persona(X, N, _) -> format(atom(Nombre), "~w (~w)", [N, X])
    ;   Nombre = X
    ).

ventana_evento(Ev, Id, Ini, Fin) :- Ev:ventana(Id, Ini, Fin).

% --- Registros de tarjeta ------------------------------------------------

%!  cruce(+Ev, ?Id, ?Tarjeta, ?P, ?Desde, ?Hacia, ?T, ?Estado)
%   Registros de lector que no son duplicados ni corruptos. Un duplicado
%   no es otro movimiento (regla de C1, sección 6).
cruce(Ev, Id, Tarjeta, P, A, B, T, Estado) :-
    Ev:evento(Id, _, _, tarjeta, _, _, Tarjeta, _, P, A, B, _, Estado, _),
    memberchk(Estado, [valido, contradictorio, denegado]),
    Ev:ventana(Id, T, _).

%!  tarjeta_perdida(+Ev, ?Tarjeta, -Evidencia)
%   C1 marca contradictorio el uso de una tarjeta reportada perdida en
%   la bitácora. Desde ese reporte no se asume que el titular la usó.
tarjeta_perdida(Ev, Tarjeta, Evid) :-
    once(tarjeta_perdida_(Ev, Tarjeta, Evid)).

tarjeta_perdida_(Ev, Tarjeta, Evid) :-
    Ev:evento(Id, _, _, tarjeta, _, _, Tarjeta, _, _, _, _, _, contradictorio, Motivo),
    (   id_en_texto(Motivo, "bitacora-", IdBit)
    ->  Evid = [ev(Id, "C1 marca este uso como contradictorio: la tarjeta fue reportada perdida"),
                ev(IdBit, "la bitácora reporta la tarjeta como perdida")]
    ;   Evid = [ev(Id, "C1 marca este uso de la tarjeta como contradictorio")]
    ).

id_en_texto(Texto, Prefijo, Id) :-
    sub_string(Texto, Antes, _, _, Prefijo),
    sub_string(Texto, Antes, 14, _, S),
    atom_string(Id, S).

%!  puede_usar(+Ev, ?X, +Tarjeta, -Evidencia)
%   Una tarjeta reportada perdida pudo usarla cualquiera; una que no lo
%   está la usa su titular (supuesto: las tarjetas no se prestan).
puede_usar(Ev, X, Tarjeta, Evid) :-
    (   tarjeta_perdida(Ev, Tarjeta, EvP)
    ->  persona_c2(Ev, X), Evid = EvP
    ;   X = Tarjeta, persona_c2(Ev, X),
        Evid = [ev(supuesto, "una tarjeta que no fue reportada perdida la usa su titular")]
    ).

% --- Energía -------------------------------------------------------------

%!  sin_energia(+Ev, ?M, -Ini, -Fin, -Evidencia)
%   El módulo M estuvo sin energía en [Ini, Fin).
sin_energia(Ev, M, Ini, Fin, Evid) :-
    Ev:evento(IdC, _, _, energia_corte, _, _, _, M, _, _, _, _, valido, _),
    Ev:ventana(IdC, Ini, _),
    (   findall(T-IdR, ( Ev:evento(IdR, _, _, energia_restablecido, _, _, _, MR, _, _, _, _, valido, _),
                         memberchk(MR, ['*', M]),
                         Ev:ventana(IdR, T, _), T > Ini ), Rs),
        sort(Rs, [Fin-IdR|_])
    ->  Evid = [ev(IdC, "corte de energía en el módulo"), ev(IdR, "vuelve la energía")]
    ;   infinito(Fin), Evid = [ev(IdC, "corte de energía en el módulo (sin registro de que volviera)")]
    ).

%!  puerta_en_corte(+Ev, +P, -Ini, -Fin, -Evidencia)
%   Regla 3: sin energía los lectores no registran y las puertas
%   internas se desbloquean. Con regla_corte(algun_modulo) basta que uno
%   de los dos módulos de la puerta pierda la energía (supuesto que
%   afecta a P5: GEN sin energía, RAD con baterías).
puerta_en_corte(Ev, P, Ini, Fin, Evid) :-
    Ev:puerta(P, A, B, si),
    A \== 'EXT', B \== 'EXT',
    Ev:regla_corte(Regla),
    corte_por_regla(Regla, Ev, A, B, Ini, Fin, Evid0),
    format(string(T), "en el corte ~w queda desbloqueada y su lector no registra (regla 3)", [P]),
    append(Evid0, [ev(enunciado, T)], Evid1),
    (   Regla == algun_modulo, \+ ambos_sin_energia(Ev, A, B, Ini)
    ->  append(Evid1, [ev(supuesto, "una puerta se desbloquea si al menos uno de sus dos módulos pierde la energía")], Evid)
    ;   Evid = Evid1
    ).

corte_por_regla(algun_modulo, Ev, A, B, Ini, Fin, Evid) :-
    ( M = A ; M = B ),
    sin_energia(Ev, M, Ini, Fin, Evid).
corte_por_regla(ambos_modulos, Ev, A, B, Ini, Fin, Evid) :-
    sin_energia(Ev, A, I1, F1, E1),
    sin_energia(Ev, B, I2, F2, E2),
    Ini is max(I1, I2), Fin is min(F1, F2), Ini < Fin,
    append(E1, E2, Evid).

ambos_sin_energia(Ev, A, B, T) :-
    sin_energia(Ev, A, I1, F1, _), I1 =< T, T < F1,
    sin_energia(Ev, B, I2, F2, _), I2 =< T, T < F2.

%!  hay_energia(+Ev, +P, +Ini, +Fin)
%   El lector de P funcionó durante todo [Ini, Fin].
hay_energia(Ev, P, Ini, Fin) :-
    \+ ( Ev:puerta(P, A, B, _), ( M = A ; M = B ),
         sin_energia(Ev, M, CI, CF, _), CI =< Fin, Ini < CF ).

en_corte(Ev, P, T) :-
    puerta_en_corte(Ev, P, I, F, _), I =< T, T < F, !.

% --- Registro corrupto -------------------------------------------------

%!  registro_corrupto(+Ev, ?Id, -Tarjetas, -P, -Desde, -Hacia, -Patron)
%   Interpreta la línea cruda de un registro corrupto por unificación:
%   los caracteres '?' y '#' valen por cualquier carácter, la tarjeta se
%   compara con personal.csv y el módulo truncado con los lados de P.
registro_corrupto(Ev, Id, Tarjetas, P, A, B, PatronHora) :-
    Ev:evento(Id, _, _, tarjeta, _, _, _, _, _, _, _, _, corrupto, Motivo),
    sub_string(Motivo, Antes0, _, _, "linea cruda: "),
    Antes is Antes0 + 13,
    sub_string(Motivo, Antes, _, 0, Linea),
    split_string(Linea, ",", " ", [STs, STar, SP, SDesde|_]),
    atom_string(P, SP),
    string_chars(STs, CsTs),
    append(CsFecha, ['T'|CsHora], CsTs),
    coincide(CsFecha, ['2','0','4','1','-','0','6','-','1','4']),
    PatronHora = CsHora,
    string_chars(STar, CsTar),
    findall(X, ( persona_c2(Ev, X), atom_chars(X, CsX), coincide(CsTar, CsX) ), Tarjetas),
    conecta(Ev, P, A, B, si),
    atom_string(A, SA), string_concat(SDesde, _, SA).

coincide([], []).
coincide([C|Cs], [D|Ds]) :- comodin_o_igual(C, D), coincide(Cs, Ds).

comodin_o_igual(C, _) :- memberchk(C, ['?', '#']), !.
comodin_o_igual(C, C).

%!  horas_corrupto(+Ev, +Id, -Ts)
%   Instantes (ordenados) en que pudo ocurrir el registro corrupto: los
%   que encajan con su patrón y en los que el lector tenía energía (sin
%   energía no habría registro).
horas_corrupto(Ev, Id, Ts) :-
    registro_corrupto(Ev, Id, _, P, _, _, Patron),
    findall(T, ( hora_patron(Patron, T), \+ en_corte(Ev, P, T) ), Ts0),
    sort(Ts0, Ts).

%!  hora_patron(+Patron, -T)
%   Genera en orden creciente los segundos del día cuyo HH:MM:SS unifica
%   con el patrón.
hora_patron([H1,H2,_,M1,M2,_,S1,S2], T) :-
    componente(23, [H1,H2], H),
    componente(59, [M1,M2], M),
    componente(59, [S1,S2], S),
    T is H*3600 + M*60 + S.

componente(Max, Patron, N) :-
    between(0, Max, N),
    format(chars(Cs), "~|~`0t~d~2+", [N]),
    coincide(Patron, Cs).

% --- Paso por una puerta -------------------------------------------------

%!  paso(+Ev, +Modo, ?X, ?P, +A, ?B, +TMin, +TMax, -Tau, -Evidencia)
%   X, que está en A desde TMin, puede empezar a cruzar P hacia B en el
%   instante Tau (el primero posible en [TMin, TMax]) por alguna razón
%   que da la evidencia. Modo = cierto usa solo lo que dicen las reglas
%   y los datos; Modo = amplio agrega lo que no se puede descartar
%   (palanca desde afuera, registro corrupto).
paso(Ev, _, _, P, A, B, TMin, TMax, TMin, [ev('estacion.csv', T)]) :-
    TMin =< TMax,
    conecta(Ev, P, A, B, no),
    format(string(T), "~w no tiene lector: se cruza sin tarjeta y sin registro", [P]).
paso(Ev, _, _, P, A, B, TMin, TMax, Tau, Evid) :-
    conecta(Ev, P, A, B, si),
    puerta_en_corte(Ev, P, Ini, Fin, Evid),
    Tau is max(TMin, Ini),
    Tau =< TMax, Tau < Fin.
paso(Ev, _, X, P, A, B, TMin, TMax, T, [ev(Id, Txt)|EvU]) :-
    conecta(Ev, P, A, B, si),
    cruce(Ev, Id, Tarjeta, P, A, B, T, Estado),
    Estado \== denegado,
    TMin =< T, T =< TMax,
    puede_usar(Ev, X, Tarjeta, EvU),
    hora_texto(T, H),
    format(string(Txt), "registro de la tarjeta ~w en ~w de ~w a ~w a las ~w", [Tarjeta, P, A, B, H]).
paso(Ev, _, _, P, A, 'EXT', TMin, TMax, TMin, [ev(enunciado, T)]) :-
    TMin =< TMax,
    conecta(Ev, P, A, 'EXT', _), A \== 'EXT',
    format(string(T), "~w tiene una palanca de emergencia que la abre desde adentro sin tarjeta y sin registro (regla 4)", [P]).
paso(Ev, amplio, _, P, 'EXT', B, TMin, TMax, TMin, [ev(supuesto, T)]) :-
    TMin =< TMax,
    conecta(Ev, P, 'EXT', B, _),
    format(string(T), "no se sabe si la palanca de ~w funciona desde afuera: no se puede descartar que se entrara sin registro", [P]).
paso(Ev, amplio, X, P, A, B, TMin, TMax, Tau, [ev(Id, Txt)]) :-
    registro_corrupto(Ev, Id, Tarjetas, P, A, B, _),
    memberchk(X, Tarjetas),
    horas_corrupto(Ev, Id, Ts),
    member(Tau, Ts), Tau >= TMin, !,
    Tau =< TMax,
    format(string(Txt), "registro corrupto: solo puede ser la tarjeta ~w en ~w desde ~w, a una hora que no se puede leer", [X, P, A]).

%!  motivo_bloqueo(+Ev, +X, +P, +A, +B, +Ini, +Fin, -Evidencia)
%   Explica por qué X no pudo cruzar P de A a B en [Ini, Fin]: puerta con
%   lector, con energía, sin registro de una tarjeta que X pudiera usar.
motivo_bloqueo(Ev, X, P, A, B, Ini, Fin, Evid) :-
    conecta(Ev, P, A, B, si),
    intervalo_texto(Ini, Fin, Int),
    format(string(T1), "~w tiene lector y solo abre a tarjetas autorizadas (regla 2)", [P]),
    (   acceso_texto(Ev, X, P, T2) -> E2 = [ev('personal.csv', T2)] ; E2 = [] ),
    energia_texto(Ev, P, Ini, Fin, E3),
    format(string(T4), "no hay registro de una tarjeta que ~w pudiera usar en ~w de ~w a ~w ~w; con energía el lector registra toda apertura", [X, P, A, B, Int]),
    append([[ev('estacion.csv', T1)], E2, E3, [ev('tarjetas.csv', T4)]], Evid).

acceso_texto(Ev, X, P, T) :-
    \+ Ev:acceso(X, P), persona_c2(Ev, X),
    format(string(T), "~w no tiene permiso para ~w", [X, P]).

energia_texto(Ev, P, Ini, Fin, Evid) :-
    Ev:puerta(P, A, B, _),
    intervalo_texto(Ini, Fin, Int),
    findall(ev(Id, T),
            ( member(M, [A, B]),
              sin_energia(Ev, M, CI, CF, [ev(Id, _)|_]),
              hora_texto(CI, HI), hora_texto(CF, HF),
              format(string(T), "~w estuvo sin energía de ~w a ~w, fuera del intervalo ~w", [M, HI, HF, Int]) ),
            Cortes0),
    sort(Cortes0, Cortes),
    format(string(T0), "había energía en ~w y ~w ~w", [A, B, Int]),
    (   Cortes == []
    ->  Evid = [ev('energia.json', T0)]
    ;   Evid = [ev('energia.json', T0)|Cortes]
    ).

% --- Horas ---------------------------------------------------------------

%!  hora_texto(+T, -Texto)
hora_texto(T, Txt) :-
    integer(T), T >= 0, T < 86400, !,
    H is T // 3600, M is (T mod 3600) // 60, S is T mod 60,
    format(string(Txt), "~|~`0t~d~2+:~|~`0t~d~2+:~|~`0t~d~2+", [H, M, S]).
hora_texto(T, Txt) :-
    integer(T), T < 1000000, !,
    parse_time('2041-06-14T00:00:00Z', iso_8601, Base),
    Stamp is Base + T,
    format_time(string(Txt), "%d/%m %H:%M:%S", Stamp, posix).
hora_texto(_, "el final de la noche").

intervalo_texto(I, I, Txt) :- !, hora_texto(I, H), format(string(Txt), "a las ~w", [H]).
intervalo_texto(I, F, Txt) :-
    hora_texto(I, HI), hora_texto(F, HF),
    format(string(Txt), "entre ~w y ~w", [HI, HF]).
