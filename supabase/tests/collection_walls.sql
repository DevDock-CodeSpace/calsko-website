-- Collection walls: group-level files, folders, channels, group meetings and plans put in a collection
-- open only for the people in it (owners/admins, the people the collection lists, members of its
-- projects and courses), plus whoever made a file and people it or a folder above it is shared with.
-- Things in no collection stay open to the whole group.
--
-- Run against a local or rehearsal database, never production:
--   psql "<dev or local url>" -v ON_ERROR_STOP=1 -f supabase/tests/collection_walls.sql

begin;

do $$
declare
  v_owner    uuid := gen_random_uuid();
  v_dev      uuid := gen_random_uuid();  -- listed in Development
  v_devws    uuid := gen_random_uuid();  -- not listed, a member of a Development project
  v_learn    uuid := gen_random_uuid();  -- listed in Learning
  v_loose    uuid := gen_random_uuid();  -- in no collection; a Development subfolder is shared with them
  v_team     uuid := gen_random_uuid();
  c_dev      uuid := gen_random_uuid();
  c_learn    uuid := gen_random_uuid();
  ws_dev     uuid := gen_random_uuid();
  ws_learn   uuid := gen_random_uuid();
  v_dev_doc  uuid;
  v_folder   uuid;
  v_sub      uuid;
  v_sub_doc  uuid;
  v_in_doc   uuid;
  v_board    uuid;
  v_general  uuid;
  v_channel  uuid;
  v_message  uuid;
  v_meeting  uuid;
  v_dev_plan uuid;
  v_shared_plan uuid;
  v_issue    uuid;
  v_fail     text[] := '{}';
  v_checks   integer := 0;
  v_n        integer;
  v_ok       boolean;
  v_id       uuid;
  v_seen     text;
  v_emails   text[];
  r record;
begin
  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data)
  select u, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated',
         'walls-check-' || u || '@example.test', '{}'::jsonb
    from unnest(array[v_owner, v_dev, v_devws, v_learn, v_loose]) as u;

  insert into public.teams (id, name, slug, type, created_by)
  values (v_team, 'Walls check', 'walls-' || left(v_team::text, 8), 'general', v_owner);
  insert into public.team_members (team_id, user_id, role) values (v_team, v_owner, 'owner')
  on conflict (team_id, user_id) do update set role = excluded.role;
  insert into public.team_members (team_id, user_id, role)
  select v_team, u, 'member' from unnest(array[v_dev, v_devws, v_learn, v_loose]) as u;

  insert into public.workspace_collections (id, team_id, name, type, created_by)
  values (c_dev, v_team, 'Development', 'development', v_owner), (c_learn, v_team, 'Learning', 'learning', v_owner);
  insert into public.workspace_collection_members (collection_id, user_id) values (c_dev, v_dev), (c_learn, v_learn);
  insert into public.workspaces (id, team_id, title, type, created_by, access, collection_id)
  values (ws_dev, v_team, 'Dev project', 'general', v_owner, 'members', c_dev),
         (ws_learn, v_team, 'Course', 'general', v_owner, 'collection', c_learn);
  insert into public.workspace_members (workspace_id, user_id, role) values (ws_dev, v_devws, 'member');

  -- ---------------------------------------------------------------- files
  insert into public.documents (team_id, workspace_id, title, created_by, collection_id)
  values (v_team, null, 'Dev doc', v_owner, c_dev) returning id into v_dev_doc;
  insert into public.doc_folders (team_id, workspace_id, parent_id, name, created_by, collection_id)
  values (v_team, null, null, 'Dev folder', v_owner, c_dev) returning id into v_folder;
  -- Inside a folder: its collection, whatever was asked.
  insert into public.documents (team_id, workspace_id, folder_id, title, created_by, collection_id)
  values (v_team, null, v_folder, 'Dev folder doc', v_owner, null) returning id into v_in_doc;
  insert into public.doc_folders (team_id, workspace_id, parent_id, name, created_by)
  values (v_team, null, v_folder, 'Dev sub', v_owner) returning id into v_sub;
  insert into public.documents (team_id, workspace_id, folder_id, title, created_by)
  values (v_team, null, v_sub, 'Dev sub doc', v_owner) returning id into v_sub_doc;
  insert into public.documents (team_id, workspace_id, title, created_by, collection_id)
  values (v_team, null, 'Learn doc', v_owner, c_learn),
         (v_team, null, 'Group doc', v_owner, null),
         (v_team, null, 'Made by learner', v_learn, c_dev);
  insert into public.documents (team_id, workspace_id, title, created_by)
  values (v_team, ws_dev, 'Dev project doc', v_owner);
  insert into public.diagrams (team_id, workspace_id, title, created_by, collection_id)
  values (v_team, null, 'Dev board', v_owner, c_dev) returning id into v_board;
  insert into public.file_shares (team_id, folder_id, user_id, role) values (v_team, v_sub, v_loose, 'viewer');

  select count(*) into v_n from public.documents where id in (v_in_doc, v_sub_doc) and collection_id = c_dev;
  v_checks := v_checks + 1;
  if v_n <> 2 then v_fail := v_fail || text 'items in a Development folder did not take its collection'; end if;

  -- ---------------------------------------------------------------- chat, meetings, plans
  select c.id into v_general from public.conversations c where c.team_id = v_team and c.kind = 'channel' and lower(c.name) = 'general';
  if v_general is null then
    insert into public.conversations (team_id, kind, name, created_by) values (v_team, 'channel', 'general', v_owner) returning id into v_general;
  end if;
  insert into public.conversations (team_id, kind, name, created_by, collection_id)
  values (v_team, 'channel', 'dev-chat', v_owner, c_dev) returning id into v_channel;
  insert into public.messages (conversation_id, team_id, author_id, client_id, body, content)
  values (v_channel, v_team, v_owner, gen_random_uuid(), '{}'::jsonb, 'Dev secret') returning id into v_message;
  insert into public.messages (conversation_id, team_id, author_id, client_id, body, content)
  values (v_general, v_team, v_owner, gen_random_uuid(), '{}'::jsonb, 'Hello all');

  insert into public.live_sessions (team_id, workspace_id, title, starts_at, ends_at, created_by, collection_id)
  values (v_team, null, 'Dev standup', now() + interval '1 day', now() + interval '1 day 1 hour', v_owner, c_dev)
  returning id into v_meeting;
  insert into public.live_sessions (team_id, workspace_id, title, starts_at, ends_at, created_by)
  values (v_team, null, 'All hands', now() + interval '1 day', now() + interval '1 day 1 hour', v_owner);

  perform set_config('devdock.plan_whiteboard', 'on', true);
  insert into public.plans (team_id, name, created_by, lead_id, collection_id)
  values (v_team, 'Dev plan', v_owner, v_owner, c_dev) returning id into v_dev_plan;
  insert into public.plans (team_id, name, created_by, lead_id, collection_id)
  values (v_team, 'Shared plan', v_owner, v_owner, c_dev) returning id into v_shared_plan;
  insert into public.plans (team_id, name, created_by, lead_id) values (v_team, 'Open plan', v_owner, v_owner);
  perform set_config('devdock.plan_whiteboard', '', true);
  -- A course's issue in the Development "Shared plan": the course's people work on it, so they see it.
  insert into public.issues (workspace_id, title, plan_id, created_by) values (ws_learn, 'Course issue', v_shared_plan, v_owner)
  returning id into v_issue;

  -- ---------------------------------------------------------------- what each person sees
  for r in
    select * from (values
      ('owner', v_owner,
        array['Dev doc', 'Dev folder doc', 'Dev project doc', 'Dev sub doc', 'Group doc', 'Learn doc', 'Made by learner'],
        true, true, array['All hands', 'Dev standup'], array['Dev plan', 'Open plan', 'Shared plan']),
      ('dev', v_dev,
        array['Dev doc', 'Dev folder doc', 'Dev sub doc', 'Group doc', 'Made by learner'],
        true, true, array['All hands', 'Dev standup'], array['Dev plan', 'Open plan', 'Shared plan']),
      ('dev project member', v_devws,
        array['Dev doc', 'Dev folder doc', 'Dev project doc', 'Dev sub doc', 'Group doc', 'Made by learner'],
        true, true, array['All hands', 'Dev standup'], array['Dev plan', 'Open plan', 'Shared plan']),
      ('learner', v_learn,
        array['Group doc', 'Learn doc', 'Made by learner'],
        false, false, array['All hands'], array['Open plan', 'Shared plan']),
      ('loose', v_loose,
        array['Dev sub doc', 'Group doc'],
        false, false, array['All hands'], array['Open plan'])
    ) as t(person, user_id, docs, sees_board, sees_channel, meetings, plans)
  loop
    perform set_config('request.jwt.claims', json_build_object('role', 'authenticated', 'sub', r.user_id)::text, true);
    execute 'set local role authenticated';

    execute 'select coalesce(array_agg(d.title order by d.title), ''{}'') = $2 from public.documents d where d.team_id = $1 and d.title <> ''Brief'''
      into v_ok using v_team, r.docs;
    v_checks := v_checks + 1;
    if not v_ok then
      execute 'select string_agg(d.title, '', '' order by d.title) from public.documents d where d.team_id = $1 and d.title <> ''Brief''' into v_seen using v_team;
      v_fail := v_fail || format('%s sees docs: %s', r.person, v_seen);
    end if;

    execute 'select exists (select 1 from public.diagrams g where g.id = $1)' into v_ok using v_board;
    v_checks := v_checks + 1;
    if v_ok is distinct from r.sees_board then v_fail := v_fail || format('%s sees the Development whiteboard: %s', r.person, v_ok); end if;

    execute 'select exists (select 1 from public.doc_folders f where f.id = $1)' into v_ok using v_folder;
    v_checks := v_checks + 1;
    if v_ok is distinct from r.sees_board then v_fail := v_fail || format('%s sees the Development folder: %s', r.person, v_ok); end if;

    execute 'select exists (select 1 from public.conversations c where c.id = $1)' into v_ok using v_channel;
    v_checks := v_checks + 1;
    if v_ok is distinct from r.sees_channel then v_fail := v_fail || format('%s sees the Development channel: %s', r.person, v_ok); end if;
    execute 'select count(*) from public.messages m where m.conversation_id = $1' into v_n using v_channel;
    v_checks := v_checks + 1;
    if (v_n > 0) is distinct from r.sees_channel then v_fail := v_fail || format('%s reads %s Development messages', r.person, v_n); end if;
    execute 'select count(*) from public.messages m where m.conversation_id = $1' into v_n using v_general;
    v_checks := v_checks + 1;
    if v_n <> 1 then v_fail := v_fail || format('%s reads %s messages in #general, expected 1', r.person, v_n); end if;
    execute 'select count(*) from public.search_messages($1, ''secret'', null)' into v_n using v_team;
    v_checks := v_checks + 1;
    if (v_n > 0) is distinct from r.sees_channel then v_fail := v_fail || format('%s finds %s Development messages in search', r.person, v_n); end if;

    execute 'select coalesce(array_agg(s.title order by s.title), ''{}'') = $2 from public.live_sessions s where s.team_id = $1'
      into v_ok using v_team, r.meetings;
    v_checks := v_checks + 1;
    if not v_ok then
      execute 'select string_agg(s.title, '', '' order by s.title) from public.live_sessions s where s.team_id = $1' into v_seen using v_team;
      v_fail := v_fail || format('%s sees meetings: %s', r.person, v_seen);
    end if;
    execute 'select public.can_moderate_live_session($1)' into v_ok using v_meeting;
    v_checks := v_checks + 1;
    if v_ok and not r.sees_channel then v_fail := v_fail || format('%s moderates the Development meeting', r.person); end if;

    execute 'select coalesce(array_agg(p.name order by p.name), ''{}'') = $2 from public.plans p where p.team_id = $1'
      into v_ok using v_team, r.plans;
    v_checks := v_checks + 1;
    if not v_ok then
      execute 'select string_agg(p.name, '', '' order by p.name) from public.plans p where p.team_id = $1' into v_seen using v_team;
      v_fail := v_fail || format('%s sees plans: %s', r.person, v_seen);
    end if;
    execute 'reset role';
  end loop;

  -- ---------------------------------------------------------------- what the learner can't do
  perform set_config('request.jwt.claims', json_build_object('role', 'authenticated', 'sub', v_learn)::text, true);
  execute 'set local role authenticated';

  execute 'with u as (update public.documents set title = ''Changed'' where id = $1 returning 1) select count(*) from u' into v_n using v_dev_doc;
  v_checks := v_checks + 1;
  if v_n <> 0 then v_fail := v_fail || text 'learner renamed a Development doc'; end if;

  v_ok := false;
  begin
    execute 'insert into public.documents (team_id, workspace_id, title, collection_id) values ($1, null, ''Sneaky'', $2)' using v_team, c_dev;
  exception when insufficient_privilege then v_ok := true;
  end;
  v_checks := v_checks + 1;
  if not v_ok then v_fail := v_fail || text 'learner put a doc in Development'; end if;

  v_ok := false;
  begin
    execute 'insert into public.documents (team_id, workspace_id, folder_id, title) values ($1, null, $2, ''Sneaky'')' using v_team, v_folder;
  exception when insufficient_privilege then v_ok := true;
  end;
  v_checks := v_checks + 1;
  if not v_ok then v_fail := v_fail || text 'learner added a doc to a Development folder'; end if;

  v_ok := true;
  begin
    execute 'insert into public.documents (team_id, workspace_id, title, collection_id) values ($1, null, ''Learner notes'', $2) returning id'
      into v_id using v_team, c_learn;
  exception when others then v_ok := false;
  end;
  v_checks := v_checks + 1;
  if not v_ok then v_fail := v_fail || text 'learner could not put a doc in Learning'; end if;

  -- Their own doc in Development (made before): they still open it.
  execute 'select public.access_level(d) from public.documents d where d.title = ''Made by learner'' and d.team_id = $1' into v_n using v_team;
  v_checks := v_checks + 1;
  if coalesce(v_n, 0) <> 3 then v_fail := v_fail || format('learner level on their own Development doc %s, expected 3', coalesce(v_n, 0)); end if;

  v_ok := false;
  begin
    execute 'insert into public.live_sessions (team_id, workspace_id, title, starts_at, ends_at, collection_id)
             values ($1, null, ''Sneaky'', now() + interval ''1 day'', now() + interval ''1 day 1 hour'', $2)' using v_team, c_dev;
  exception when insufficient_privilege then v_ok := true;
  end;
  v_checks := v_checks + 1;
  if not v_ok then v_fail := v_fail || text 'learner scheduled a Development meeting'; end if;

  v_ok := false;
  begin
    execute 'select public.create_plan($1, ''Sneaky plan'', $2)' using v_team, c_dev;
  exception when insufficient_privilege then v_ok := true;
  end;
  v_checks := v_checks + 1;
  if not v_ok then v_fail := v_fail || text 'learner made a Development plan'; end if;

  v_ok := true;
  begin
    execute 'select public.create_plan($1, ''Course plan'', $2)' using v_team, c_learn;
  exception when others then v_ok := false;
  end;
  v_checks := v_checks + 1;
  if not v_ok then v_fail := v_fail || text 'learner could not make a Learning plan'; end if;

  v_ok := false;
  begin
    execute 'update public.issues set plan_id = $1 where id = $2' using v_dev_plan, v_issue;
  exception when insufficient_privilege then v_ok := true;
  end;
  v_checks := v_checks + 1;
  if not v_ok then v_fail := v_fail || text 'learner put a course issue in a Development plan they can''t see'; end if;

  v_ok := false;
  begin
    execute 'select public.create_channel($1, ''sneaky'', null, $2)' using v_team, c_learn;
  exception when insufficient_privilege then v_ok := true;
  end;
  v_checks := v_checks + 1;
  if not v_ok then v_fail := v_fail || text 'a member made a channel'; end if;
  execute 'reset role';

  -- A Development member can't move the owner's top-level doc out of Development (only its maker or an admin).
  perform set_config('request.jwt.claims', json_build_object('role', 'authenticated', 'sub', v_dev)::text, true);
  execute 'set local role authenticated';
  v_ok := false;
  begin
    execute 'update public.documents set collection_id = null where id = $1' using v_dev_doc;
  exception when insufficient_privilege then v_ok := true;
  end;
  v_checks := v_checks + 1;
  if not v_ok then v_fail := v_fail || text 'a Development member opened the owner''s doc to the whole group'; end if;
  execute 'reset role';

  -- The meeting invites the Development people only.
  perform set_config('request.jwt.claims', json_build_object('role', 'authenticated', 'sub', v_owner)::text, true);
  execute 'set local role authenticated';
  execute 'select array_agg(email order by email) from public.live_session_invitees($1)' into v_emails using v_meeting;
  v_checks := v_checks + 1;
  if v_emails is distinct from (select array_agg(e order by e) from unnest(array[
       'walls-check-' || v_dev || '@example.test', 'walls-check-' || v_devws || '@example.test']) e) then
    v_fail := v_fail || format('Development meeting invites %s', v_emails);
  end if;

  -- The owner makes a Development channel and a Development series.
  execute 'select public.create_channel($1, ''dev-two'', null, $2)' into v_id using v_team, c_dev;
  select collection_id = c_dev into v_ok from public.conversations where id = v_id;
  v_checks := v_checks + 1;
  if not coalesce(v_ok, false) then v_fail := v_fail || text 'create_channel did not keep the collection'; end if;
  execute 'select count(*) from public.create_live_series($1, null, ''Dev weekly'', null, array[now() + interval ''2 days'', now() + interval ''9 days''], 30, $2)'
    into v_n using v_team, c_dev;
  select count(*) into v_n from public.live_sessions where team_id = v_team and title = 'Dev weekly' and collection_id = c_dev;
  v_checks := v_checks + 1;
  if v_n <> 2 then v_fail := v_fail || format('create_live_series made %s Development meetings, expected 2', v_n); end if;

  -- #general stays the whole group's.
  v_ok := false;
  begin
    execute 'update public.conversations set collection_id = $1 where id = $2' using c_dev, v_general;
  exception when check_violation then v_ok := true;
  end;
  v_checks := v_checks + 1;
  if not v_ok then v_fail := v_fail || text '#general went into a collection'; end if;

  -- A collection that still holds things can't be deleted.
  v_ok := false;
  begin
    execute 'delete from public.workspace_collections where id = $1' using c_dev;
  exception when foreign_key_violation then v_ok := true;
  end;
  v_checks := v_checks + 1;
  if not v_ok then v_fail := v_fail || text 'a collection with things in it was deleted'; end if;
  execute 'reset role';

  -- ---------------------------------------------------------------- a folder's collection carries down
  update public.doc_folders set collection_id = c_learn where id = v_folder;
  select count(*) into v_n from public.documents where id in (v_in_doc, v_sub_doc) and collection_id = c_learn;
  v_checks := v_checks + 1;
  if v_n <> 2 then v_fail := v_fail || text 'moving a folder to Learning did not carry to what is inside'; end if;
  select collection_id = c_learn into v_ok from public.doc_folders where id = v_sub;
  v_checks := v_checks + 1;
  if not coalesce(v_ok, false) then v_fail := v_fail || text 'a subfolder did not follow its folder'; end if;
  update public.doc_folders set collection_id = c_dev where id = v_folder;

  -- ---------------------------------------------------------------- notifications and feeds
  insert into public.message_mentions (message_id, conversation_id, team_id, mentioned_user_id)
  values (v_message, v_channel, v_team, v_learn), (v_message, v_channel, v_team, v_dev);
  select count(*) into v_n from public.notifications n where n.message_id = v_message and n.recipient_id = v_learn;
  v_checks := v_checks + 1;
  if v_n <> 0 then v_fail := v_fail || text 'the learner was notified about a Development channel'; end if;
  select count(*) into v_n from public.notifications n where n.message_id = v_message and n.recipient_id = v_dev;
  v_checks := v_checks + 1;
  if v_n <> 1 then v_fail := v_fail || format('the Development member got %s notifications, expected 1', v_n); end if;

  v_checks := v_checks + 3;
  if not private.chat_target_in_collection(v_channel, c_dev) then v_fail := v_fail || text 'Development news may not go to dev-chat'; end if;
  if private.chat_target_in_collection(v_general, c_dev) then v_fail := v_fail || text 'Development news may go to #general'; end if;
  if not private.chat_target_in_collection(v_general, null) then v_fail := v_fail || text 'group news may not go to #general'; end if;

  -- ---------------------------------------------------------------- deleting the group takes everything
  -- (its owner, with nested folders in Files: this used to fail).
  perform set_config('request.jwt.claims', json_build_object('role', 'authenticated', 'sub', v_owner)::text, true);
  execute 'set local role authenticated';
  v_ok := true;
  begin
    execute 'delete from public.teams where id = $1' using v_team;
  exception when others then v_ok := false; v_seen := sqlerrm;
  end;
  v_checks := v_checks + 1;
  if not v_ok then v_fail := v_fail || format('deleting the group failed: %s', v_seen); end if;
  select count(*) into v_n from public.teams where id = v_team;
  execute 'reset role';
  v_checks := v_checks + 1;
  if v_n <> 0 then v_fail := v_fail || text 'the group is still there'; end if;

  if cardinality(v_fail) > 0 then
    raise exception 'collection walls: % of % checks failed:%', cardinality(v_fail), v_checks, E'\n  ' || array_to_string(v_fail, E'\n  ');
  end if;
  raise notice 'collection walls: all % checks passed', v_checks;
end;
$$;

rollback;
