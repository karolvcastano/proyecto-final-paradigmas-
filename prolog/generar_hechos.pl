:- module(generar_hechos, [generar/5, main/0]).
:- encoding(utf8).

/** <module> Generador de hechos de C2

Convierte el JSON de C1 (75 eventos, 14 campos) y los archivos de
referencia estacion.csv y personal.csv en un archivo de hechos Prolog.
El archivo se escribe con portray_clause/2 y declara su propio módulo
(ev_<version>), así cada versión de la evidencia queda separada y la
lógica nunca usa assert ni retract.

Uso como script:

    swipl -g generar_hechos:main -t halt generar_hechos.pl -- \
          salida.json ../haskell/datos hechos

Escribe hechos/ev_<version>.pl y hechos/actual.txt (nombre del módulo).
*/

:- if(exists_source(library(json))).
:- use_module(library(json)).
:- else.
:- use_module(library(http/json)).
:- endif.
:- use_module(library(sha)).
:- use_module(library(lists)).
:- use_module(library(apply)).

%!  main
%   Punto de entrada del script: JSON de C1, carpeta de referencias y
%   carpeta de salida.
main :-
    current_prolog_flag(argv, Argv),
    (   Argv = [Json, DirRef, DirSalida]
    ->  generar(Json, DirRef, DirSalida, [], Modulo),
        format("Hechos generados: ~w/~w.pl~n", [DirSalida, Modulo])
    ;   format(user_error,
               "Uso: generar_hechos.pl salida.json carpeta_referencias carpeta_salida~n", []),
        halt(1)
    ).

%!  generar(+Json, +DirRef, +DirSalida, +Opciones, -Modulo)
%   Opciones:
%     - modulo(M): nombre del módulo (por defecto ev_<version>)
%     - puertas_extra(L): lista de puerta(P, M1, M2, si|no) que se agregan
%       a estacion.csv (se usa en las pruebas de ciclos)
%     - regla_corte(R): algun_modulo (por defecto) o ambos_modulos
%     - actual(false): no actualiza actual.txt
generar(Json, DirRef, DirSalida, Opciones, Modulo) :-
    leer_eventos(Json, Eventos),
    directory_file_path(DirRef, 'estacion.csv', FEst),
    directory_file_path(DirRef, 'personal.csv', FPer),
    leer_estacion(FEst, Puertas0),
    option_or(puertas_extra(Extra), Opciones, []),
    append(Puertas0, Extra, Puertas),
    leer_personal(FPer, Personas, Accesos),
    option_or(regla_corte(Regla), Opciones, algun_modulo),
    maplist(hecho_evento, Eventos, HEventos),
    convlist(hecho_ventana, Eventos, HVentanas),
    append([ [regla_corte(Regla)], Puertas, Personas, Accesos,
             HEventos, HVentanas ], Hechos),
    texto_hechos(Hechos, Texto),
    sha_hash(Texto, Hash, [algorithm(sha1), encoding(utf8)]),
    hash_atom(Hash, Hex),
    sub_atom(Hex, 0, 12, _, Version),
    (   memberchk(modulo(Modulo), Opciones)
    ->  true
    ;   atom_concat(ev_, Version, Modulo)
    ),
    make_directory_path(DirSalida),
    atom_concat(Modulo, '.pl', Base),
    directory_file_path(DirSalida, Base, Archivo),
    escribir(Archivo, Modulo, Version, Hechos),
    (   memberchk(actual(false), Opciones)
    ->  true
    ;   directory_file_path(DirSalida, 'actual.txt', FActual),
        setup_call_cleanup(open(FActual, write, S, [encoding(utf8)]),
                           format(S, "~w~n", [Modulo]),
                           close(S))
    ).

option_or(Op, Opciones, _) :- memberchk(Op, Opciones), !.
option_or(Op, _, Defecto) :- arg(1, Op, Defecto).

texto_hechos(Hechos, Texto) :-
    with_output_to(string(Texto),
                   forall(member(H, Hechos), portray_clause(H))).

escribir(Archivo, Modulo, Version, Hechos) :-
    setup_call_cleanup(
        open(Archivo, write, S, [encoding(utf8)]),
        ( format(S, "% Generado por generar_hechos.pl. No editar a mano.~n", []),
          format(S, ":- module(~q, []).~n:- encoding(utf8).~n~n", [Modulo]),
          portray_clause(S, version_evidencia(Version)),
          forall(member(H, Hechos), portray_clause(S, H)) ),
        close(S)).

% --- JSON de C1 -------------------------------------------------------

leer_eventos(Json, Eventos) :-
    setup_call_cleanup(open(Json, read, S, [encoding(utf8)]),
                       json_read_dict(S, Eventos, [null(null)]),
                       close(S)).

campo(D, K, V) :-
    (   get_dict(K, D, V0) -> true ; V0 = null ),
    valor(V0, V).

% Los códigos (id, persona, módulo, puerta) quedan como átomos; los
% textos libres como strings.
valor(null, null) :- !.
valor(V, V) :- number(V), !.
valor(V, A) :- string(V), atom_string(A, V).

texto(D, K, T) :-
    (   get_dict(K, D, V), string(V) -> T = V ; T = "" ).

hecho_evento(D, evento(Id, Fuente, Linea, Tipo, TsOrig, TsUtc, Persona,
                       Modulo, Puerta, Desde, Hacia, Valor, Estado, Motivo)) :-
    campo(D, id, Id), campo(D, fuente, Fuente), campo(D, linea_original, Linea),
    campo(D, tipo, Tipo), texto(D, ts_original, TsOrig), texto(D, ts_utc, TsUtc),
    campo(D, persona, Persona), campo(D, modulo, Modulo), campo(D, puerta, Puerta),
    campo(D, desde, Desde), campo(D, hacia, Hacia), campo(D, valor, Valor),
    campo(D, estado, Estado), texto(D, motivo, Motivo).

%   ventana(Id, Ini, Fin): segundos desde 2041-06-14T00:00:00Z en los que
%   pudo ocurrir el evento, según la precisión del dato original.
hecho_ventana(D, ventana(Id, Ini, Fin)) :-
    campo(D, id, Id),
    texto(D, ts_utc, Ts), Ts \== "",
    texto(D, ts_original, Orig),
    texto(D, motivo, Motivo),
    segundos(Ts, T),
    precision(Motivo, Orig, T, Ini, Fin).

segundos(Ts, T) :-
    parse_time(Ts, iso_8601, Stamp),
    parse_time('2041-06-14T00:00:00Z', iso_8601, Base),
    T is round(Stamp - Base).

% C1 marca la precisión de la bitácora en motivo; para el resto se mira
% el formato original: con segundos o epoch es exacto, sin segundos
% (HH:MM, HH.MM) vale para todo el minuto.
precision(Motivo, _, T, Ini, Fin) :-
    sub_string(Motivo, _, _, _, "precision_temporal=desconocida"), !,
    Ini is T - T mod 86400, Fin is Ini + 86399.
precision(Motivo, _, T, Ini, Fin) :-
    sub_string(Motivo, _, _, _, "precision_temporal=aproximada"), !,
    Ini is T - 900, Fin is T + 900.
precision(_, Orig, T, T, T) :-
    con_segundos(Orig), !.
precision(_, _, T, T, Fin) :-
    Fin is T + 59.

con_segundos(Orig) :-
    string_codes(Orig, Cs),
    (   Cs \== [], forall(member(C, Cs), code_type(C, digit))
    ->  true
    ;   append(_, [A,B,0':,C,D,0':,E,F|_], Cs),
        maplist([X]>>code_type(X, digit), [A,B,C,D,E,F])
    ).

% --- CSV de referencia ------------------------------------------------

lineas(Archivo, Lineas) :-
    read_file_to_string(Archivo, S, [encoding(utf8)]),
    split_string(S, "\n", "\r ", Ls0),
    exclude(==(""), Ls0, [_Encabezado|Lineas]).

leer_estacion(Archivo, Puertas) :-
    lineas(Archivo, Ls),
    convlist(fila_puerta, Ls, Puertas).

fila_puerta(L, puerta(P, M1, M2, Lector)) :-
    split_string(L, ",", " ", [SP, S1, S2, SL]),
    maplist(atom_string, [P, M1, M2, Lector], [SP, S1, S2, SL]).

leer_personal(Archivo, Personas, Accesos) :-
    lineas(Archivo, Ls),
    convlist(fila_persona, Ls, Filas),
    pairs_keys_values(Filas, Personas, ListasAcc),
    append(ListasAcc, Accesos).

fila_persona(L, persona(T, Nombre, Cargo)-Accs) :-
    split_string(L, ",", " ", [ST, SN, SC, SA]),
    atom_string(T, ST),
    split_string(SA, " ", " ", Ps0),
    exclude(==(""), Ps0, Ps),
    findall(acceso(T, P), (member(SP, Ps), atom_string(P, SP)), Accs),
    Nombre = SN, Cargo = SC.
