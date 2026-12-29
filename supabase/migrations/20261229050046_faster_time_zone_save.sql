-- Saving the browser's time zone at sign-in sometimes failed: the check that the name exists read
-- pg_timezone_names, which opens every time zone file on the server (0.65 s on average on live, 7 s at
-- worst, against a limit of 8 s for signed-in people). Now a zone that is already saved isn't checked
-- again, and a new one is tried by itself. Same signature, so open tabs keep working.
create or replace function public.save_email_settings(
  p_reminders boolean default null,
  p_meetings boolean default null,
  p_time_zone text default null,
  p_chat boolean default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user uuid := (select auth.uid());
  v_zone text;
begin
  if v_user is null then
    raise exception 'not_authenticated' using errcode = '42501';
  end if;

  -- Region/City names, or UTC/GMT: Postgres also takes made-up offsets such as 'ABC+3', which aren't names.
  -- An unknown zone is left out, as before; the other settings are still saved.
  if p_time_zone ~ '^([A-Za-z_]+(/[A-Za-z0-9_+-]+)+|UTC|GMT)$' and char_length(p_time_zone) <= 64
     and not exists (select 1 from public.email_settings s where s.user_id = v_user and s.time_zone = p_time_zone) then
    begin
      perform pg_catalog.timezone(p_time_zone, pg_catalog.now());
      v_zone := p_time_zone;
    exception when invalid_parameter_value then
      v_zone := null;
    end;
  end if;

  insert into public.email_settings as s (user_id, reminders, meetings, chat, time_zone)
  values (v_user, coalesce(p_reminders, true), coalesce(p_meetings, true), coalesce(p_chat, true), v_zone)
  on conflict (user_id) do update set
    reminders = coalesce(p_reminders, s.reminders),
    meetings  = coalesce(p_meetings, s.meetings),
    chat      = coalesce(p_chat, s.chat),
    time_zone = coalesce(v_zone, s.time_zone)
  where (s.reminders, s.meetings, s.chat, s.time_zone) is distinct from
        (coalesce(p_reminders, s.reminders), coalesce(p_meetings, s.meetings), coalesce(p_chat, s.chat), coalesce(v_zone, s.time_zone));
end;
$$;
