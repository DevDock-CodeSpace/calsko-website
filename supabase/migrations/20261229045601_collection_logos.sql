-- An optional logo per collection, shown in place of its type icon. It goes in the public team-logos
-- bucket under the group's own folder (<team_id>/<uuid>.<ext>), so the bucket's rules already limit
-- writes to the group's owners and admins, the same people who may edit collections.

alter table public.workspace_collections add column logo_path text;

comment on column public.workspace_collections.logo_path is
  'Path in the public team-logos bucket (<team_id>/<uuid>.<ext>); null = the icon of its type.';

grant insert (logo_path), update (logo_path) on table public.workspace_collections to authenticated;
