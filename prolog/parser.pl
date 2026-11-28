:- module(parser, [pregunta_texto/2, tokens/2]).
:- encoding(utf8).

/** <module> Preguntas en texto (DCG)

Convierte una pregunta dictada, por ejemplo

    ¿Quién pudo estar en ALM entre 01:40 y 02:15?

en un término de preguntas.pl, por ejemplo

    quien_pudo_estar("alm", "01:40", "02:15")

El parser solo reconoce la forma de la pregunta; personas, lugares y
horas se validan después (así un nombre desconocido recibe una respuesta
que dice por qué, en vez de "no entendí"). Si ninguna forma encaja, el
resultado es no_entendida(Texto, Motivo), que también se responde.
*/

:- use_module(library(lists)).
:- use_module(library(apply)).
:- use_module(library(dcg/basics), []).

%!  pregunta_texto(+Texto, -Pregunta)
pregunta_texto(Texto, Pregunta) :-
    tokens(Texto, Ts),
    (   phrase(pregunta(P), Ts)
    ->  Pregunta = P
    ;   Ts == []
    ->  Pregunta = no_entendida(Texto, "la pregunta está vacía")
    ;   Pregunta = no_entendida(Texto, "no tiene una forma conocida; ejemplos: ¿Quién pudo estar en ALM entre 01:40 y 02:15?, ¿Dónde estaba Irene a la 01:30?, ¿Pudo Irene ir de GEN a EXT en 5 minutos?, ¿Quién pudo usar la tarjeta LP-04?, ¿Se pudo abrir P8 durante el corte?")
    ).

%!  tokens(+Texto, -Tokens)
%   Minúsculas, sin tildes ni signos; conserva "lab-a", "02:20", "iv-07".
tokens(Texto, Ts) :-
    (   string(Texto) -> S0 = Texto ; atom_string(Texto, S0) ),
    string_lower(S0, S1),
    string_chars(S1, Cs0),
    maplist(normalizar_char, Cs0, Cs),
    string_chars(S2, Cs),
    split_string(S2, " ", " ", Ps0),
    exclude(==(""), Ps0, Ps1),
    maplist(limpiar_borde, Ps1, Ps2),
    exclude(==(""), Ps2, Ps),
    maplist([P, T]>>atom_string(T, P), Ps, Ts).

normalizar_char(C, D) :-
    (   tilde(C, D0) -> D = D0
    ;   memberchk(C, ['¿', '?', '¡', '!', ',', ';', '"', '(', ')']) -> D = ' '
    ;   D = C
    ).

tilde('á', a). tilde('é', e). tilde('í', i). tilde('ó', o). tilde('ú', u). tilde('ü', u).

% Un punto final pegado a la última palabra no es parte de ella.
limpiar_borde(S, T) :-
    (   sub_string(S, B, 1, 0, "."), B > 0,
        sub_string(S, 0, B, _, T0), \+ sub_string(T0, _, _, _, ".") -> T = T0 ; T = S ).

% --- Gramática ---------------------------------------------------------------

pregunta(Q) --> quien, verbo_estar, en, lugar(L), tiempo(I, F), fin,
    { Q = quien_pudo_estar(L, I, F) }.
pregunta(Q) --> donde, verbo_estar, persona(X), tiempo_punto(H), fin,
    { Q = donde_pudo_estar(X, H) }.
pregunta(Q) --> pudo, persona(X), [estar], en, lugar(L), tiempo(I, F), fin,
    { Q = pudo_estar(X, L, I, F) }.
pregunta(Q) --> [estuvo], persona(X), en, lugar(L), tiempo(I, F), fin,
    { Q = pudo_estar(X, L, I, F) }.
pregunta(Q) --> pudo, persona(X), ir, [de], lugar(A), [a], lugar(B), [en], numero(N), minutos, fin,
    { Q = recorrido_en(X, A, B, N) }.
pregunta(Q) --> pudo, persona(X), ir, [de], lugar(A), [a], lugar(B), [entre], hora(I), [y], hora(F), fin,
    { Q = recorrido_entre(X, A, I, B, F) }.
pregunta(Q) --> pudo, persona(X), ir, [de], lugar(A), a_las, hora(I), [a], lugar(B), a_las, hora(F), fin,
    { Q = recorrido_entre(X, A, I, B, F) }.
pregunta(Q) --> pudo, persona(X), cruzar, [de], lugar(A), [a], lugar(B), tiempo_punto(H), fin,
    { Q = cruzar(X, A, B, H) }.
pregunta(Q) --> quien, usar, tarjeta, codigo(T), [en], puerta_tok(P), fin,
    { Q = quien_uso_tarjeta_en(T, P) }.
pregunta(Q) --> quien, usar, tarjeta, codigo(T), fin,
    { registro(T) -> Q = quien_uso_registro(T) ; Q = quien_uso_tarjeta(T) }.
pregunta(Q) --> quien, usar, [el, registro], codigo(R), fin,
    { Q = quien_uso_registro(R) }.
pregunta(Q) --> quien, usar, codigo(R), fin, { registro(R) },
    { Q = quien_uso_registro(R) }.
pregunta(Q) --> abrir, puerta_tok(P), tiempo(I, F), fin,
    { Q = puerta_abierta(P, I, F) }.
pregunta(Q) --> quien, estar_fuera, tiempo_punto(H), fin,
    { Q = fuera_de_modulos(H) }.
pregunta(Q) --> [cuantas, personas], conto, tiempo_punto(H), fin,
    { Q = fuera_de_modulos(H) }.

quien --> [quien] | [quienes].
donde --> [donde] | [en, donde] | [en, que, modulo].
pudo --> [pudo] | [podia] | [se, pudo] | [es, posible, que].
en --> [en] | [en, el] | [en, la] | [en, los].
ir --> [ir] | [llegar] | [moverse] | [pasar].
cruzar --> [pasar] | [cruzar].
minutos --> [minutos] | [minuto] | [min].
usar --> [pudo, usar] | [uso] | [usaba] | [pudo, haber, usado] | [hizo].
tarjeta --> [la, tarjeta] | [tarjeta] | [la, tarjeta, de].
conto --> [conto] | [contaron] | [contaron, los, sensores] | [conto, el, sensor] | [habia], [en, los, modulos] | [habia].
estar_fuera --> [estaba, fuera], de_modulos | [pudo, estar, fuera], de_modulos | [estaba, afuera], de_modulos.
de_modulos --> [] | [de, los, modulos] | [de, los, modulos, con, sensor].

verbo_estar --> [pudo, estar] | [pudieron, estar] | [estaba] | [estuvo] | [estaban]
              | [podia, estar] | [pudo, haber, estado].

abrir --> [se, pudo, abrir] | [pudo, abrirse] | [se, abrio] | [pudo, abrir, alguien].
abrir --> [se, pudo, abrir, la, puerta] | [pudo, abrirse, la, puerta] | [se, abrio, la, puerta].

tiempo(I, F) --> [entre], hora(I), [y], hora(F).
tiempo(I, F) --> [de], hora(I), [a], hora(F).
tiempo(I, F) --> [desde], hora(I), [hasta], hora(F).
tiempo(H, H) --> tiempo_punto(H).
tiempo("corte", "corte") --> [durante, el, corte].

tiempo_punto(H) --> a_las, hora(H).
tiempo_punto("corte") --> [durante, el, corte].

a_las --> [a, las] | [a, la] | [las] | [la] | [a].

hora(H) --> [T], { hora_tok(T), atom_string(T, H) }.

hora_tok(T) :-
    atom_chars(T, Cs), Cs = [C|_], char_type(C, digit),
    forall(member(X, Cs), ( char_type(X, digit) ; memberchk(X, [':', '.']) )).

numero(N) --> [T], { atom_number(T, N) }.

codigo(S) --> [T], { \+ palabra_clave(T), atom_string(T, S) }.

puerta_tok(S) --> ( [la, puerta] | [puerta] | [] ), [T],
    { atom_chars(T, [p|Ds]), Ds \== [], forall(member(D, Ds), char_type(D, digit)),
      atom_string(T, S) }.

registro(T) :- sub_string(T, _, _, _, "-0000"), \+ sub_string(T, 2, 1, _, "-").

%   Persona y lugar: una o más palabras que no son palabras clave. La
%   validación posterior decide si existen.
persona(S) --> palabras(Ws), { atomic_list_concat(Ws, ' ', A), atom_string(A, S) }.

lugar(S) --> articulo, nombre_lugar(S).
articulo --> [el] | [la] | [los] | [las] | [].
nombre_lugar(S) --> [laboratorio, X], { memberchk(X, [a, b]), format(string(S), "laboratorio ~w", [X]) }.
nombre_lugar(S) --> [lab, X], { memberchk(X, [a, b]), format(string(S), "lab ~w", [X]) }.
nombre_lugar(S) --> [T], { \+ palabra_clave(T), atom_string(T, S) }.

palabras([W|Ws]) --> [W], { \+ palabra_clave(W) }, palabras_resto(Ws).
palabras_resto([W|Ws]) --> [W], { \+ palabra_clave(W) }, palabras_resto(Ws).
palabras_resto([]) --> [].

palabra_clave(W) :-
    memberchk(W, [a, las, la, el, los, de, en, entre, y, estar, estaba, estuvo, ir, pasar,
                  cruzar, llegar, moverse, minutos, minuto, desde, hasta, durante, quien,
                  donde, pudo, fuera, afuera]).

fin --> [] | [esa, noche] | [la, noche, del, 14].
