-- A retry after a successful single-use invite redemption must not fail just because
-- the invite was consumed by the first request.
create or replace function public.join_team(invite_code text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  caller uuid := auth.uid();
  digits text := upper(regexp_replace(coalesce(invite_code, ''), '[^0-9A-Za-z]', '', 'g'));
  invite public.team_invites%rowtype;
begin
  if caller is null then
    raise exception 'not_authenticated' using errcode = '42501';
  end if;

  if char_length(digits) = 12 then
    select * into invite
    from public.team_invites i
    where i.code = substr(digits, 1, 4) || '-' || substr(digits, 5, 4) || '-' || substr(digits, 9, 4)
    for update;
  end if;

  if invite.id is null then
    raise exception 'invalid_invite'
      using errcode = 'P0001',
            hint = 'The invite code is invalid, expired, or has no uses left.';
  end if;

  -- A previous request may have committed the membership even if its response was lost.
  -- Return success to that same member without consuming another use.
  if exists (
    select 1
    from public.team_members m
    where m.team_id = invite.team_id
      and m.user_id = caller
  ) then
    return invite.team_id;
  end if;

  if (invite.expires_at is not null and invite.expires_at <= now())
     or (invite.max_uses is not null and invite.use_count >= invite.max_uses)
  then
    raise exception 'invalid_invite'
      using errcode = 'P0001',
            hint = 'The invite code is invalid, expired, or has no uses left.';
  end if;

  insert into public.team_members (team_id, user_id, role)
  values (invite.team_id, caller, 'member')
  on conflict (team_id, user_id) do nothing;

  if found then
    update public.team_invites
    set use_count = use_count + 1
    where id = invite.id;
  end if;

  return invite.team_id;
end;
$$;
