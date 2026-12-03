:- module(pruebas, [correr/0]).
:- encoding(utf8).

/** <module> Pruebas de C2 (plunit)

Requieren los hechos generados (run.sh hechos): hechos/actual.txt y el
JSON de C1 en hechos/c1.json. Las pruebas de ciclos y de P5 generan
versiones de prueba en hechos/pruebas/ con generar/5.

    swipl -g pruebas:correr -t halt pruebas.pl
*/

:- use_module(library(plunit)).
:- use_module(library(lists)).
:- use_module(library(apply)).
:- use_module(library(time)).
:- use_module(generar_hechos, [generar/5]).
:- use_module(estacion).
:- use_module(recorridos).
:- use_module(sensores).
:- use_module(preguntas).
:- use_module(parser).

correr :-
    catch(set_stream(user_output, encoding(utf8)), _, true),
    (   run_tests -> halt(0) ; halt(1) ).

% --- Ayudas ---------------------------------------------------------------------

dir(D) :- module_property(pruebas, file(F)), file_directory_name(F, D).

ruta(Rel, Abs) :- dir(D), directory_file_path(D, Rel, Abs).

ev(M) :-
    once(ev_(M)).

ev_(M) :-
    ruta('hechos/actual.txt', F),
    read_file_to_string(F, S, []),
    split_string(S, "\n", "\r ", [A|_]), atom_string(M, A),
    atom_concat(M, '.pl', B), directory_file_path('hechos', B, Rel), ruta(Rel, P),
    load_files(P, [if(not_loaded), silent(true)]).

%   Versión de prueba generada desde el mismo JSON de C1 con opciones.
fixture(Nombre, Opciones, M) :-
    ruta('hechos/c1.json', J), ruta('../haskell/datos', R), ruta('hechos/pruebas', D),
    generar(J, R, D, [modulo(Nombre), actual(false)|Opciones], M),
    atom_concat(M, '.pl', B), directory_file_path(D, B, F),
    load_files(F, [if(not_loaded), silent(true)]).

r(P, V) :- r(P, V, _, _).
r(P, V, E) :- r(P, V, E, _).
r(P, V, E, Info) :-
    ev(M), once(responder_con_limite(M, P, 10, respuesta(V0, E0), Info0)),
    V = V0, E = E0, Info = Info0.

texto(T, V) :- texto(T, V, _).
texto(T, V, E) :- pregunta_texto(T, P), r(P, V, E).

detalle(P, Sujeto, V) :- r(P, _, _, info(_, D)), memberchk(Sujeto-respuesta(V, _), D).

evid_ids(E, Ids) :- findall(Id, member(ev(Id, _), E), Ids).

% --- Resultados del Anexo A ---------------------------------------------------------

:- begin_tests(anexo_a).

test(irene_con_certeza_en_gen_0130) :-
    r(donde_pudo_estar("IV-07", "01:30"), si, E, info(Resumen, D)),
    once(sub_string(Resumen, _, _, _, "con certeza en GEN")),
    findall(L, member(L-respuesta(si, _), D), ['GEN']),
    evid_ids(E, Ids),
    memberchk('tarjetas-00004', Ids),
    memberchk('presencia-00005', Ids),
    once(( member(ev('tarjetas.csv', T), E), sub_string(T, _, _, _, "con energía el lector registra") )).

test(en_gen_0130_solo_marta_e_irene) :-
    r(quien_pudo_estar("GEN", "01:30", "01:30"), si, _, info(_, D)),
    findall(X, member(X-respuesta(si, _), D), Si),
    Si == ['IV-07', 'MR-03'],
    \+ memberchk(_-respuesta(no_se_puede_saber, _), D).

test(lp04_en_p7_solo_irene) :-
    r(quien_uso_registro("tarjetas-00008"), si, E, info(_, D)),
    findall(X, member(X-respuesta(si, _), D), ['IV-07']),
    memberchk('LP-04'-respuesta(no, _), D),
    evid_ids(E, Ids), memberchk('bitacora-00001', Ids).

test(vidal_no_pasa_a_gen_0240) :-
    r(cruzar("vidal", "LAB-B", "GEN", "02:40"), no, E),
    evid_ids(E, Ids), memberchk('tarjetas-00012', Ids),
    once(( member(ev('personal.csv', T), E), sub_string(T, _, _, _, "no tiene permiso para P4") )),
    once(( member(ev('energia.json', T2), E), sub_string(T2, _, _, _, "había energía") )).

test(almacen_helado_indicio_p8) :-
    r(puerta_abierta("P8", "corte", "corte"), si, E, info(Resumen, _)),
    once(sub_string(Resumen, _, _, _, "11.8 a -6.3")),
    once(sub_string(Resumen, _, _, _, "entre 01:50:00 y 02:00:00")),
    evid_ids(E, Ids), memberchk('temperatura-00005', Ids), memberchk('temperatura-00009', Ids).

test(cinco_de_seis_a_las_0220) :-
    r(fuera_de_modulos("02:20"), si, E, info(Resumen, _)),
    once(sub_string(Resumen, _, _, _, "5 de 6")),
    once(( member(ev('presencia.csv', T), E), sub_string(T, _, _, _, "vale para algún instante") )).

:- end_tests(anexo_a).

% --- Terminación con ciclos --------------------------------------------------------

:- begin_tests(terminacion).

test(llegada_en_el_anillo_termina) :-
    ev(M),
    call_with_time_limit(5, llegada(M, amplio, 'JS-01', 'COM', 6300, 'GEN', 100000, T, _)),
    T =:= 6300 + 2*120.

test(destino_imposible_con_ciclos_termina) :-
    ev(M),
    call_with_time_limit(5, \+ llegada(M, cierto, 'DV-02', 'LAB-B', 9700, 'GEN', 12000, _, _)).

test(caminos_simples_son_finitos) :-
    ev(M),
    call_with_time_limit(5, aggregate_all(count, preguntas:camino_simple(M, 'COM', 'EXT', ['COM'], _), N)),
    N > 0, N < 50.

test(con_puertas_extra_todo_termina) :-
    fixture(prueba_ciclos,
            [puertas_extra([puerta('P9', 'COM', 'LAB-B', no), puerta('P10', 'DOR', 'GEN', no),
                            puerta('P11', 'LAB-A', 'RAD', no), puerta('P12', 'GEN', 'COM', si)])], F),
    forall(member(X, ['IV-07', 'MR-03', 'DV-02', 'LP-04', 'AK-05', 'JS-01']),
           ( responder_con_limite(F, donde_pudo_estar(X, "01:30"), 10, respuesta(V, E), _),
             memberchk(V, [si, no, no_se_puede_saber]),
             E = [_|_], E \= [ev(sistema, _)] )),
    responder_con_limite(F, recorrido_en("IV-07", "COM", "EXT", 30), 10, respuesta(V2, _), _),
    memberchk(V2, [si, no]).

test(puerta_sin_lector_extra_quita_la_certeza) :-
    fixture(prueba_ciclos, [puertas_extra([puerta('P10', 'DOR', 'GEN', no)])], F),
    responder_con_limite(F, donde_pudo_estar("IV-07", "01:25"), 10, respuesta(si, _), info(R, _)),
    \+ sub_string(R, _, _, _, "con certeza").

:- end_tests(terminacion).

% --- Falso frente a no se puede saber -------------------------------------------------

:- begin_tests(falso_vs_no_se_sabe).

test(lector_con_energia_sin_registro_es_no) :-
    r(pudo_estar("IV-07", "DOR", "01:30", "01:30"), no, _).

test(registro_corrupto_es_no_se_puede_saber) :-
    r(puerta_abierta("P2", "00:40", "00:41"), no_se_puede_saber, E),
    evid_ids(E, Ids), memberchk('tarjetas-00007', Ids).

test(fuera_del_patron_corrupto_es_no) :-
    r(puerta_abierta("P2", "00:50", "00:51"), no, _).

% El registro corrupto no puede ser un cruce de Kimura consistente con
% el resto: no podría salir de LAB-A (P2 y P3 con lector, energía y sin
% registro) y a la 01:30 el sensor de LAB-A marca 0. Es "no", con evidencia.
test(corrupto_no_basta_para_poner_a_kimura_en_lab_a) :-
    r(recorrido_entre("kimura", "DOR", "00:40:15", "LAB-A", "00:42:30"), no, E),
    evid_ids(E, Ids), memberchk('presencia-00003', Ids).

test(corrupto_solo_puede_ser_ak05) :-
    ev(M), registro_corrupto(M, 'tarjetas-00007', Ts, P, A, B, _),
    Ts == ['AK-05'], P == 'P2', A == 'DOR', B == 'LAB-A'.

test(corrupto_no_ocurre_en_el_corte) :-
    \+ r(puerta_abierta("P2", "01:40", "01:49"), no_se_puede_saber, _).

test(entrar_desde_afuera_sin_registro_no_se_sabe) :-
    r(recorrido_entre("irene", "EXT", "02:30", "ALM", "02:35"), no_se_puede_saber, E),
    once(( member(ev(supuesto, T), E), sub_string(T, _, _, _, "desde afuera") )).

test(no_nunca_sale_por_falta_de_evidencia) :-
    r(pudo_estar("JS-01", "EXT", "corte", "corte"), si, _).

:- end_tests(falso_vs_no_se_sabe).

% --- Tiempo ---------------------------------------------------------------------------

:- begin_tests(tiempo).

test(dos_minutos_por_pasillo) :-
    ev(M), llegada(M, cierto, 'IV-07', 'GEN', 6000, 'ALM', 7000, T, _), T =:= 6120.

test(gen_a_ext_en_3_minutos_no_alcanza) :-
    r(recorrido_en("irene", "GEN", "EXT", 3), no, E),
    once(( member(ev(enunciado, T), E), sub_string(T, _, _, _, "2 minutos") )).

test(gen_a_ext_en_4_y_5_minutos_si) :-
    r(recorrido_en("irene", "GEN", "EXT", 4), si, _),
    r(recorrido_en("irene", "GEN", "EXT", 5), si, _).

test(com_a_ext_necesita_8_minutos) :-
    r(recorrido_en("irene", "COM", "EXT", 7), no, _, info(R, _)),
    once(sub_string(R, _, _, _, "al menos 8")).

:- end_tests(tiempo).

% --- Convención del lector: el registro marca la salida ----------------------------------

:- begin_tests(convencion_salida).

test(denegado_y_p3_de_dv02_son_consistentes) :-
    ev(M),
    cruce(M, 'tarjetas-00012', 'DV-02', 'P4', 'LAB-B', 'GEN', T1, denegado),
    cruce(M, 'tarjetas-00013', 'DV-02', 'P3', 'LAB-B', 'LAB-A', T2, valido),
    pasillo(D),
    % Con "llegada" habría salido de LAB-B en T2-120, antes de que lo denegaran ahí.
    T2 - D < T1,
    % Con "salida" sigue en LAB-B de T1 a T2 y la línea de tiempo es consistente.
    r(pudo_estar("DV-02", "LAB-B", "02:40:05", "02:40:05"), si, _),
    r(pudo_estar("DV-02", "LAB-B", "02:41:20", "02:41:20"), si, _),
    r(pudo_estar("DV-02", "LAB-A", "02:43:20", "02:43:20"), si, _).

test(dv02_en_el_pasillo_a_las_0220_00) :-
    ev(M), posible(M, 'DV-02', [], item(pasillo('P2'), 8400, 8400, []), si, _, _).

test(lineas_de_tiempo_consistentes) :-
    ev(M),
    forall(persona_c2(M, X),
           ( anclas(M, X, [item(L, I, _, _)|_]) -> posible_valor(M, X, [], item(L, I, I, []), si) ; true )).

:- end_tests(convencion_salida).

% --- Corte y palanca ----------------------------------------------------------------------

:- begin_tests(corte_y_palanca).

test(puertas_internas_desbloqueadas_en_el_corte) :-
    forall(member(P, ["P2", "P3", "P4", "P7"]), r(puerta_abierta(P, "01:50", "01:51"), si, _)).

test(sin_corte_y_sin_registro_no_abren) :-
    r(puerta_abierta("P3", "01:25", "01:35"), no, _).

test(p5_supuesto_algun_modulo) :-
    r(puerta_abierta("P5", "01:50", "01:51"), si, E),
    once(( member(ev(supuesto, T), E), sub_string(T, _, _, _, "al menos uno") )).

test(p5_bloqueada_si_se_exige_ambos_modulos) :-
    fixture(prueba_p5, [regla_corte(ambos_modulos)], F),
    responder_con_limite(F, puerta_abierta("P5", "01:50", "01:51"), 10, respuesta(no, _), _),
    responder_con_limite(F, puerta_abierta("P4", "01:50", "01:51"), 10, respuesta(si, _), _).

test(palanca_p8_desde_adentro_siempre) :-
    r(puerta_abierta("P8", "01:00", "01:05"), si, E),
    once(( member(ev(enunciado, T), E), sub_string(T, _, _, _, "palanca") )),
    ev(M),
    once(paso(M, cierto, 'IV-07', 'P8', 'ALM', 'EXT', 3600, 4000, 3600, _)),
    \+ paso(M, cierto, 'IV-07', 'P8', 'EXT', 'ALM', 3600, 4000, _, _).

test(p8_exterior_no_se_desbloquea_en_el_corte) :-
    ev(M), \+ puerta_en_corte(M, 'P8', _, _, _).

:- end_tests(corte_y_palanca).

% --- Tarjeta LP-04 --------------------------------------------------------------------------

:- begin_tests(tarjeta_lp04).

test(reportada_perdida_en_bitacora) :-
    ev(M), tarjeta_perdida(M, 'LP-04', E), evid_ids(E, Ids),
    memberchk('tarjetas-00008', Ids), memberchk('bitacora-00001', Ids).

test(no_ancla_a_petrov) :-
    ev(M), anclas(M, 'LP-04', As),
    \+ ( member(item(_, _, _, E), As), memberchk(ev('tarjetas-00008', _), E) ).

test(petrov_no_estaba_en_gen) :-
    r(pudo_estar("petrov", "GEN", "01:39:47", "01:39:47"), no, _).

test(por_tarjeta_y_por_registro_coinciden) :-
    r(quien_uso_tarjeta("LP-04"), V1, _),
    r(quien_uso_registro("tarjetas-00008"), V2, _),
    V1 == V2.

:- end_tests(tarjeta_lp04).

% --- Preguntas inválidas -------------------------------------------------------------------

:- begin_tests(invalidas).

test(persona_inexistente) :- r(donde_pudo_estar("juan", "01:30"), no, [ev('personal.csv', _)]).
test(modulo_inexistente) :- r(quien_pudo_estar("cocina", "01:30", "01:30"), no, [ev('estacion.csv', _)]).
test(puerta_inexistente) :- r(puerta_abierta("P9", "01:30", "01:40"), no, [ev('estacion.csv', _)]).
test(hora_invalida) :- r(donde_pudo_estar("irene", "25:00"), no_se_puede_saber, [ev(sistema, _)]).
test(minutos_invalidos) :- r(recorrido_en("irene", "GEN", "EXT", "cinco"), no_se_puede_saber, _).
test(registro_inexistente) :- r(quien_uso_registro("tarjetas-99999"), no, _).
test(duplicado_no_es_otro_movimiento) :- r(quien_uso_registro("tarjetas-00005"), no_se_puede_saber, _).
test(nombre_ambiguo_o_vacio) :- texto("", no_se_puede_saber).
test(texto_sin_forma) :- texto("hola profe, ¿cómo está?", no_se_puede_saber).
test(termino_desconocido) :- r(foo(bar), no_se_puede_saber, [_|_]).
test(sin_puerta_directa) :- r(cruzar("irene", "COM", "GEN", "01:30"), no, _).

test(limite_de_tiempo) :-
    ev(M),
    responder_con_limite(M, quien_pudo_estar("ALM", "00:00", "03:00"), 0.000001, respuesta(V, E), _),
    (   V == no_se_puede_saber -> E = [ev(sistema, _)] ; true ).

:- end_tests(invalidas).

% --- Determinismo -------------------------------------------------------------------------

:- begin_tests(determinismo).

test(misma_pregunta_misma_respuesta) :-
    forall(member(P, [quien_pudo_estar("ALM", "corte", "corte"), quien_uso_tarjeta("LP-04"),
                      donde_pudo_estar("MR-03", "02:20"), fuera_de_modulos("02:20")]),
           ( r(P, V1, E1, I1), r(P, V2, E2, I2), V1-E1-I1 == V2-E2-I2 )).

test(regenerar_da_la_misma_version) :-
    ev(M), M:version_evidencia(V),
    fixture(prueba_det, [], F), F:version_evidencia(V2),
    V == V2,
    P = quien_uso_registro("tarjetas-00008"),
    responder_con_limite(M, P, 10, R1, I1), responder_con_limite(F, P, 10, R2, I2),
    R1-I1 == R2-I2.

:- end_tests(determinismo).

% --- Toda respuesta trae evidencia --------------------------------------------------------

:- begin_tests(evidencia).

bateria([
    "¿Quién pudo estar en ALM entre 01:40 y 02:15?", "¿Dónde estaba Irene a la 01:30?",
    "¿Dónde pudo estar Valcárcel a las 02:20?", "¿Pudo Irene ir de GEN a EXT en 5 minutos?",
    "¿Quién pudo usar la tarjeta LP-04?", "¿Quién usó la tarjeta DV-02?",
    "¿Pudo Vidal pasar de LAB-B a GEN a las 02:40?", "¿Se pudo abrir P8 durante el corte?",
    "¿Se pudo abrir la puerta P4 entre 01:25 y 01:35?", "¿Quién estaba fuera de los módulos a las 02:20?",
    "¿Pudo Kimura ir de DOR a las 02:30 a LAB-A a las 02:35?", "¿Quién usó tarjetas-00007?",
    "¿Pudo Marta estar en RAD a las 01:37?", "¿Pudo Okafor estar en EXT durante el corte?",
    "¿Dónde estaba Petrov a las 02:00?", "¿Quién pudo estar en DOR a las 03:00?",
    "¿Pudo Daniel Vidal estar en GEN a las 02:50?", "¿Quién estaba fuera a las 01:50?",
    "¿Dónde estaba Juan a las 01:30?", "nada que ver"]).

test(todas_traen_evidencia) :-
    bateria(B),
    forall(member(T, B),
           ( texto(T, V, E),
             memberchk(V, [si, no, no_se_puede_saber]),
             E = [_|_],
             forall(member(X, E), ( X = ev(Id, Txt), atom(Id), string(Txt) )) )).

:- end_tests(evidencia).

% --- Sin assert ni retract ----------------------------------------------------------------

:- begin_tests(sin_estado_global).

prohibido(F) :- memberchk(F, [assert, asserta, assertz, retract, retractall, abolish,
                             nb_setval, b_setval, recorda, recordz, erase, flag]).

usa_prohibido(T) :-
    compound(T),
    (   functor(T, N, _), prohibido(N) -> true
    ;   T =.. [_|As], member(A, As), usa_prohibido(A)
    ).

test(logica_sin_assert_ni_retract) :-
    forall(member(F, ['estacion.pl', 'recorridos.pl', 'sensores.pl', 'preguntas.pl',
                      'parser.pl', 'generar_hechos.pl', 'servidor.pl']),
           ( ruta(F, P),
             setup_call_cleanup(open(P, read, S, [encoding(utf8)]),
                                leer_sin_prohibidos(S, F),
                                close(S)) )).

leer_sin_prohibidos(S, F) :-
    read_term(S, T, [syntax_errors(quiet), module(pruebas)]),
    (   T == end_of_file -> true
    ;   (   usa_prohibido(T) -> format(user_error, "~w usa estado global: ~q~n", [F, T]), fail ; true ),
        leer_sin_prohibidos(S, F)
    ).

:- end_tests(sin_estado_global).

% --- Parser -------------------------------------------------------------------------------

:- begin_tests(parser).

test(quien_entre) :- pregunta_texto("¿Quién pudo estar en ALM entre 01:40 y 02:15?", quien_pudo_estar("alm", "01:40", "02:15")).
test(donde_por_apellido) :- pregunta_texto("¿Dónde estaba Valcárcel a la 01:30?", donde_pudo_estar("valcarcel", "01:30")).
test(recorrido_minutos) :- pregunta_texto("¿Pudo Irene ir de GEN a EXT en 5 minutos?", recorrido_en("irene", "gen", "ext", 5)).
test(tarjeta) :- pregunta_texto("¿Quién pudo usar la tarjeta LP-04?", quien_uso_tarjeta("lp-04")).
test(registro) :- pregunta_texto("¿Quién usó tarjetas-00008?", quien_uso_registro("tarjetas-00008")).
test(puerta) :- pregunta_texto("¿Se pudo abrir P8 durante el corte?", puerta_abierta("p8", "corte", "corte")).
test(laboratorio) :- pregunta_texto("¿Pudo Marta Ruiz estar en el laboratorio A a las 01:30?", pudo_estar("marta ruiz", "laboratorio a", "01:30", "01:30")).
test(no_entendida) :- pregunta_texto("hola", no_entendida(_, _)).

:- end_tests(parser).
