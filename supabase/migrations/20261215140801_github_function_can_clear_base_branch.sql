-- The github Edge Function writes workspace_repos as service_role: after it
-- creates an issue branch it clears the project's one-time base branch. Every
-- update re-checks the table's CHECK constraints, which call
-- private.is_branch_name / private.are_branch_names, and service_role could run
-- neither, so the branch was made on GitHub but the call ended in a 500
-- ("permission denied for function is_branch_name").
--
-- Let service_role use the private schema and run only these two checks: pure,
-- immutable name validators that read no data. Every other private function
-- still needs its own grant.
grant usage on schema private to service_role;
grant execute on function private.is_branch_name(text), private.are_branch_names(text[]) to service_role;
