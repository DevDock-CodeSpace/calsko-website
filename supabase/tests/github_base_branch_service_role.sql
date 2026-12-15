-- The github Edge Function (service_role) can clear and set a project's base
-- branch, the branch-name checks still refuse bad names, and service_role still
-- can't run other private functions.
--
-- Run against a local or rehearsal database, never production:
--   psql "<dev or local url>" -v ON_ERROR_STOP=1 -f supabase/tests/github_base_branch_service_role.sql
--
-- Needs at least one row in public.workspace_repos. Runs in a transaction and rolls back.

begin;

set local role service_role;

do $$
declare
  v_ws uuid;
  v_repo uuid;
begin
  select workspace_id, repo_id into v_ws, v_repo from public.workspace_repos limit 1;
  if v_ws is null then
    raise exception 'needs a row in public.workspace_repos';
  end if;

  -- What the function does after creating an issue branch.
  update public.workspace_repos set base_branch = null where workspace_id = v_ws and repo_id = v_repo;
  if not found then raise exception 'FAIL: service_role could not clear base_branch'; end if;
  raise notice 'ok: service_role clears base_branch';

  update public.workspace_repos set base_branch = 'dev', done_branches = array['prod', 'dev']
    where workspace_id = v_ws and repo_id = v_repo;
  raise notice 'ok: service_role sets valid branch names';

  begin
    update public.workspace_repos set base_branch = 'has space' where workspace_id = v_ws and repo_id = v_repo;
    raise exception 'FAIL: a bad base branch name was accepted';
  exception when check_violation then
    raise notice 'ok: bad base branch name refused';
  end;

  begin
    update public.workspace_repos set done_branches = array['bad name'] where workspace_id = v_ws and repo_id = v_repo;
    raise exception 'FAIL: a bad done branch name was accepted';
  exception when check_violation then
    raise notice 'ok: bad done branch name refused';
  end;

  begin
    perform private.workspace_role(v_ws);
    raise exception 'FAIL: service_role can run other private functions';
  exception when insufficient_privilege then
    raise notice 'ok: other private functions stay closed';
  end;

  raise notice 'PASS github_base_branch_service_role';
end;
$$;

rollback;
