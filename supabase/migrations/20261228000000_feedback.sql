-- Feedback from the app's form and the web page. Nobody needs an account to
-- send it, and only the dashboard (or service role) can read it. See
-- "Feedback" in supabase/README.md for reading it and making GitHub issues.
--
-- Everything goes through send_feedback, which checks the text and limits how
-- much one network address, and everyone together, can send.

create table public.feedback (
  id bigint generated always as identity primary key,
  created_at timestamptz not null default now(),
  kind text not null check (kind in ('bug', 'idea')),
  message text not null check (char_length(message) between 1 and 4000),
  -- Only when they want a reply. Never copy it into a public issue.
  email text check (char_length(email) <= 254 and email ~ '^[^@[:space:]]+@[^@[:space:]]+$'),
  source text not null check (source in ('app', 'web')),
  app_version text check (char_length(app_version) <= 50),
  ios_version text check (char_length(ios_version) <= 50),
  -- For triage: the issue made from it, and whether it's dealt with.
  github_issue text,
  done boolean not null default false
);
alter table public.feedback enable row level security;
revoke all on public.feedback from anon, authenticated;

-- Who sent something in the past day, as a salted hash, for the limits. Kept
-- apart from the feedback, and never the address itself.
create table public.feedback_senders (
  sender text not null,
  sent_at timestamptz not null default now()
);
create index feedback_senders_time on public.feedback_senders (sent_at);
alter table public.feedback_senders enable row level security;
revoke all on public.feedback_senders from anon, authenticated;

create table public.feedback_salt (
  only_row boolean primary key default true check (only_row),
  salt text not null default gen_random_uuid()::text
);
insert into public.feedback_salt default values;
alter table public.feedback_salt enable row level security;
revoke all on public.feedback_salt from anon, authenticated;

-- The app and the page show DP002 and DP003 messages as they are.
create function public.send_feedback(
  p_kind text, p_message text, p_source text,
  p_email text default null, p_app_version text default null, p_ios_version text default null
) returns void
language plpgsql security definer set search_path = '' as $$
declare
  headers jsonb := nullif(current_setting('request.headers', true), '')::jsonb;
  address text;
  hashed text;
  clean_message text := btrim(coalesce(p_message, ''), E' \t\r\n');
  clean_email text := nullif(btrim(coalesce(p_email, '')), '');
begin
  if clean_message = '' then
    raise exception using errcode = 'DP002', message = 'Write a message first.';
  end if;
  if char_length(clean_message) > 4000 then
    raise exception using errcode = 'DP002', message = 'That''s too long. Keep it under 4,000 characters.';
  end if;
  if char_length(clean_email) > 254 or clean_email !~ '^[^@[:space:]]+@[^@[:space:]]+$' then
    raise exception using errcode = 'DP002', message = 'That email address doesn''t look right. Fix it or leave it out.';
  end if;

  -- Cloudflare, in front of Supabase, sets cf-connecting-ip. The start of
  -- x-forwarded-for can be made up by the sender, so it's only a fallback,
  -- and the limit for everyone together covers whatever gets past.
  address := coalesce(nullif(headers ->> 'cf-connecting-ip', ''),
                      nullif(btrim(split_part(headers ->> 'x-forwarded-for', ',', 1)), ''), 'unknown');
  select encode(sha256(convert_to(s.salt || address, 'UTF8')), 'hex') into hashed from public.feedback_salt s;

  -- One at a time, so messages sent together can't slip past the limits.
  perform pg_advisory_xact_lock(hashtextextended('feedback', 0));
  delete from public.feedback_senders where sent_at < now() - interval '1 day';
  if (select count(*) from public.feedback_senders) >= 200
     or (address <> 'unknown' and
         (select count(*) from public.feedback_senders
           where sender = hashed and sent_at > now() - interval '1 hour') >= 5) then
    raise exception using errcode = 'DP003', message = 'Too many messages just now. Try again later.';
  end if;

  insert into public.feedback (kind, message, email, source, app_version, ios_version)
    values (p_kind, clean_message, clean_email, p_source, p_app_version, p_ios_version);
  insert into public.feedback_senders (sender) values (hashed);
end $$;
revoke execute on function public.send_feedback(text, text, text, text, text, text) from public;
grant execute on function public.send_feedback(text, text, text, text, text, text) to anon, authenticated;
