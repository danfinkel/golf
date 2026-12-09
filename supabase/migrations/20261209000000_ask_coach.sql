-- "Ask the coach": usage records and caps for the ask-coach Edge Function,
-- which sends a round's or practice session's summary to Claude.
--
-- Only the Edge Function writes here, with the service role. Each question
-- is claimed before Claude is called (so the caps hold even when several
-- questions arrive at once), then finished with what it really cost, or
-- released if the call failed. Users can read their own rows.

create table public.ai_usage (
  id bigint generated always as identity primary key,
  user_id uuid not null references auth.users (id) on delete cascade,
  created_at timestamptz not null default now(),
  -- 'round' or 'practice'
  subject text not null check (subject in ('round', 'practice')),
  model text,
  input_tokens integer not null default 0,
  output_tokens integer not null default 0,
  cache_read_tokens integer not null default 0,
  cache_write_tokens integer not null default 0,
  -- Millionths of a US dollar, computed from the token counts.
  cost_micros bigint not null default 0,
  -- False until the answer came back.
  finished boolean not null default false
);

create index ai_usage_user_time on public.ai_usage (user_id, created_at desc);

alter table public.ai_usage enable row level security;

create policy ai_usage_read_own on public.ai_usage for select to authenticated
  using (user_id = (select auth.uid()));

revoke insert, update, delete on public.ai_usage from anon, authenticated;
revoke all on public.ai_usage from anon;

-- Claims one question for a user, or refuses when a cap is reached.
-- Returns the new row's id and what is left after this question.
-- Caps: questions in the last 24 hours, and dollars spent this calendar
-- month (UTC). Rows still in flight count as questions; their cost is
-- unknown until they finish.
create function public.ai_claim_question(
  p_user uuid, p_subject text, p_daily_questions integer, p_monthly_budget_micros bigint
) returns table (usage_id bigint, questions_left_today integer, budget_left_micros bigint)
language plpgsql security definer set search_path = '' as $$
declare
  asked_today integer;
  spent_month bigint;
begin
  -- One claim at a time per user, so two questions can't both take the last slot.
  perform pg_advisory_xact_lock(hashtextextended('ai_usage:' || p_user::text, 0));

  select count(*) into asked_today from public.ai_usage
    where user_id = p_user and created_at > now() - interval '24 hours';
  select coalesce(sum(cost_micros), 0) into spent_month from public.ai_usage
    where user_id = p_user and created_at >= date_trunc('month', now() at time zone 'utc') at time zone 'utc';

  if asked_today >= p_daily_questions then
    raise exception 'daily_limit' using errcode = 'P0001';
  end if;
  if spent_month >= p_monthly_budget_micros then
    raise exception 'monthly_limit' using errcode = 'P0001';
  end if;

  insert into public.ai_usage (user_id, subject) values (p_user, p_subject) returning id into usage_id;
  questions_left_today := p_daily_questions - asked_today - 1;
  budget_left_micros := p_monthly_budget_micros - spent_month;
  return next;
end $$;

-- Records what a claimed question cost.
create function public.ai_finish_question(
  p_usage_id bigint, p_model text, p_input integer, p_output integer,
  p_cache_read integer, p_cache_write integer, p_cost_micros bigint
) returns void
language sql security definer set search_path = '' as $$
  update public.ai_usage
     set model = p_model, input_tokens = p_input, output_tokens = p_output,
         cache_read_tokens = p_cache_read, cache_write_tokens = p_cache_write,
         cost_micros = p_cost_micros, finished = true
   where id = p_usage_id;
$$;

-- Gives back a claimed question whose call failed before costing anything.
create function public.ai_release_question(p_usage_id bigint) returns void
language sql security definer set search_path = '' as $$
  delete from public.ai_usage where id = p_usage_id and not finished;
$$;

revoke execute on function public.ai_claim_question(uuid, text, integer, bigint) from anon, authenticated, public;
revoke execute on function public.ai_finish_question(bigint, text, integer, integer, integer, integer, bigint) from anon, authenticated, public;
revoke execute on function public.ai_release_question(bigint) from anon, authenticated, public;
grant execute on function public.ai_claim_question(uuid, text, integer, bigint) to service_role;
grant execute on function public.ai_finish_question(bigint, text, integer, integer, integer, integer, bigint) to service_role;
grant execute on function public.ai_release_question(bigint) to service_role;
