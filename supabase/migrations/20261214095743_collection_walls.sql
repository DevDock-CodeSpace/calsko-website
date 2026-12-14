-- Collection walls (owner's request 2026-12-14).
--
-- Collections (Development, Learning, ...) already kept their projects and courses apart, but everything
-- at group level was open to the whole group: files and folders outside a project, channels, group
-- meetings and plans. A student in Learning could open a Development folder in Files. Now each of those
-- can belong to one collection, and then only the people in that collection see it:
--   * group owners and admins (as everywhere);
--   * the people the collection lists (Settings → Collections → People);
--   * members of a project or course in that collection.
-- collection_id null keeps today's rule (the whole group), so nothing changes until something is put in a
-- collection, and groups without collections see no difference at all.
--
-- Files: a folder's collection carries to everything inside it. Whoever made an item keeps it, and a share
-- (on the item or a folder above it) still opens it, as with a plan's files. private.file_level() decides
-- every read, write, image, move and share, so the one step there covers all of them.
-- Chat: a channel in a collection is read, notified and emailed only within it.
-- Meetings: a group meeting in a collection is seen, invited and emailed only within it.
-- Plans: a plan in a collection is seen within it, and by anyone working on it (WA-196's rule).
-- Chat feeds post news of a meeting or plan in a collection only where everyone reading is in it.
-- A collection that still holds any of these can't be deleted: they would open to the whole group.

-- ------------------------------------------------------------------ who is in a collection

-- p_collection null means the whole group: true here, callers check group membership themselves.
create function private.user_in_collection(p_collection uuid, p_user uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select p_collection is null or exists (
    select 1
      from public.workspace_collections c
      join public.team_members tm on tm.team_id = c.team_id and tm.user_id = p_user
     where c.id = p_collection
       and (
         tm.role in ('owner', 'admin')
         or exists (select 1 from public.workspace_collection_members m
                     where m.collection_id = c.id and m.user_id = p_user)
         or exists (select 1 from public.workspace_members wm join public.workspaces w on w.id = wm.workspace_id
                     where w.collection_id = c.id and wm.user_id = p_user)
       )
  );
$$;

create function private.in_collection(p_collection uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select private.user_in_collection(p_collection, (select auth.uid()));
$$;

revoke all on function private.user_in_collection(uuid, uuid) from public, anon, authenticated;
revoke all on function private.in_collection(uuid) from public, anon, authenticated;
grant execute on function private.in_collection(uuid) to authenticated;

-- ------------------------------------------------------------------ the columns

alter table public.doc_folders add column collection_id uuid;
alter table public.documents add column collection_id uuid;
alter table public.diagrams add column collection_id uuid;
alter table public.conversations add column collection_id uuid;
alter table public.live_sessions add column collection_id uuid;
alter table public.plans add column collection_id uuid;

comment on column public.documents.collection_id is 'Group-level only: the collection whose people see it (null: the whole group).';
comment on column public.diagrams.collection_id is 'Group-level only: the collection whose people see it (null: the whole group).';
comment on column public.doc_folders.collection_id is 'Group-level only: the collection whose people see it and everything in it (null: the whole group).';
comment on column public.conversations.collection_id is 'Channels only: the collection whose people read it (null: the whole group).';
comment on column public.live_sessions.collection_id is 'Group meetings only: the collection whose people see it (null: the whole group).';
comment on column public.plans.collection_id is 'The collection whose people see the plan (null: the whole group).';

-- A collection of the item's own group (no action on delete: check_collection_empty explains first).
alter table public.doc_folders
  add constraint doc_folders_collection_fkey foreign key (collection_id, team_id) references public.workspace_collections (id, team_id),
  add constraint doc_folders_collection_group_level check (collection_id is null or workspace_id is null);
alter table public.documents
  add constraint documents_collection_fkey foreign key (collection_id, team_id) references public.workspace_collections (id, team_id),
  add constraint documents_collection_group_level check (collection_id is null or workspace_id is null);
alter table public.diagrams
  add constraint diagrams_collection_fkey foreign key (collection_id, team_id) references public.workspace_collections (id, team_id),
  add constraint diagrams_collection_group_level check (collection_id is null or workspace_id is null);
alter table public.conversations
  add constraint conversations_collection_fkey foreign key (collection_id, team_id) references public.workspace_collections (id, team_id),
  add constraint conversations_collection_channel check (collection_id is null or (kind = 'channel' and lower(name) <> 'general'));
alter table public.live_sessions
  add constraint live_sessions_collection_fkey foreign key (collection_id, team_id) references public.workspace_collections (id, team_id),
  add constraint live_sessions_collection_group_level check (collection_id is null or (workspace_id is null and conversation_id is null));
alter table public.plans
  add constraint plans_collection_fkey foreign key (collection_id, team_id) references public.workspace_collections (id, team_id);

create index doc_folders_collection_idx on public.doc_folders (collection_id) where collection_id is not null;
create index documents_collection_idx on public.documents (collection_id) where collection_id is not null;
create index diagrams_collection_idx on public.diagrams (collection_id) where collection_id is not null;
create index conversations_collection_idx on public.conversations (collection_id) where collection_id is not null;
create index live_sessions_collection_idx on public.live_sessions (collection_id) where collection_id is not null;
create index plans_collection_idx on public.plans (collection_id) where collection_id is not null;

grant insert (collection_id), update (collection_id) on table public.doc_folders to authenticated;
grant insert (collection_id), update (collection_id) on table public.documents to authenticated;
grant insert (collection_id), update (collection_id) on table public.diagrams to authenticated;
grant update (collection_id) on table public.conversations to authenticated;
grant insert (collection_id), update (collection_id) on table public.live_sessions to authenticated;
grant insert (collection_id), update (collection_id) on table public.plans to authenticated;

-- Deleting a collection that still holds group-level things would open them to the whole group.
create function private.check_collection_empty()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- The whole group is being deleted: everything goes with it.
  if not exists (select 1 from public.teams t where t.id = old.team_id) then
    return old;
  end if;
  if exists (select 1 from public.doc_folders x where x.collection_id = old.id)
     or exists (select 1 from public.documents x where x.collection_id = old.id)
     or exists (select 1 from public.diagrams x where x.collection_id = old.id)
     or exists (select 1 from public.conversations x where x.collection_id = old.id)
     or exists (select 1 from public.live_sessions x where x.collection_id = old.id)
     or exists (select 1 from public.plans x where x.collection_id = old.id) then
    raise exception 'This collection still has files, channels, meetings or plans. Move them to the whole group or another collection first.'
      using errcode = '23503';
  end if;
  return old;
end;
$$;
revoke all on function private.check_collection_empty() from public, anon, authenticated;

-- Runs before release_workspaces (triggers fire in name order), so nothing is released when it refuses.
create trigger check_collection_empty before delete on public.workspace_collections
  for each row execute function private.check_collection_empty();

-- ------------------------------------------------------------------ files

-- A group-level item takes its folder's collection; one at the top level keeps its own. Putting something
-- in a collection needs being in it; changing a top-level item's collection is for whoever made it and
-- owners/admins (as with who may open it, check_file_access_change). Project items have none.
create function private.set_file_collection()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  me uuid := (select auth.uid());
  v_parent uuid;
begin
  if tg_table_name = 'doc_folders' then
    v_parent := new.parent_id;
    if new.is_plans_root then
      new.collection_id := null;
      return new;
    end if;
  else
    v_parent := new.folder_id;
  end if;

  if new.workspace_id is not null then
    new.collection_id := null;
  elsif v_parent is not null then
    new.collection_id := (select f.collection_id from public.doc_folders f where f.id = v_parent);
  elsif me is not null and (tg_op = 'INSERT' or new.collection_id is distinct from old.collection_id) then
    if tg_op = 'UPDATE' and old.created_by is distinct from me and not private.is_team_admin(new.team_id) then
      raise exception 'Only whoever made it, or a group owner or admin, can change who it is for' using errcode = '42501';
    end if;
    if not private.in_collection(new.collection_id) then
      raise exception 'You can only put things in a collection you are in' using errcode = '42501';
    end if;
  end if;
  return new;
end;
$$;
revoke all on function private.set_file_collection() from public, anon, authenticated;

create trigger set_file_collection before insert or update of collection_id, parent_id, workspace_id on public.doc_folders
  for each row execute function private.set_file_collection();
create trigger set_file_collection before insert or update of collection_id, folder_id, workspace_id on public.documents
  for each row execute function private.set_file_collection();
create trigger set_file_collection before insert or update of collection_id, folder_id, workspace_id on public.diagrams
  for each row execute function private.set_file_collection();

-- A folder's new collection carries to what is inside it (each child's own trigger takes it from here,
-- and a subfolder passes it on in turn).
create function private.folder_collection_follows()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.doc_folders f set collection_id = new.collection_id
   where f.parent_id = new.id and f.collection_id is distinct from new.collection_id;
  update public.documents d set collection_id = new.collection_id
   where d.folder_id = new.id and d.collection_id is distinct from new.collection_id;
  update public.diagrams g set collection_id = new.collection_id
   where g.folder_id = new.id and g.collection_id is distinct from new.collection_id;
  return null;
end;
$$;
revoke all on function private.folder_collection_follows() from public, anon, authenticated;

create trigger folder_collection_follows after update of collection_id on public.doc_folders
  for each row when (new.collection_id is distinct from old.collection_id)
  execute function private.folder_collection_follows();

-- The best role a share on this folder or one above it gives the caller (null: none).
create function private.folder_share_role(f uuid)
returns smallint
language sql
stable
security definer
set search_path = ''
as $$
  with recursive up as (
    select d.id, d.parent_id, 1 as n from public.doc_folders d where d.id = f
    union all
    select d.id, d.parent_id, up.n + 1 from public.doc_folders d join up on d.id = up.parent_id where up.n < 4
  )
  select max(case s.role when 'editor' then 2 else 1 end)::smallint
    from up join public.file_shares s on s.folder_id = up.id
   where s.user_id = (select auth.uid());
$$;
revoke all on function private.folder_share_role(uuid) from public, anon, authenticated;
grant execute on function private.folder_share_role(uuid) to authenticated;

-- As in 20261214083754_plan_files_for_plan_people, plus the collection step after the restricted check.
create or replace function private.file_level(
  t uuid, w uuid, p_folder uuid, p_access public.file_access, p_owner uuid, p_kind text, p_item uuid
)
returns smallint
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  me uuid := (select auth.uid());
  v_role text;
  v_cap smallint := 3;
  v_start uuid := case when p_kind = 'folder' then p_item else p_folder end;
  v_plan uuid;
  v_collection uuid;
  v_share_cap smallint;
  r record;
begin
  if not private.can_read_document(t, w) then return 0; end if;
  if private.is_team_admin(t) then return 3; end if;

  -- Lesson files: only the course's managers change them; everyone else reads.
  if w is not null
     and v_start is not null
     and not private.can_manage_workspace(w)
     and private.in_lessons(v_start) then
    v_cap := 1;
  end if;

  -- Shared with the caller directly: that role, whatever is restricted around it.
  select s.role into v_role
    from public.file_shares s
   where s.user_id = me
     and case p_kind when 'doc' then s.document_id when 'diagram' then s.diagram_id else s.folder_id end = p_item;
  if v_role is not null then return least(v_cap, case v_role when 'editor' then 2 else 1 end); end if;

  if p_access = 'restricted' and p_owner is distinct from me then return 0; end if;

  -- A group-level item in a collection opens for the people in it, for whoever made it, and through a
  -- share on a folder above it (at that share's role).
  if w is null and p_owner is distinct from me then
    v_collection := case p_kind
      when 'doc' then (select d.collection_id from public.documents d where d.id = p_item)
      when 'diagram' then (select g.collection_id from public.diagrams g where g.id = p_item)
      else (select f.collection_id from public.doc_folders f where f.id = p_item)
    end;
    if v_collection is not null and not private.in_collection(v_collection) then
      v_share_cap := case when v_start is null then null else private.folder_share_role(v_start) end;
      if v_share_cap is null then return 0; end if;
      v_cap := least(v_cap, v_share_cap);
    end if;
  end if;

  -- Plan files: a group-level item in a plan's folder opens for the people working on the plan, for
  -- whoever made it, and through a share on a folder above it (at that share's role). The group's
  -- Plans folder and anything else in it open for people working on any plan.
  if w is null and v_start is not null and p_owner is distinct from me then
    v_plan := private.plan_of_folder(v_start);
    if v_plan is not null then
      if not private.works_on_plan(v_plan) then
        v_share_cap := private.folder_share_role(v_start);
        if v_share_cap is null then return 0; end if;
        v_cap := least(v_cap, v_share_cap);
      end if;
    elsif private.in_plans_folder(v_start) and not private.works_on_a_plan(t) then
      return 0;
    end if;
  end if;

  -- Every restricted folder above it (at most 3 levels): its maker, or someone it is shared with.
  for r in
    with recursive chain as (
      select f.id, f.parent_id, f.access, f.created_by from public.doc_folders f where f.id = p_folder
      union all
      select f.id, f.parent_id, f.access, f.created_by from public.doc_folders f join chain c on f.id = c.parent_id
    )
    select c.id, c.created_by from chain c where c.access = 'restricted'
  loop
    if r.created_by is not distinct from me then continue; end if;
    v_role := null;
    select s.role into v_role from public.file_shares s where s.folder_id = r.id and s.user_id = me;
    if v_role is null then return 0; end if;
    v_cap := least(v_cap, case v_role when 'editor' then 2 else 1 end);
  end loop;
  return v_cap;
end;
$$;

-- ------------------------------------------------------------------ chat

create or replace function private.can_read_conversation(c uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.conversations c1
    where c1.id = c
      and private.is_team_member(c1.team_id)
      and (
        (c1.kind = 'channel' and private.in_collection(c1.collection_id))
        or exists (
          select 1 from public.conversation_members cm
          where cm.conversation_id = c1.id and cm.user_id = (select auth.uid()) and cm.left_at is null
        )
      )
  );
$$;

create or replace function private.can_read_message(p_message_id uuid, p_conversation_id uuid, p_created_at timestamptz)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.conversations c
    where c.id = p_conversation_id
      and private.is_team_member(c.team_id)
      and (
        (c.kind = 'channel' and private.in_collection(c.collection_id))
        or exists (
          select 1
          from public.conversation_members cm
          where cm.conversation_id = c.id
            and cm.user_id = (select auth.uid())
            and cm.left_at is null
            and (cm.history_from is null or p_created_at >= cm.history_from)
        )
      )
  )
  and exists (select 1 from public.messages m where m.id = p_message_id and m.conversation_id = p_conversation_id);
$$;

-- Channels are made by owners/admins; now optionally in one collection.
drop function public.create_channel(uuid, text, text);
create function public.create_channel(p_team_id uuid, p_name text, p_description text default null, p_collection_id uuid default null)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id uuid;
begin
  if not private.is_team_admin(p_team_id) or char_length(btrim(p_name)) not between 1 and 80 then
    raise exception 'Not allowed' using errcode = '42501';
  end if;
  insert into public.conversations (team_id, kind, name, description, collection_id)
  values (p_team_id, 'channel', btrim(p_name), nullif(btrim(p_description), ''), p_collection_id)
  returning id into v_id;
  return v_id;
end;
$$;
revoke all on function public.create_channel(uuid, text, text, uuid) from public, anon;
grant execute on function public.create_channel(uuid, text, text, uuid) to authenticated;

-- Nobody is notified (or emailed, which follows notifications) about a channel they can't read: a
-- mention, a thread reply or a feed's alert in a collection's channel stays inside the collection.
create function private.skip_walled_notification()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.conversation_id is not null and exists (
    select 1 from public.conversations c
     where c.id = new.conversation_id
       and c.collection_id is not null
       and not private.user_in_collection(c.collection_id, new.recipient_id)
  ) then
    return null;
  end if;
  return new;
end;
$$;
revoke all on function private.skip_walled_notification() from public, anon, authenticated;

create trigger skip_walled_notification before insert on public.notifications
  for each row execute function private.skip_walled_notification();

-- Whether everyone reading this conversation is in the collection: a channel of that collection, or a
-- private group conversation whose people all are.
create function private.chat_target_in_collection(p_conversation uuid, p_collection uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select p_collection is null
      or exists (select 1 from public.conversations c
                  where c.id = p_conversation and c.kind = 'channel' and c.collection_id = p_collection)
      or (exists (select 1 from public.conversations c where c.id = p_conversation and c.kind = 'group')
          and not exists (select 1 from public.conversation_members cm
                           where cm.conversation_id = p_conversation and cm.left_at is null
                             and not private.user_in_collection(p_collection, cm.user_id)));
$$;
revoke all on function private.chat_target_in_collection(uuid, uuid) from public, anon, authenticated;

-- As in 20261111120000_chat_feed_targets, plus: news of something in a collection only where everyone
-- reading is in it.
drop function private.chat_event(uuid, text, uuid, text, text, jsonb);
create function private.chat_event(
  p_team uuid, p_event text, p_workspace uuid, p_title text, p_text text, p_bot jsonb default '{}', p_collection uuid default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_feed public.chat_feeds;
  v_target uuid;
begin
  select * into v_feed from public.chat_feeds f
   where f.team_id = p_team and f.kind = 'events' and f.enabled and p_event = any(f.events);
  if v_feed.id is null then return; end if;
  v_target := private.chat_target(v_feed, p_event);
  if p_workspace is not null and not private.chat_target_covers(v_feed.id, v_target, p_workspace) then return; end if;
  if not private.chat_target_in_collection(v_target, p_collection) then return; end if;
  perform private.chat_post(v_feed.id, p_title, p_text, p_bot, v_target);
end;
$$;
revoke all on function private.chat_event(uuid, text, uuid, text, text, jsonb, uuid) from public, anon, authenticated;

create or replace function private.chat_meetings(p_op text, p_rows jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  r record;
  v_slug text;
  v_repeat boolean;
begin
  for r in
    select distinct on (s.team_id, coalesce(s.series_id, s.id)) s.*
      from jsonb_populate_recordset(null::public.live_sessions, p_rows) s
     order by s.team_id, coalesce(s.series_id, s.id), s.starts_at
  loop
    continue when not private.has_events_feed(r.team_id);
    -- A project's meeting whose project is gone (the project is being deleted): nothing to say.
    continue when r.workspace_id is not null and not exists (select 1 from public.workspaces w where w.id = r.workspace_id);
    select t.slug into v_slug from public.teams t where t.id = r.team_id;
    continue when v_slug is null;
    v_repeat := r.series_id is not null;

    if p_op = 'INSERT' then
      -- New occurrences added to an existing series aren't news.
      continue when v_repeat and exists (
        select 1 from public.live_sessions s
         where s.series_id = r.series_id
           and not exists (select 1 from jsonb_array_elements(p_rows) n where (n ->> 'id')::uuid = s.id));
      perform private.chat_event(r.team_id, 'meeting_scheduled', r.workspace_id,
        private.chat_actor() || ' scheduled ' || case when v_repeat then 'a repeating meeting' else 'a meeting' end, r.title,
        jsonb_build_object('name', 'Calsko', 'icon', 'meeting', 'at', r.starts_at, 'link', '/t/' || v_slug || '/live/' || r.id),
        r.collection_id);
    else
      perform private.chat_event(r.team_id, 'meeting_cancelled', r.workspace_id,
        private.chat_actor() || ' cancelled ' || case
          when v_repeat and exists (select 1 from public.live_sessions s where s.series_id = r.series_id) then 'one meeting of a series'
          when v_repeat then 'a repeating meeting'
          else 'a meeting' end, r.title,
        jsonb_build_object('name', 'Calsko', 'icon', 'meeting', 'at', r.starts_at),
        r.collection_id);
    end if;
  end loop;
end;
$$;

create or replace function private.chat_plan_event()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_slug text;
begin
  if not private.has_events_feed(new.team_id) then return null; end if;
  select t.slug into v_slug from public.teams t where t.id = new.team_id;
  perform private.chat_event(new.team_id, 'plan_created', null, private.chat_actor() || ' created a plan', new.name,
    jsonb_build_object('name', 'Calsko', 'icon', 'plan', 'link', '/t/' || v_slug || '/issues/plans/' || new.id),
    new.collection_id);
  return null;
end;
$$;

-- ------------------------------------------------------------------ meetings

drop policy "Readers can see live sessions" on public.live_sessions;
drop policy "Readers can see meeting replies" on public.live_session_rsvps;
drop function private.can_read_live_session(uuid, uuid, uuid);

create function private.can_read_live_session(p_team_id uuid, p_workspace_id uuid, p_conversation_id uuid, p_collection_id uuid)
returns boolean
language sql
stable
set search_path = ''
as $$
  select case
    when p_conversation_id is not null then private.can_read_conversation(p_conversation_id)
    else private.can_read_document(p_team_id, p_workspace_id) and private.in_collection(p_collection_id)
  end;
$$;
revoke all on function private.can_read_live_session(uuid, uuid, uuid, uuid) from public, anon;
grant execute on function private.can_read_live_session(uuid, uuid, uuid, uuid) to authenticated;

create policy "Readers can see live sessions"
  on public.live_sessions for select to authenticated
  using (private.can_read_live_session(team_id, workspace_id, conversation_id, collection_id));

create policy "Readers can see meeting replies"
  on public.live_session_rsvps for select to authenticated
  using (
    exists (
      select 1
      from public.live_sessions s
      where s.id = session_id
        and private.can_read_live_session(s.team_id, s.workspace_id, s.conversation_id, s.collection_id)
    )
  );

create or replace function public.can_moderate_live_session(p_session_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce((
    select private.can_read_live_session(s.team_id, s.workspace_id, s.conversation_id, s.collection_id)
       and private.can_write_document(s.team_id, s.workspace_id)
    from public.live_sessions s
    where s.id = p_session_id
  ), false);
$$;

-- Putting a meeting in a collection needs being in it.
create function private.check_live_session_collection()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.collection_id is not null
     and (select auth.uid()) is not null
     and (tg_op = 'INSERT' or new.collection_id is distinct from old.collection_id)
     and not private.in_collection(new.collection_id) then
    raise exception 'You can only put things in a collection you are in' using errcode = '42501';
  end if;
  return new;
end;
$$;
revoke all on function private.check_live_session_collection() from public, anon, authenticated;

create trigger check_live_session_collection before insert or update of collection_id on public.live_sessions
  for each row execute function private.check_live_session_collection();

-- As before, now also for a collection.
drop function public.create_live_series(uuid, uuid, text, text, timestamptz[], integer);
create function public.create_live_series(
  p_team_id uuid, p_workspace_id uuid, p_title text, p_description text, p_starts timestamptz[], p_duration_minutes integer,
  p_collection_id uuid default null
)
returns table (id uuid, series_id uuid, starts_at timestamptz)
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_series uuid := gen_random_uuid();
begin
  if (select auth.uid()) is null or not private.can_create_live_session(p_team_id, p_workspace_id) then
    raise exception 'Not allowed' using errcode = '42501';
  end if;
  if p_starts is null or cardinality(p_starts) not between 1 and 60 then
    raise exception 'A series has 1 to 60 meetings' using errcode = '23514';
  end if;
  if p_duration_minutes is null or p_duration_minutes not between 5 and 720 then
    raise exception 'Meetings last 5 minutes to 12 hours' using errcode = '23514';
  end if;

  return query
    insert into public.live_sessions as s (team_id, workspace_id, collection_id, title, description, starts_at, ends_at, series_id, created_by)
    select p_team_id, p_workspace_id, p_collection_id, p_title, nullif(btrim(p_description), ''), t,
           t + make_interval(mins => p_duration_minutes),
           case when cardinality(p_starts) > 1 then v_series end,
           (select auth.uid())
    from unnest(p_starts) as t
    returning s.id, s.series_id, s.starts_at;
end;
$$;
revoke all on function public.create_live_series(uuid, uuid, text, text, timestamptz[], integer, uuid) from public, anon;
grant execute on function public.create_live_series(uuid, uuid, text, text, timestamptz[], integer, uuid) to authenticated;

-- Calendar invites: a group meeting in a collection invites its people only.
create or replace function public.live_session_invitees(p_session_id uuid)
returns table (email text)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_session public.live_sessions;
begin
  select * into v_session from public.live_sessions where id = p_session_id;
  if not found or v_session.conversation_id is not null or not (
    private.can_write_document(v_session.team_id, v_session.workspace_id)
    or (
      v_session.created_by = (select auth.uid())
      and private.workspace_role(v_session.workspace_id) = 'developer'
      and private.can_create_live_session(v_session.team_id, v_session.workspace_id)
    )
  ) or not private.in_collection(v_session.collection_id) then
    raise exception 'Not allowed' using errcode = '42501';
  end if;

  return query
    select distinct users.email::text
    from auth.users users
    where users.id <> (select auth.uid())
      and users.email is not null
      and (
        (v_session.workspace_id is null
          and exists (
            select 1 from public.team_members member
            where member.team_id = v_session.team_id and member.user_id = users.id
          )
          and private.user_in_collection(v_session.collection_id, users.id))
        or (
          v_session.workspace_id is not null
          and private.has_workspace_access(v_session.workspace_id, users.id)
        )
      );
end;
$$;

-- Cancellation emails: the audience saved when it is deleted, now within its collection.
create or replace function private.queue_meeting_email()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_key   text;
  v_wait  constant interval := interval '2 minutes';
  v_people uuid[];
begin
  if not private.feature_enabled(case when tg_op = 'DELETE' then old.team_id else new.team_id end, 'email_meetings') then
    return null;
  end if;

  if tg_op = 'INSERT' then
    if new.ends_at <= now() then
      return null;
    end if;
    if new.series_id is not null then
      insert into public.email_outbox (kind, ref_id, dedupe_key, send_after)
      values ('series_created', new.series_id, 'series:' || new.series_id::text, now() + v_wait)
      on conflict (dedupe_key) where status = 'queued' do nothing;
    else
      insert into public.email_outbox (kind, ref_id, dedupe_key, send_after)
      values ('meeting_created', new.id, 'meeting:' || new.id::text, now() + v_wait)
      on conflict (dedupe_key) where status = 'queued' do nothing;
    end if;
    return null;
  end if;

  if tg_op = 'UPDATE' then
    if (new.starts_at, new.ends_at, new.title) is not distinct from (old.starts_at, old.ends_at, old.title)
       or new.ends_at <= now() then
      return null;
    end if;
    v_key := case when new.series_id is not null then 'series:' || new.series_id::text else 'meeting:' || new.id::text end;
    if exists (select 1 from public.email_outbox o where o.dedupe_key = v_key and o.status = 'queued') then
      return null;
    end if;
    if new.series_id is not null then
      insert into public.email_outbox (kind, ref_id, dedupe_key, send_after)
      values ('series_changed', new.series_id, v_key || ':changed', now() + v_wait)
      on conflict (dedupe_key) where status = 'queued' do nothing;
    else
      insert into public.email_outbox (kind, ref_id, dedupe_key, send_after, payload)
      values ('meeting_changed', new.id, v_key || ':changed', now() + v_wait,
              jsonb_build_object('old_title', old.title, 'old_starts_at', old.starts_at, 'old_ends_at', old.ends_at))
      on conflict (dedupe_key) where status = 'queued' do nothing;
    end if;
    return null;
  end if;

  v_key := case when old.series_id is not null then 'series:' || old.series_id::text else 'meeting:' || old.id::text end;
  if old.ends_at <= now()
     or exists (select 1 from public.email_outbox o where o.dedupe_key = v_key and o.status = 'queued') then
    return null;
  end if;
  if not exists (select 1 from public.teams t where t.id = old.team_id)
     or (old.workspace_id is not null and not exists (select 1 from public.workspaces w where w.id = old.workspace_id)) then
    return null;
  end if;
  update public.email_outbox o set status = 'skipped'
  where o.dedupe_key = v_key || ':changed' and o.status = 'queued' and old.series_id is null;

  select coalesce(array_agg(m.user_id), '{}') into v_people
  from public.team_members m
  where m.team_id = old.team_id
    and m.user_id is distinct from old.created_by
    and (old.workspace_id is null or private.has_workspace_access(old.workspace_id, m.user_id))
    and private.user_in_collection(old.collection_id, m.user_id);

  insert into public.email_outbox (kind, ref_id, dedupe_key, send_after, payload)
  values (
    case when old.series_id is not null then 'series_cancelled' else 'meeting_cancelled' end,
    coalesce(old.series_id, old.id),
    v_key || ':cancelled',
    now() + v_wait,
    jsonb_build_object(
      'title', old.title, 'team_id', old.team_id, 'workspace_id', old.workspace_id, 'created_by', old.created_by,
      'google', old.calendar_event_id is not null, 'recipients', to_jsonb(v_people),
      'dates', jsonb_build_array(jsonb_build_object('starts_at', old.starts_at, 'ends_at', old.ends_at)))
  )
  on conflict (dedupe_key) where status = 'queued' do update set
    payload = jsonb_set(public.email_outbox.payload, '{dates}',
      (public.email_outbox.payload -> 'dates') || (excluded.payload -> 'dates'));
  return null;
end;
$$;

-- ------------------------------------------------------------------ plans

-- Who sees a plan: everyone in the group, or for a plan in a collection its people and anyone working
-- on the plan (its lead, its creator, people in a project or course with issues in it).
create function private.can_see_plan(p_team uuid, p_collection uuid, p_plan uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select private.is_team_member(p_team)
     and (p_collection is null or private.in_collection(p_collection) or private.works_on_plan(p_plan));
$$;
revoke all on function private.can_see_plan(uuid, uuid, uuid) from public, anon, authenticated;
grant execute on function private.can_see_plan(uuid, uuid, uuid) to authenticated;

drop policy "Group members read plans" on public.plans;
create policy "Group members read plans"
  on public.plans for select to authenticated
  using (private.can_see_plan(team_id, collection_id, id));

-- Putting a plan in a collection needs being in it.
create function private.check_plan_collection()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.collection_id is not null
     and (select auth.uid()) is not null
     and (tg_op = 'INSERT' or new.collection_id is distinct from old.collection_id)
     and not private.in_collection(new.collection_id) then
    raise exception 'You can only put things in a collection you are in' using errcode = '42501';
  end if;
  return new;
end;
$$;
revoke all on function private.check_plan_collection() from public, anon, authenticated;

create trigger check_plan_collection before insert or update of collection_id on public.plans
  for each row execute function private.check_plan_collection();

-- An issue only joins a plan its editor can see (otherwise adding it would open the plan to them).
create or replace function private.check_issue_plan()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.plan_id is not null and (tg_op = 'INSERT' or new.plan_id is distinct from old.plan_id) then
    if not exists (
      select 1 from public.plans p join public.workspaces w on w.team_id = p.team_id
      where p.id = new.plan_id and w.id = new.workspace_id
    ) then
      raise exception 'The plan must be in the same group' using errcode = '23514';
    end if;
    if (select auth.uid()) is not null and not exists (
      select 1 from public.plans p where p.id = new.plan_id and private.can_see_plan(p.team_id, p.collection_id, p.id)
    ) then
      raise exception 'Plan not found' using errcode = '42501';
    end if;
  end if;
  return new;
end;
$$;

drop function public.create_plan(uuid, text);
create function public.create_plan(p_team_id uuid, p_name text, p_collection_id uuid default null)
returns uuid
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_id uuid;
begin
  perform set_config('devdock.plan_whiteboard', 'on', true);
  insert into public.plans (team_id, name, collection_id) values (p_team_id, p_name, p_collection_id) returning id into v_id;
  perform set_config('devdock.plan_whiteboard', '', true);
  return v_id;
end;
$$;
revoke all on function public.create_plan(uuid, text, uuid) from public, anon;
grant execute on function public.create_plan(uuid, text, uuid) to authenticated;

-- Meeting emails: as in 20261030160000_chat_email_time_zone, with a group meeting in a collection
-- emailed to its people only (the meeting audience's last line).
create or replace function public.email_claim_batch(p_limit integer DEFAULT 20, p_daily_cap integer DEFAULT 90)
 RETURNS TABLE(outbox_id uuid, kind text, to_email text, reply_to text, time_zone text, data jsonb)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_ids uuid[];
begin
  if (select coalesce(sum(o.recipients), 0) from public.email_outbox o
      where o.status = 'sent' and o.sent_at > now() - interval '1 day') >= p_daily_cap then
    return;
  end if;

  with due as (
    select o.id from public.email_outbox o
    where (o.status = 'queued' and o.send_after <= now())
       or (o.status = 'sending' and o.claimed_at < now() - interval '10 minutes')
    order by o.send_after
    limit p_limit
    for update skip locked
  ), claimed as (
    update public.email_outbox o set status = 'sending', claimed_at = now(), attempts = o.attempts + 1
    from due where o.id = due.id
    returning o.id
  )
  select coalesce(array_agg(claimed.id), '{}') into v_ids from claimed;
  if cardinality(v_ids) = 0 then
    return;
  end if;

  create temporary table if not exists pg_temp.email_batch (
    outbox_id uuid, kind text, to_email text, reply_to text, time_zone text, data jsonb
  ) on commit drop;
  truncate pg_temp.email_batch;

  -- Note reminders: still open, owner still wants them.
  insert into pg_temp.email_batch
  select o.id, o.kind, u.email::text, null, es.time_zone,
         jsonb_build_object(
           'title', r.title, 'notes', r.notes, 'team_name', t.name, 'remind_at', r.remind_at,
           'workspace_name', w.title,
           'issue', case when i.id is not null then w.issue_key || '-' || i.number || ' ' || i.title end,
           'path', case when i.id is not null then '/t/' || t.slug || '/w/' || w.id || '/issues/' || i.number
                        else '/t/' || t.slug || '/reminders?r=' || r.id end)
  from public.email_outbox o
  join public.reminders r on r.id = o.ref_id and r.status = 'pending'
  join public.teams t on t.id = r.team_id
  join auth.users u on u.id = o.recipient_id and u.email is not null
  left join public.workspaces w on w.id = r.workspace_id
  left join public.issues i on i.id = r.issue_id
  left join public.email_settings es on es.user_id = o.recipient_id
  where o.id = any(v_ids) and o.kind = 'reminder' and coalesce(es.reminders, true);

  -- Feedback: to the support address (the function's FEEDBACK_EMAIL_TO); replies go to the sender.
  insert into pg_temp.email_batch
  select o.id, o.kind, null, u.email::text, null,
         jsonb_build_object(
           'kind', f.kind, 'message', f.message, 'page', f.page, 'context', f.context, 'created_at', f.created_at,
           'sender_name', coalesce(p.display_name, u.raw_user_meta_data ->> 'full_name', u.email),
           'sender_email', u.email, 'team_name', t.name)
  from public.email_outbox o
  join public.feedback f on f.id = o.ref_id
  left join auth.users u on u.id = f.user_id
  left join public.profiles p on p.id = f.user_id
  left join public.teams t on t.id = f.team_id
  where o.id = any(v_ids) and o.kind = 'feedback';

  -- Meetings that still exist: the meeting (or the series' upcoming meetings) and its audience now.
  insert into pg_temp.email_batch
  select o.id, o.kind, u.email::text, null, coalesce(es.time_zone, org.time_zone), m.data
  from public.email_outbox o
  cross join lateral (
    select s.team_id, s.workspace_id, s.collection_id, s.created_by,
           jsonb_build_object(
             'title', min(s.title), 'description', min(s.description),
             'team_name', min(t.name), 'workspace_name', min(w.title),
             'organizer', min(coalesce(p.display_name, 'Someone')),
             'path', '/t/' || min(t.slug) || '/live/' || (array_agg(s.id order by s.starts_at))[1],
             'old', o.payload,
             'dates', jsonb_agg(jsonb_build_object('starts_at', s.starts_at, 'ends_at', s.ends_at) order by s.starts_at)) as data
    from public.live_sessions s
    join public.teams t on t.id = s.team_id
    left join public.workspaces w on w.id = s.workspace_id
    left join public.profiles p on p.id = s.created_by
    where (case when o.kind like 'series_%' then s.series_id else s.id end) = o.ref_id
      and s.ends_at > now()
    group by s.team_id, s.workspace_id, s.collection_id, s.created_by
    having bool_and(s.calendar_event_id is null)
  ) m
  join public.team_members tm on tm.team_id = m.team_id
  join auth.users u on u.id = tm.user_id and u.email is not null
  left join public.email_settings es on es.user_id = tm.user_id
  left join public.email_settings org on org.user_id = m.created_by
  where o.id = any(v_ids)
    and o.kind in ('meeting_created', 'meeting_changed', 'series_created', 'series_changed')
    and tm.user_id is distinct from m.created_by
    and coalesce(es.meetings, true)
    and (m.workspace_id is null or private.has_workspace_access(m.workspace_id, tm.user_id))
    and private.user_in_collection(m.collection_id, tm.user_id);

  -- Cancelled meetings: the details and audience saved when they were deleted.
  insert into pg_temp.email_batch
  select o.id, o.kind, u.email::text, null, coalesce(es.time_zone, org.time_zone),
         jsonb_build_object(
           'title', o.payload ->> 'title', 'team_name', t.name, 'workspace_name', w.title,
           'organizer', coalesce(p.display_name, 'Someone'),
           'path', '/t/' || t.slug || '/live',
           'dates', o.payload -> 'dates')
  from public.email_outbox o
  join public.teams t on t.id = (o.payload ->> 'team_id')::uuid
  left join public.workspaces w on w.id = (o.payload ->> 'workspace_id')::uuid
  left join public.profiles p on p.id = (o.payload ->> 'created_by')::uuid
  left join public.email_settings org on org.user_id = (o.payload ->> 'created_by')::uuid
  cross join lateral jsonb_array_elements_text(o.payload -> 'recipients') as rid(user_id)
  join auth.users u on u.id = rid.user_id::uuid and u.email is not null
  left join public.email_settings es on es.user_id = u.id
  where o.id = any(v_ids)
    and o.kind in ('meeting_cancelled', 'series_cancelled')
    and not coalesce((o.payload ->> 'google')::boolean, false)
    and coalesce(es.meetings, true)
    -- Still in the group (left since: no email).
    and exists (select 1 from public.team_members tm where tm.team_id = t.id and tm.user_id = u.id);

  -- Chat: what is still unread in the conversation (the person read it meanwhile: nothing to send), the
  -- latest five messages, unless the conversation is muted.
  insert into pg_temp.email_batch
  select o.id, o.kind, u.email::text, null, es.time_zone,
         jsonb_build_object(
           'team_name', t.name,
           'conversation_kind', c.kind,
           'conversation_name', case
             when c.kind = 'channel' then '#' || c.name
             when c.name is not null then c.name
             else (select string_agg(coalesce(p.display_name, 'Someone'), ', ' order by p.display_name)
                   from public.conversation_members cm join public.profiles p on p.id = cm.user_id
                   where cm.conversation_id = c.id and cm.left_at is null and cm.user_id <> o.recipient_id)
           end,
           'unread', un.n,
           'mentioned', un.mentioned,
           'messages', (select jsonb_agg(x order by x ->> 'created_at') from (
               select jsonb_build_object(
                        'author', coalesce(p.display_name, 'Someone'),
                        'content', left(msg.content, 400),
                        'created_at', msg.created_at,
                        'reply', msg.parent_id is not null) as x
               from public.messages msg
               left join public.profiles p on p.id = msg.author_id
               where msg.deleted_at is null and msg.id in (
                 select n.message_id from public.notifications n
                 where n.recipient_id = o.recipient_id and n.conversation_id = c.id and n.read_at is null)
               order by msg.created_at desc
               limit 5) latest),
           'path', '/t/' || t.slug || '/messages?c=' || c.id || coalesce('&m=' || un.last_message::text, ''))
  from public.email_outbox o
  join public.conversations c on c.id = o.ref_id
  join public.teams t on t.id = c.team_id
  join auth.users u on u.id = o.recipient_id and u.email is not null
  cross join lateral (
    -- One message can bring two notifications (a mention in a DM): count messages, not notifications.
    select count(distinct n.message_id) as n,
           bool_or(n.kind = 'mention') as mentioned,
           (array_agg(coalesce(msg.parent_id, msg.id) order by n.created_at desc))[1] as last_message
    from public.notifications n
    left join public.messages msg on msg.id = n.message_id
    where n.recipient_id = o.recipient_id and n.conversation_id = c.id and n.read_at is null
      and n.kind in ('mention', 'message', 'thread')
  ) un
  left join public.email_settings es on es.user_id = o.recipient_id
  left join public.conversation_preferences cp on cp.conversation_id = c.id and cp.user_id = o.recipient_id
  where o.id = any(v_ids) and o.kind = 'chat'
    and un.n > 0
    and coalesce(es.chat, true)
    and coalesce(cp.notification_mode, 'mentions') <> 'muted';

  update public.email_outbox o set status = 'skipped'
  where o.id = any(v_ids) and not exists (select 1 from pg_temp.email_batch b where b.outbox_id = o.id);

  return query
    select b.outbox_id, b.kind, b.to_email, b.reply_to,
           case when exists (select 1 from pg_catalog.pg_timezone_names z where z.name = b.time_zone) then b.time_zone end,
           b.data
    from pg_temp.email_batch b;
end;
$function$;

-- ------------------------------------------------------------------ deleting a group or project

-- Found while testing this: its owner couldn't delete a group whose Files had a folder inside a folder
-- ("This folder holds a restricted folder you can’t open": by then they were no longer in the group), or
-- that had a plan ("This folder belongs to a plan"). When the whole group or project goes, everything in
-- it goes.
create or replace function private.check_folder_delete()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not exists (select 1 from public.teams t where t.id = old.team_id)
     or (old.workspace_id is not null and not exists (select 1 from public.workspaces w where w.id = old.workspace_id)) then
    return old;
  end if;
  if (select auth.uid()) is not null and exists (
    with recursive below as (
      select f.id, f.team_id, f.workspace_id, f.parent_id, f.access, f.created_by from public.doc_folders f where f.parent_id = old.id
      union all
      select c.id, c.team_id, c.workspace_id, c.parent_id, c.access, c.created_by from public.doc_folders c join below b on c.parent_id = b.id
    )
    select 1 from below b
     where private.file_level(b.team_id, b.workspace_id, b.parent_id, b.access, b.created_by, 'folder', b.id) < 3
  ) then
    raise exception 'This folder holds a restricted folder you can’t open' using errcode = '42501';
  end if;
  return old;
end;
$$;

create or replace function private.protect_plan_folders()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if (old.is_plans_root or old.plan_id is not null)
     and (select auth.uid()) is not null
     and coalesce(current_setting('devdock.plan_files', true), '') <> 'on'
     and (tg_op = 'DELETE' or new.name is distinct from old.name or new.parent_id is distinct from old.parent_id or new.access is distinct from old.access)
     and exists (select 1 from public.teams t where t.id = old.team_id) then
    raise exception 'This folder belongs to a plan: rename or delete the plan instead' using errcode = 'DD002';
  end if;
  return case when tg_op = 'DELETE' then old else new end;
end;
$$;
