-- =============================================================================
-- BORRADO TOTAL CONSERVANDO AL JUEZ
-- Deja la competición como recién instalada:
--   * Borra TODOS los datos: participantes (y sus cuentas de invitado),
--     equipos, duelos, misiones, carreras, alineaciones, selecciones de
--     cocineros, pistas, resultados e historial de puntos.
--   * Restaura los datos iniciales: los 4 equipos por defecto, los juegos de
--     duelo, las 5 modalidades con sus textos y puntos, y la configuración.
--   * Genera un NUEVO código de invitación y una NUEVA clave de la pantalla TV
--     (los QR y el enlace de la TV anteriores dejan de funcionar).
--   * Conserva SOLO al juez indicado abajo (su usuario y su acceso).
--
-- Uso: Supabase → SQL Editor → pega el script, pon el email del juez en la
-- línea marcada y pulsa Run. Si el email no existe o no es juez, no se borra nada.
-- ¡No lo ejecutes durante la fiesta!
--
-- Imágenes: las de Spaghetti (referencia y pistas) quedan en Storage. Supabase
-- no permite borrarlas con SQL: Storage → bucket «references» → selecciona la
-- carpeta «spaghetti» → Delete.
-- =============================================================================
begin;

-- ⚠️ Email del juez que se conserva -------------------------------------------
create temporary table _reset_admin on commit drop as
select u.id as user_id from auth.users u
where lower(u.email) = lower('TU_EMAIL@ejemplo.com');                 -- ← CAMBIA AQUÍ
-- -----------------------------------------------------------------------------

do $$
begin
  if (select count(*) from _reset_admin) <> 1 then
    raise exception 'No existe ningún usuario con ese email. No se ha borrado nada.';
  end if;
  if not exists (select 1 from public.admins a join _reset_admin r on r.user_id = a.user_id) then
    raise exception 'Ese usuario no es juez (no está en public.admins). No se ha borrado nada.';
  end if;
end $$;

-- El historial de puntos es inmutable: se permite borrarlo solo en esta transacción
set local birthday_cup.allow_reset = 'on';

-- 1. Resultados, historial y actividad
delete from public.score_events;
delete from public.mission_discoveries;
delete from public.missions;
delete from public.duel_players;
delete from public.duels;
delete from public.crash_race_results;
delete from public.crash_lineups;
delete from public.crash_lineup_meta;
delete from public.crash_races;
delete from public.overcooked_results;
delete from public.overcooked_rosters;
delete from public.overcooked_roster_meta;
delete from public.spaghetti_results;
delete from public.spaghetti_hints;

-- 2. Participantes y equipos
delete from public.player_sessions;
delete from public.player_access_codes;
delete from public.players;
delete from public.teams;
delete from public.duel_games;

-- 3. Cuentas: se conserva solo el juez (los invitados son usuarios anónimos de Supabase Auth)
delete from public.admins where user_id not in (select user_id from _reset_admin);
delete from auth.users where id not in (select user_id from _reset_admin);

-- 4. Configuración por defecto (nuevo código de invitación y nueva clave de TV)
delete from public.challenges;
delete from public.competition_settings;
delete from public.tv_settings;
delete from public.spaghetti_state;
insert into public.competition_settings (id) values (1);
insert into public.tv_settings (id) values (1);
insert into public.spaghetti_state (id) values (1);

-- 5. Datos iniciales (idénticos a la instalación)
insert into public.teams (name, color, sort_order) values
  ('Equipo Rojo', '#EF4444', 1),
  ('Equipo Azul', '#3B82F6', 2),
  ('Equipo Verde', '#22C55E', 3),
  ('Equipo Naranja', '#F97316', 4)
on conflict do nothing;

insert into public.duel_games (name, sort_order) values
  ('Ajedrez', 1), ('Molino', 2), ('Damas', 3), ('Damas chinas Diamond', 4)
on conflict do nothing;

insert into public.challenges (kind, name, tagline, description, rules, sort_order, config) values
(
  'crash', 'Crash Team Racing Nitro-Fueled', 'Torneo de carreras',
  'Torneo de carreras por relevos: cada equipo elige un piloto distinto para cada carrera.',
  E'• Cada equipo presenta tantos pilotos como carreras tenga el torneo y fija su orden.\n'
  '• Los bots no cuentan: solo importa la posición entre los jugadores humanos.\n'
  '• Puntos por carrera: 1º humano 20 · 2º 15 · 3º 10 · 4º 5.\n'
  '• La carrera de entrenamiento no da puntos.',
  1, '{"race_count": 0, "points": [20, 15, 10, 5]}'
),
(
  'overcooked', 'Overcooked', 'Competición por puntuación',
  'Cada equipo juega una partida oficial en el mismo nivel y con las mismas condiciones.',
  E'• Todos los equipos juegan el mismo nivel y con el mismo número de cocineros.\n'
  '• Hay una partida de entrenamiento que no puntúa.\n'
  '• Clasificación por puntuación final: 1º 40 · 2º 30 · 3º 20 · 4º 10.\n'
  '• Los empates reciben los puntos de su posición.',
  2, '{"points": [40, 30, 20, 10], "level": "", "conditions": "", "players_per_team": 2}'
),
(
  'duels', 'Duelos', 'Enfrentamientos de mesa',
  'Retos entre jugadores de distintos equipos en juegos de mesa. Avisa al juez ANTES de empezar.',
  E'• El juez registra el duelo antes de empezar: si no está registrado, no puntúa.\n'
  '• 1 contra 1 (equipos distintos): el ganador suma 15 puntos.\n'
  '• Multijugador (3 o más): 1º 15 · 2º 8 · resto 0.\n'
  '• Máximo 3 duelos puntuables por jugador.',
  3, '{"points_1v1": 15, "points_multi": [15, 8], "limit_per_player": 3}'
),
(
  'missions', 'Misiones secretas', 'Retos individuales',
  'Cada jugador recibe misiones secretas. ¡Que no te descubran!',
  E'• Tus misiones son secretas: solo tú y el juez las conocéis.\n'
  '• Cada misión validada suma 5 puntos a tu equipo.\n'
  '• Si sospechas que alguien de otro equipo está haciendo una misión, acúsale: si aciertas, tu equipo suma 5 puntos.\n'
  '• Una misión ya completada y validada no puede descubrirse.',
  4, '{"reward_default": 5, "discovery_points": 5, "limit_per_player": 3}'
),
(
  'spaghetti', 'Spaghetti & Marshmallow', 'Desafío de construcción',
  'Reproducid la estructura de la imagen de referencia con espaguetis y nubes en 30 minutos.',
  E'• Todos los equipos tienen los mismos materiales.\n'
  '• El cronómetro es común y lo controla el juez.\n'
  '• Al terminar el tiempo, ¡manos fuera de la estructura!\n'
  '• Clasificación del juez: 1º 50 · 2º 35 · 3º 20 · 4º 10.',
  5, '{"points": [50, 35, 20, 10], "duration_minutes": 30}'
)
on conflict (kind) do nothing;


-- Calendario de pistas de Spaghetti (migración 0008)
update public.challenges
   set config = jsonb_build_object('hints_first_minutes', 1, 'hints_interval_minutes', 3) || config
 where kind = 'spaghetti';

-- Resumen: debe salir 1 juez y todo lo demás en su estado inicial
select (select count(*) from public.admins) as jueces,
       (select count(*) from auth.users) as usuarios,
       (select count(*) from public.players) as participantes,
       (select count(*) from public.teams) as equipos,
       (select count(*) from public.score_events) as movimientos,
       (select invite_code from public.competition_settings) as nuevo_codigo_invitacion;

commit;
