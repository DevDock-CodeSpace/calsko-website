-- Replaced and removed logos stayed in the bucket: Storage only deletes files the caller can also
-- select, and team-logos had no select policy (its public URLs don't need one). Admins may now see
-- the files in their own group's folder, so the app's delete works.
create policy "Team admins can see their group's logo files"
  on storage.objects for select to authenticated
  using (
    bucket_id = 'team-logos'
    and private.is_team_admin(private.to_uuid((storage.foldername(name))[1]))
  );
