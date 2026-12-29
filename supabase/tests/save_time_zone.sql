-- save_email_settings: zones are checked quickly, bad ones are left out, the other settings survive.
-- Run on Dev inside a transaction that is rolled back.
do $$
declare
  v_user uuid := gen_random_uuid();
  v_zone text;
  v_start timestamptz;
  r record;
begin
  insert into auth.users (id, email, aud, role) values (v_user, 'zz-tz@devdock.test', 'authenticated', 'authenticated');
  perform set_config('request.jwt.claims', json_build_object('sub', v_user, 'role', 'authenticated')::text, true);
  set local role authenticated;

  for r in select * from (values
    ('America/Chicago', 'America/Chicago'), ('Asia/Calcutta', 'Asia/Calcutta'), ('America/Argentina/Buenos_Aires', 'America/Argentina/Buenos_Aires'),
    ('Etc/GMT+5', 'Etc/GMT+5'), ('America/Port-au-Prince', 'America/Port-au-Prince'), ('UTC', 'UTC'),
    -- refused: the last good one stays
    ('Mars/Base', 'UTC'), ('ABC+3', 'UTC'), ('', 'UTC'), ('../etc/passwd', 'UTC'), (repeat('A', 60) || '/Bcdefgh', 'UTC'), (null, 'UTC')
  ) t(given, expected) loop
    perform public.save_email_settings(p_time_zone => r.given);
    select time_zone into v_zone from public.email_settings where user_id = v_user;
    assert v_zone = r.expected, format('%s gave %s', r.given, v_zone);
  end loop;

  perform public.save_email_settings(p_chat => false);
  perform public.save_email_settings(p_time_zone => 'Asia/Tokyo');
  select * into r from public.email_settings where user_id = v_user;
  assert not r.chat and r.reminders and r.meetings and r.time_zone = 'Asia/Tokyo', 'other settings changed';

  v_start := clock_timestamp();
  for i in 1..50 loop
    perform public.save_email_settings(p_time_zone => case when i % 2 = 0 then 'Europe/Paris' else 'Asia/Kolkata' end);
  end loop;
  raise notice 'average save: % ms', round(extract(epoch from clock_timestamp() - v_start) * 1000 / 50, 2);

  reset role;
  perform set_config('request.jwt.claims', '', true);
  begin
    perform public.save_email_settings(p_time_zone => 'UTC');
    raise exception 'signed out was allowed';
  exception when insufficient_privilege then null;
  end;
  raise notice 'save_time_zone: all passed';
end;
$$;
