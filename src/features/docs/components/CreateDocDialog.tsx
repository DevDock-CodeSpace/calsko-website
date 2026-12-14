import { CreateInScopeDialog } from '@/components/CreateInScopeDialog'
import { useCurrentTeam } from '@/features/teams/hooks'
import { docPath } from '@/features/teams/nav'
import { createDocument } from '../api'
import { useCanEditDocs } from '../hooks'

/**
 * New doc. With `workspaceId` the scope is that workspace; with `folderId`
 * it's created in that folder (whose scope is fixed: the workspace's, or
 * group-wide when `workspaceId` is omitted). `open`/`onOpenChange` open it
 * from a "New" menu instead of its own button.
 */
export function CreateDocDialog({
  workspaceId,
  folderId,
  planName,
  groupWide = false,
  open,
  onOpenChange,
}: {
  workspaceId?: string
  folderId?: string | null
  /** The folder is (in) this plan's: say who opens it. */
  planName?: string
  /** Fix the scope to group-wide (Files with the group's own place picked). */
  groupWide?: boolean
  open?: boolean
  onOpenChange?: (open: boolean) => void
}) {
  const { team } = useCurrentTeam()
  return (
    <CreateInScopeDialog
      noun="doc"
      placeholder="Onboarding checklist"
      workspaceId={workspaceId}
      groupWideOnly={!workspaceId && (groupWide || !!folderId)}
      planName={planName}
      canWrite={useCanEditDocs()}
      create={(input) => createDocument({ ...input, folderId: folderId ?? null })}
      queryKeys={[['documents', 'team'], ['documents', 'workspace']]}
      table="documents"
      // Open it where it was created: inside the workspace tab, or in the team view.
      pathFor={(id) => docPath(team.slug, id, workspaceId)}
      open={open}
      onOpenChange={onOpenChange}
    />
  )
}
