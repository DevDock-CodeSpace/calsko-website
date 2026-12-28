-- Retry behavior for group invites, shared by learning and development groups.
-- Run against a local or Dev database, never production:
--   psql "<dev or local URL>" -v ON_ERROR_STOP=1 -f supabase/tests/team_invite_retry.sql
--
-- Verifies that a successful single-use redemption can be retried by the same
-- member without consuming another use, while another person is still rejected.
-- All test data is rolled back.

begin;

create function pg_temp.run_as(p_user uuid, p_sql text)
returns text
language plpgsql
as $$
declare
  v_out text;
begin
  begin
    perform set_config('request.jwt.claims', json_build_object('role', 'authenticated', 'sub', p_user)::text, true);
    execute 'set local role authenticated';
    execute p_sql into v_out;
    execute 'reset role';
    perform set_config('request.jwt.claims', '', true);
    return coalesce(v_out, '<null>');
  exception when others then
    execute 'reset role';
    perform set_config('request.jwt.claims', '', true);
    return 'ERR:' || sqlstate;
  end;
end;
$$;

do $$
declare
  v_owner uuid := gen_random_uuid();
  v_invitee uuid := gen_random_uuid();
  v_other uuid := gen_random_uuid();
  v_team uuid;
  v_code text;
  v_out text;
  v_fail text[] := '{}';
  v_checks integer := 0;
  r record;
begin
  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data)
  values
    (v_owner, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'invite-owner-' || v_owner || '@example.test', '{}'::jsonb),
    (v_invitee, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'invite-retry-' || v_invitee || '@example.test', '{}'::jsonb),
    (v_other, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'invite-other-' || v_other || '@example.test', '{}'::jsonb);

  for r in
    select * from (values
      ('learning'::public.team_type),
      ('development'::public.team_type)
    ) as group_types(team_type)
  loop
    v_team := gen_random_uuid();
    insert into public.teams (id, name, slug, type, created_by)
    values (v_team, r.team_type::text || ' invite retry check', r.team_type::text || '-invite-' || left(v_team::text, 8), r.team_type, v_owner);
    insert into public.team_members (team_id, user_id, role)
    values (v_team, v_owner, 'owner')
    on conflict (team_id, user_id) do update set role = excluded.role;

    v_code := upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 12));
    v_code := substr(v_code, 1, 4) || '-' || substr(v_code, 5, 4) || '-' || substr(v_code, 9, 4);
    insert into public.team_invites (team_id, code, created_by, max_uses)
    values (v_team, v_code, v_owner, 1);

    v_out := pg_temp.run_as(v_invitee, format('select public.join_with_code(%L) ->> ''team_id''', v_code));
    v_checks := v_checks + 1;
    if v_out <> v_team::text then
      v_fail := v_fail || format('%s: first redemption joins the group, got %s', r.team_type, v_out);
    end if;

    v_checks := v_checks + 1;
    if not exists (
      select 1 from public.team_members m
      where m.team_id = v_team and m.user_id = v_invitee
    ) then
      v_fail := v_fail || format('%s: first redemption creates membership', r.team_type);
    end if;

    v_out := pg_temp.run_as(v_invitee, format('select public.join_with_code(%L) ->> ''team_id''', v_code));
    v_checks := v_checks + 1;
    if v_out <> v_team::text then
      v_fail := v_fail || format('%s: same member can retry, got %s', r.team_type, v_out);
    end if;

    v_checks := v_checks + 1;
    if (select i.use_count from public.team_invites i where i.code = v_code) <> 1 then
      v_fail := v_fail || format('%s: retry does not consume another use', r.team_type);
    end if;

    v_out := pg_temp.run_as(v_other, format('select public.join_with_code(%L) ->> ''team_id''', v_code));
    v_checks := v_checks + 1;
    if v_out <> 'ERR:P0001' then
      v_fail := v_fail || format('%s: exhausted invite is refused to another person, got %s', r.team_type, v_out);
    end if;
  end loop;

  if array_length(v_fail, 1) > 0 then
    raise exception E'team invite retry: % of % checks failed:\n  %', array_length(v_fail, 1), v_checks, array_to_string(v_fail, E'\n  ');
  end if;
  raise notice 'team invite retry: all % checks passed', v_checks;
end;
$$;

rollback;
