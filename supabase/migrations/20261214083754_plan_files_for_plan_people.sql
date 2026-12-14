-- A plan's files belong to the people working on the plan (WA-196, owner's request 2026-12-14).
--
-- Until now a plan's folder in Files (Plans → <plan>) was group-wide: everyone in the group, students
-- in another collection included, could open its Brief, its Whiteboard and every file added on the plan
-- page. Now a plan's folder and everything in it opens only for:
--   * group owners/admins (as everywhere);
--   * the plan's lead and whoever created the plan;
--   * people who can open a project or course with issues in the plan;
--   * whoever made the file, and people it (or a folder above it) is shared with.
-- Nobody else sees that these files exist. The group's "Plans" folder (and anything in it that isn't a
-- plan's, such as what a deleted plan left behind) shows only to people working on at least one plan.
-- Plans themselves (name, status, the issues each person can see) don't change.
--
-- private.file_level() decides every read, write, image, move and share of a file, so this one change
-- covers all of them.

-- ------------------------------------------------------------------ who works on a plan

create function private.works_on_plan(p_plan uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
      from public.plans p
     where p.id = p_plan
       and (
         p.lead_id = (select auth.uid())
         or p.created_by = (select auth.uid())
         or private.is_team_admin(p.team_id)
         or exists (
           select 1
             from (select distinct i.workspace_id from public.issues i where i.plan_id = p.id) x
            where private.can_view_workspace(x.workspace_id)
         )
       )
  );
$$;

create function private.works_on_a_plan(t uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (select 1 from public.plans p where p.team_id = t and private.works_on_plan(p.id));
$$;

-- The folder is the group's Plans folder or inside it (folders nest at most 3 levels).
create function private.in_plans_folder(f uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  with recursive up as (
    select d.id, d.parent_id, d.is_plans_root, 1 as n from public.doc_folders d where d.id = f
    union all
    select d.id, d.parent_id, d.is_plans_root, up.n + 1 from public.doc_folders d join up on d.id = up.parent_id where up.n < 4
  )
  select exists (select 1 from up where up.is_plans_root);
$$;

revoke all on function private.in_plans_folder(uuid) from public, anon, authenticated;
grant execute on function private.in_plans_folder(uuid) to authenticated;
revoke all on function private.works_on_plan(uuid) from public, anon, authenticated;
revoke all on function private.works_on_a_plan(uuid) from public, anon, authenticated;
grant execute on function private.works_on_plan(uuid) to authenticated;
grant execute on function private.works_on_a_plan(uuid) to authenticated;

-- ------------------------------------------------------------------ the level

-- As in 20261027090000_lesson_files, plus the plan step after the restricted check.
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

  -- Plan files: a group-level item in a plan's folder opens for the people working on the plan, for
  -- whoever made it, and through a share on a folder above it (at that share's role). The group's
  -- Plans folder and anything else in it open for people working on any plan.
  if w is null and v_start is not null and p_owner is distinct from me then
    v_plan := private.plan_of_folder(v_start);
    if v_plan is not null then
      if not private.works_on_plan(v_plan) then
        with recursive up as (
          select d.id, d.parent_id, 1 as n from public.doc_folders d where d.id = v_start
          union all
          select d.id, d.parent_id, up.n + 1 from public.doc_folders d join up on d.id = up.parent_id where up.n < 4
        )
        select max(case s.role when 'editor' then 2 else 1 end)::smallint into v_share_cap
          from up join public.file_shares s on s.folder_id = up.id
         where s.user_id = me;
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

-- ------------------------------------------------------------------ the plan's own calls

-- The plan page asks this to show its files, New and Start the whiteboard (computed column).
create function public.plan_files_open(p public.plans)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select private.works_on_plan(p.id);
$$;

revoke execute on function public.plan_files_open(public.plans) from public, anon;
grant execute on function public.plan_files_open(public.plans) to authenticated;

-- Starting a plan's whiteboard: the people working on it (others couldn't open it afterwards).
create or replace function public.plan_whiteboard(p_plan_id uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_team uuid;
begin
  select p.team_id into v_team from public.plans p where p.id = p_plan_id;
  if v_team is null or not private.is_team_member(v_team) then
    raise exception 'Plan not found' using errcode = '42501';
  end if;
  if not private.works_on_plan(p_plan_id) then
    raise exception 'Only people working on this plan can start its whiteboard' using errcode = '42501';
  end if;
  perform private.ensure_plan_files(p_plan_id, true);
  return (select p.whiteboard_id from public.plans p where p.id = p_plan_id);
end;
$$;

-- What deleting a plan takes with it: only for the people working on it (deleting needs its lead,
-- its creator or an owner/admin anyway).
create or replace function public.plan_files(p_plan_id uuid)
returns table (doc_ids uuid[], whiteboards integer, folders integer)
language sql
stable
security definer
set search_path = ''
as $$
  with recursive tree as (
    select f.id from public.doc_folders f join public.plans p on p.folder_id = f.id
     where p.id = p_plan_id and private.is_team_member(p.team_id) and private.works_on_plan(p.id)
    union all
    select f.id from public.doc_folders f join tree t on f.parent_id = t.id
  )
  select
    coalesce((select array_agg(d.id) from public.documents d where d.folder_id in (select id from tree)), '{}'),
    (select count(*)::integer from public.diagrams g where g.folder_id in (select id from tree)),
    greatest((select count(*)::integer from tree) - 1, 0);
$$;
