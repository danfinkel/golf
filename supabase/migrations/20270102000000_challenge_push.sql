-- Notifications for Compete: where to send them, and which are due.
--
-- The phone asks the challenge-push function to send, naming only the
-- challenge. Who hears and what it says is decided here, from what has
-- actually happened, and each notification goes out once, so the function
-- can't be used to pester anyone.

create table public.push_tokens (
  -- Apple's address for the app on one phone. It can change hands when
  -- someone else signs in there, so the token is the key, not the golfer.
  token text primary key check (token ~ '^[0-9a-f]{32,200}$'),
  user_id uuid not null references public.profiles on delete cascade,
  -- Debug builds run from Xcode use Apple's test server.
  sandbox boolean not null default false,
  updated_at timestamptz not null default now()
);
create index push_tokens_user_idx on public.push_tokens (user_id);

create table public.challenge_pushes (
  challenge_id uuid not null references public.challenges on delete cascade,
  recipient_id uuid not null references public.profiles on delete cascade,
  -- Who it's about.
  sender_id uuid not null references public.profiles on delete cascade,
  kind text not null check (kind in ('dare', 'played')),
  sent_at timestamptz not null default now(),
  primary key (challenge_id, recipient_id, sender_id, kind)
);

alter table public.push_tokens enable row level security;
alter table public.challenge_pushes enable row level security;
revoke all on public.push_tokens, public.challenge_pushes from anon, authenticated;

create function public.save_push_token(token text, sandbox boolean default false) returns void
language plpgsql security definer set search_path = '' as $$
#variable_conflict use_variable
begin
  if not exists (select 1 from public.profiles where id = auth.uid()) then raise exception 'not signed in'; end if;
  insert into public.push_tokens as t (token, user_id, sandbox) values (token, auth.uid(), sandbox)
  on conflict on constraint push_tokens_pkey do update
    set user_id = excluded.user_id, sandbox = excluded.sandbox, updated_at = now();
end $$;

-- Signing out: this phone stops hearing about the account.
create function public.remove_push_token(token text) returns void
language sql security definer set search_path = '' as $$
  delete from public.push_tokens t where t.token = remove_push_token.token and t.user_id = auth.uid();
$$;

-- What `sender` has done in a challenge that someone hasn't been told about,
-- one row per phone. Marks them as told. For the challenge-push function only.
create function public.claim_challenge_pushes(sender uuid, challenge uuid)
returns table (token text, sandbox boolean, title text, body text)
language sql security definer set search_path = '' as $$
  with c as (
    select ch.*, pr.display_name as sender_name, target.entry as target_entry, mine.entry as sender_entry,
           coalesce(ch.course, 'Any course') || ', ' || case ch.holes when 'front' then 'front 9' when 'back' then 'back 9'
             when 'nine' then '9 holes' else '18 holes' end as place
    from public.challenges ch
    join public.challenge_players mine on mine.challenge_id = ch.id and mine.player_id = sender
    join public.challenge_players target on target.challenge_id = ch.id and target.player_id = ch.target_id
    join public.profiles pr on pr.id = sender
    where ch.id = challenge
  ), due as (
    select p.player_id as recipient, 'dare' as kind from c
    join public.challenge_players p on p.challenge_id = c.id and p.status = 'invited'
    where c.creator_id = sender and c.target_id = sender
    union all
    select c.target_id, 'played' from c where c.target_id <> sender and c.sender_entry is not null
  ), claimed as (
    insert into public.challenge_pushes (challenge_id, recipient_id, sender_id, kind)
    select challenge, due.recipient, sender, due.kind from due
    where not public.is_blocked(sender, due.recipient)
    on conflict do nothing
    returning recipient_id, kind
  )
  select t.token, t.sandbox,
         case claimed.kind when 'dare' then c.sender_name || ' dares you to beat ' || (c.target_entry ->> 'gross')
           else c.sender_name || ' took on your ' || (c.target_entry ->> 'gross') end,
         case claimed.kind when 'dare' then c.place || '. You have ' || ceil(extract(epoch from c.ends_at - now()) / 86400)::int || ' days.'
           else 'Open to see how it went.' end
  from claimed cross join c join public.push_tokens t on t.user_id = claimed.recipient_id;
$$;

revoke execute on function public.save_push_token(text, boolean) from anon, public;
grant execute on function public.save_push_token(text, boolean) to authenticated;
revoke execute on function public.remove_push_token(text) from anon, public;
grant execute on function public.remove_push_token(text) to authenticated;
revoke execute on function public.claim_challenge_pushes(uuid, uuid) from anon, authenticated, public;
grant execute on function public.claim_challenge_pushes(uuid, uuid) to service_role;
