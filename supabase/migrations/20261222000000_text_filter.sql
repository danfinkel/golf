-- Keeps offensive text off the Feed, as App Store guideline 1.2 requires.
-- Names, captions, comments and the text inside a shared round are checked
-- here, on the server, so no version of the app can skip it.
--
-- The words live in a table, so one can be added or removed without
-- shipping an app update:
--   insert into blocked_words (word) values ('example');
--   delete from blocked_words where word = 'example';
-- Only the dashboard (or service role) can read or change them.

create table public.blocked_words (
  -- Lowercase letters; a phrase has single spaces.
  word text primary key check (word ~ '^[a-z]+( [a-z]+)*$'),
  -- False: matches a whole word only, so "mishit" and "Scunthorpe" pass.
  -- True: matches inside longer words too.
  match_inside boolean not null default false
);
alter table public.blocked_words enable row level security;
revoke all on public.blocked_words from anon, authenticated;

insert into public.blocked_words (word, match_inside) values
  -- Strong profanity
  ('fuck', true), ('fck', false), ('fuk', false), ('fuking', false),
  ('shit', false), ('shits', false), ('shitty', false), ('shithead', false),
  ('bullshit', false), ('cunt', false), ('cunts', false),
  ('asshole', false), ('assholes', false), ('arsehole', false),
  ('bitch', false), ('bitches', false), ('cocksucker', true),
  ('dickhead', false), ('dickheads', false), ('wanker', false), ('twat', false),
  -- Slurs
  ('nigger', false), ('niggers', false), ('nigga', false), ('niggas', false),
  ('faggot', true), ('fag', false), ('fags', false),
  ('kike', false), ('kikes', false), ('spic', false), ('spics', false),
  ('chink', false), ('chinks', false), ('gook', false), ('gooks', false),
  ('wetback', false), ('wetbacks', false), ('raghead', false), ('towelhead', false),
  ('tranny', false), ('trannies', false), ('retard', false), ('retards', false),
  ('retarded', false),
  -- Sexual content
  ('porn', false), ('porno', false), ('pornhub', false), ('blowjob', false),
  ('blowjobs', false), ('handjob', false), ('dildo', false), ('cum', false),
  ('cumshot', false), ('jizz', false), ('pussy', false), ('tits', false),
  ('titties', false), ('whore', false), ('whores', false), ('slut', false),
  ('sluts', false), ('milf', false), ('nudes', false),
  -- Violence, threats and hate
  ('rape', false), ('raped', false), ('rapist', false),
  ('pedo', false), ('pedophile', false),
  ('kill yourself', false), ('kill urself', false), ('kys', false),
  ('i will kill you', false), ('heil hitler', false), ('white power', false);

-- Lowercases, undoes common disguises (sh1t, $hit, fuuuck) and leaves only
-- letters and single spaces. Plain numbers go first, so a 7175-yard course
-- isn't read as letters, and so does a ! that ends a word.
create function public.plain_words(t text) returns text
language sql immutable set search_path = '' as $$
  select ' ' || btrim(regexp_replace(
    regexp_replace(
      translate(
        regexp_replace(regexp_replace(lower(coalesce(t, '')), '!(?![a-z])', ' ', 'g'), '(?<![a-z0-9@$!])[0-9]+(?![a-z0-9@$!])', ' ', 'g'),
        '013457@$!áàâäãåéèêëíìîïóòôöõúùûüçñ',
        'oieastasiaaaaaaeeeeiiiiooooouuuucn'),
      '([a-z])\1{2,}', '\1', 'g'),
    '[^a-z]+', ' ', 'g')) || ' ';
$$;

create function public.is_offensive(t text) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.blocked_words b, (select public.plain_words(t) as words) w
    where case when b.match_inside then position(b.word in w.words) > 0
               else position(' ' || b.word || ' ' in w.words) > 0 end);
$$;
-- Only the triggers below use it.
revoke execute on function public.is_offensive(text) from anon, authenticated, public;

-- The app shows the message as it is and looks for the DP001 code.
create function public.refuse_offensive_text() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  checked text;
begin
  checked := case tg_table_name
    when 'profiles' then concat_ws(' ', to_jsonb(new) ->> 'username', to_jsonb(new) ->> 'display_name')
    when 'comments' then to_jsonb(new) ->> 'body'
    -- The course's name can come from a player's own file.
    when 'posts' then concat_ws(' ', to_jsonb(new) ->> 'caption', to_jsonb(new) ->> 'course_name',
                                to_jsonb(new) ->> 'summary')
  end;
  if public.is_offensive(checked) then
    raise exception using errcode = 'DP001', message = case tg_table_name
      when 'profiles' then 'That name isn''t allowed on the Feed. Try another.'
      else 'That has words that aren''t allowed on the Feed. Change them and try again.' end;
  end if;
  return new;
end $$;
revoke execute on function public.refuse_offensive_text() from anon, authenticated, public;

create trigger profiles_text_filter before insert or update of username, display_name on public.profiles
  for each row execute function public.refuse_offensive_text();
create trigger comments_text_filter before insert or update of body on public.comments
  for each row execute function public.refuse_offensive_text();
create trigger posts_text_filter before insert or update of caption, course_name, summary on public.posts
  for each row execute function public.refuse_offensive_text();
