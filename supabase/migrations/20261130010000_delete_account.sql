-- Lets a signed-in user delete their own account from inside the app, as
-- the App Store requires. Deleting the auth user cascades to the profile,
-- posts, kudos, comments, follows and blocks. Reports they filed keep
-- nothing that points back to them. Supabase doesn't allow deleting
-- storage files with SQL, so once avatars can be uploaded the app must
-- remove the user's avatars/<id>/ files through the Storage API first.

create function public.delete_my_account() returns void
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := auth.uid();
begin
  if me is null then
    raise exception 'not signed in';
  end if;
  delete from auth.users where id = me;
end $$;

revoke execute on function public.delete_my_account() from anon, public;
grant execute on function public.delete_my_account() to authenticated;

-- A report must name something when it is filed, but it outlives what it
-- named: when a post, comment or profile is deleted its reference goes to
-- null. Move the "names something" rule from the table to the insert policy.
alter table public.reports drop constraint reports_check;
drop policy reports_insert on public.reports;
create policy reports_insert on public.reports for insert to authenticated
  with check (reporter_id = (select auth.uid()) and num_nonnulls(post_id, comment_id, profile_id) >= 1);

-- You can still see the profiles you blocked, so you can unblock them.
drop policy profiles_read on public.profiles;
create policy profiles_read on public.profiles for select to authenticated
  using (id = (select auth.uid())
         or not public.is_blocked(id, (select auth.uid()))
         or exists (select 1 from public.blocks b
                    where b.blocker_id = (select auth.uid()) and b.blocked_id = id));
