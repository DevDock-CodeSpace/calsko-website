-- A plan's files open only for the people working on the plan (WA-196): group owners/admins, the
-- plan's lead and creator, people who can open a project with issues in the plan, whoever made the
-- file, and people it (or a folder above it) is shared with. The group's Plans folder, and anything
-- else in it (what a deleted plan left behind), shows only to people working on a plan. Everything
-- else in Files is unchanged.
--
-- Run against a local or rehearsal database, never production:
--   psql "<dev or local url>" -v ON_ERROR_STOP=1 -f supabase/tests/plan_files_visibility.sql

begin;

do $$
declare
  v_owner     uuid := gen_random_uuid();
  v_lead      uuid := gen_random_uuid();
  v_creator   uuid := gen_random_uuid();
  v_project   uuid := gen_random_uuid();  -- in the project that has the plan's issue
  v_outsider  uuid := gen_random_uuid();  -- in the group, in another project
  v_maker     uuid := gen_random_uuid();  -- outside the plan, made one file in it
  v_guest     uuid := gen_random_uuid();  -- outside the plan, a subfolder is shared with them
  v_team      uuid := gen_random_uuid();
  v_plan      uuid := gen_random_uuid();
  v_empty     uuid := gen_random_uuid();  -- a plan with no issues yet
  v_space     uuid := gen_random_uuid();
  v_other     uuid := gen_random_uuid();
  v_folder    uuid;
  v_root      uuid;
  v_brief     uuid;
  v_board     uuid;
  v_doc       uuid;
  v_made      uuid;
  v_sub       uuid;
  v_sub_doc   uuid;
  v_shared    uuid;
  v_group_doc uuid;
  v_space_doc uuid;
  v_empty_brief uuid;
  v_left      uuid;
  v_fail      text[] := '{}';
  v_checks    integer := 0;
  v_n         integer;
  v_ok        boolean;
  v_level     smallint;
  v_seen      text;
  r record;
begin
  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data)
  select u, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated',
         'plan-files-check-' || u || '@example.test', '{}'::jsonb
    from unnest(array[v_owner, v_lead, v_creator, v_project, v_outsider, v_maker, v_guest]) as u;

  insert into public.teams (id, name, slug, type, created_by)
  values (v_team, 'Plan files check', 'plan-files-' || left(v_team::text, 8), 'general', v_owner);
  insert into public.team_members (team_id, user_id, role) values (v_team, v_owner, 'owner')
  on conflict (team_id, user_id) do update set role = excluded.role;
  insert into public.team_members (team_id, user_id, role)
  select v_team, u, 'member' from unnest(array[v_lead, v_creator, v_project, v_outsider, v_maker, v_guest]) as u;

  insert into public.workspaces (id, team_id, title, type, created_by)
  values (v_space, v_team, 'Plan project', 'general', v_owner),
         (v_other, v_team, 'Other project', 'general', v_owner);
  insert into public.workspace_members (workspace_id, user_id, role)
  values (v_space, v_project, 'member'), (v_other, v_outsider, 'member'),
         (v_other, v_maker, 'member'), (v_other, v_guest, 'member');

  perform set_config('devdock.plan_whiteboard', 'on', true);
  insert into public.plans (id, team_id, name, lead_id, created_by)
  values (v_plan, v_team, 'Launch', v_lead, v_creator), (v_empty, v_team, 'Someday', v_lead, v_creator);
  perform set_config('devdock.plan_whiteboard', '', true);
  insert into public.issues (workspace_id, title, plan_id, created_by) values (v_space, 'Plan issue', v_plan, v_owner);

  select p.folder_id, p.brief_id, p.whiteboard_id into v_folder, v_brief, v_board from public.plans p where p.id = v_plan;
  select p.brief_id into v_empty_brief from public.plans p where p.id = v_empty;
  select f.id into v_root from public.doc_folders f where f.team_id = v_team and f.is_plans_root;

  perform set_config('devdock.plan_files', 'on', true);
  insert into public.documents (team_id, workspace_id, folder_id, title, created_by)
  values (v_team, null, v_folder, 'Plan notes', v_lead) returning id into v_doc;
  insert into public.documents (team_id, workspace_id, folder_id, title, created_by)
  values (v_team, null, v_folder, 'Made by an outsider', v_maker) returning id into v_made;
  insert into public.doc_folders (team_id, workspace_id, parent_id, name, created_by)
  values (v_team, null, v_folder, 'Shared part', v_lead) returning id into v_sub;
  insert into public.documents (team_id, workspace_id, folder_id, title, created_by)
  values (v_team, null, v_sub, 'In the shared part', v_lead) returning id into v_sub_doc;
  insert into public.documents (team_id, workspace_id, folder_id, title, created_by)
  values (v_team, null, v_folder, 'Shared doc', v_lead) returning id into v_shared;
  -- A folder a deleted plan left behind in the Plans folder (no plan any more).
  insert into public.doc_folders (team_id, workspace_id, parent_id, name, created_by)
  values (v_team, null, v_root, 'Left behind', v_owner) returning id into v_left;
  insert into public.documents (team_id, workspace_id, folder_id, title, created_by)
  values (v_team, null, v_left, 'Left behind doc', v_owner);
  perform set_config('devdock.plan_files', '', true);
  insert into public.documents (team_id, workspace_id, title, created_by)
  values (v_team, null, 'Group doc', v_owner) returning id into v_group_doc;
  insert into public.documents (team_id, workspace_id, title, created_by)
  values (v_team, v_other, 'Other project doc', v_owner) returning id into v_space_doc;
  insert into public.file_shares (team_id, folder_id, user_id, role) values (v_team, v_sub, v_guest, 'viewer');
  insert into public.file_shares (team_id, document_id, user_id, role) values (v_team, v_shared, v_outsider, 'viewer');

  -- What each person sees of the group's files (by title), and whether the plan page offers its files.
  for r in
    select * from (values
      ('owner',    v_owner,    true,  array['Brief', 'Plan notes', 'Made by an outsider', 'In the shared part', 'Shared doc', 'Left behind doc', 'Group doc', 'Other project doc'], 2, 3, true),
      ('lead',     v_lead,     true,  array['Brief', 'Plan notes', 'Made by an outsider', 'In the shared part', 'Shared doc', 'Left behind doc', 'Group doc'], 2, 3, true),
      ('creator',  v_creator,  true,  array['Brief', 'Plan notes', 'Made by an outsider', 'In the shared part', 'Shared doc', 'Left behind doc', 'Group doc'], 2, 3, true),
      ('project',  v_project,  true,  array['Brief', 'Plan notes', 'Made by an outsider', 'In the shared part', 'Shared doc', 'Left behind doc', 'Group doc'], 1, 1, true),
      ('outsider', v_outsider, false, array['Shared doc', 'Group doc', 'Other project doc'], 0, 0, false),
      ('maker',    v_maker,    false, array['Made by an outsider', 'Group doc', 'Other project doc'], 0, 0, false),
      ('guest',    v_guest,    false, array['In the shared part', 'Group doc', 'Other project doc'], 0, 0, false)
    ) as t(person, user_id, sees_root, docs, briefs_of_plans, whiteboard_level, files_open)
  loop
    perform set_config('request.jwt.claims', json_build_object('role', 'authenticated', 'sub', r.user_id)::text, true);
    execute 'set local role authenticated';

    -- Docs (two Briefs when they work on both plans: the empty plan's lead and creator, and owners).
    execute 'select count(*) from public.documents d where d.team_id = $1 and d.title = ''Brief''' into v_n using v_team;
    v_checks := v_checks + 1;
    if v_n <> r.briefs_of_plans then
      v_fail := v_fail || format('%s sees %s Briefs, expected %s', r.person, v_n, r.briefs_of_plans);
    end if;
    execute 'select coalesce(array_agg(d.title order by d.title), ''{}'') = (select coalesce(array_agg(x order by x), ''{}'') from unnest($2::text[]) x where x <> ''Brief'')
               from public.documents d where d.team_id = $1 and d.title <> ''Brief'''
      into v_ok using v_team, r.docs;
    v_checks := v_checks + 1;
    if not v_ok then
      execute 'select string_agg(d.title, '', '' order by d.title) from public.documents d where d.team_id = $1' into v_seen using v_team;
      v_fail := v_fail || format('%s sees docs: %s', r.person, v_seen);
    end if;

    -- The Plans folder.
    execute 'select exists (select 1 from public.doc_folders f where f.id = $1)' into v_ok using v_root;
    v_checks := v_checks + 1;
    if v_ok is distinct from r.sees_root then
      v_fail := v_fail || format('%s sees the Plans folder: %s, expected %s', r.person, v_ok, r.sees_root);
    end if;

    -- The plan's whiteboard (its access level, 0 when unseen).
    v_level := null;
    execute 'select public.access_level(d) from public.diagrams d where d.id = $1' into v_level using v_board;
    v_checks := v_checks + 1;
    if coalesce(v_level, 0) <> r.whiteboard_level then
      v_fail := v_fail || format('%s whiteboard level %s, expected %s', r.person, coalesce(v_level, 0), r.whiteboard_level);
    end if;

    -- What the plan page asks.
    execute 'select public.plan_files_open(p) from public.plans p where p.id = $1' into v_ok using v_plan;
    v_checks := v_checks + 1;
    if v_ok is distinct from r.files_open then
      v_fail := v_fail || format('%s plan_files_open %s, expected %s', r.person, v_ok, r.files_open);
    end if;
    execute 'reset role';
  end loop;

  -- The project member doesn't work on the plan with no issues.
  perform set_config('request.jwt.claims', json_build_object('role', 'authenticated', 'sub', v_project)::text, true);
  execute 'set local role authenticated';
  execute 'select count(*) from public.documents where id = $1' into v_n using v_empty_brief;
  execute 'reset role';
  v_checks := v_checks + 1;
  if v_n <> 0 then v_fail := v_fail || text 'project member sees the Brief of a plan with no issues in their project'; end if;

  -- An outsider can't add a file to the plan's folder, change one, or start a plan's whiteboard.
  perform set_config('request.jwt.claims', json_build_object('role', 'authenticated', 'sub', v_outsider)::text, true);
  execute 'set local role authenticated';
  v_ok := false;
  begin
    execute 'insert into public.documents (team_id, workspace_id, folder_id, title) values ($1, null, $2, ''Sneaky'')' using v_team, v_folder;
  exception when insufficient_privilege then v_ok := true;
  end;
  v_checks := v_checks + 1;
  if not v_ok then v_fail := v_fail || text 'outsider added a doc to the plan folder'; end if;
  execute 'with u as (update public.documents set title = ''Changed'' where id = $1 returning 1) select count(*) from u' into v_n using v_doc;
  v_checks := v_checks + 1;
  if v_n <> 0 then v_fail := v_fail || text 'outsider renamed a plan doc'; end if;
  v_ok := false;
  begin
    execute 'select public.plan_whiteboard($1)' using v_plan;
  exception when insufficient_privilege then v_ok := true;
  end;
  v_checks := v_checks + 1;
  if not v_ok then v_fail := v_fail || text 'outsider started the plan whiteboard'; end if;
  execute 'select cardinality(doc_ids) from public.plan_files($1)' into v_n using v_plan;
  v_checks := v_checks + 1;
  if coalesce(v_n, 0) <> 0 then v_fail := v_fail || text 'outsider listed the plan''s files for deleting'; end if;
  execute 'reset role';

  -- The guest views the shared part (viewer share) but can't change it.
  perform set_config('request.jwt.claims', json_build_object('role', 'authenticated', 'sub', v_guest)::text, true);
  execute 'set local role authenticated';
  execute 'select public.access_level(d) from public.documents d where d.id = $1' into v_level using v_sub_doc;
  execute 'with u as (update public.documents set title = ''Changed'' where id = $1 returning 1) select count(*) from u' into v_n using v_sub_doc;
  execute 'reset role';
  v_checks := v_checks + 1;
  if coalesce(v_level, 0) <> 1 or v_n <> 0 then
    v_fail := v_fail || format('guest in the shared part: level %s and %s rows changed, expected 1 and 0', coalesce(v_level, 0), v_n);
  end if;

  -- The project member edits plan docs, as before.
  perform set_config('request.jwt.claims', json_build_object('role', 'authenticated', 'sub', v_project)::text, true);
  execute 'set local role authenticated';
  execute 'with u as (update public.documents set title = ''Plan notes 2'' where id = $1 returning 1) select count(*) from u' into v_n using v_doc;
  execute 'reset role';
  v_checks := v_checks + 1;
  if v_n <> 1 then v_fail := v_fail || text 'project member could not edit a plan doc'; end if;

  if cardinality(v_fail) > 0 then
    raise exception E'% of % checks failed:\n%', cardinality(v_fail), v_checks, array_to_string(v_fail, E'\n');
  end if;
  raise notice 'Plan files visibility: all % checks passed', v_checks;
end;
$$;

rollback;
