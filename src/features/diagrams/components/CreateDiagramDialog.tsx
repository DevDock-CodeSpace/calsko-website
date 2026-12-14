import { CreateInScopeDialog } from '@/components/CreateInScopeDialog'
import { useCurrentTeam } from '@/features/teams/hooks'
import { diagramPath } from '@/features/teams/nav'
import { createDiagram } from '../api'
import { useCanWriteDiagrams } from '../hooks'

/**
 * New diagram (Team-wide or a workspace). With `workspaceId` the scope is fixed; with `folderId`
 * it's created in that folder (group-wide when `workspaceId` is omitted), like a new doc.
 * `open`/`onOpenChange` open it from a "New" menu instead of its own button.
 */
export function CreateDiagramDialog({
  workspaceId,
  folderId,
  planName,
  folderCollection,
  groupWide = false,
  open,
  onOpenChange,
}: {
  workspaceId?: string
  folderId?: string | null
  /** The folder is (in) this plan's: say who opens it. */
  planName?: string
  /** A group-level folder's collection name (null: the whole group's): what it is made in takes it. */
  folderCollection?: string | null
  /** Fix the scope to group-wide (Files with the group's own place picked). */
  groupWide?: boolean
  open?: boolean
  onOpenChange?: (open: boolean) => void
}) {
  const { team } = useCurrentTeam()
  return (
    <CreateInScopeDialog
      noun="whiteboard"
      placeholder="System architecture"
      workspaceId={workspaceId}
      groupWideOnly={!workspaceId && (groupWide || !!folderId)}
      planName={planName}
      folderCollection={folderId ? (folderCollection ?? null) : undefined}
      canWrite={useCanWriteDiagrams()}
      create={(input) => createDiagram({ ...input, folderId: folderId ?? null })}
      queryKeys={[['diagrams', 'team'], ['diagrams', 'workspace']]}
      table="diagrams"
      pathFor={(id) => diagramPath(team.slug, id, workspaceId)}
      open={open}
      onOpenChange={onOpenChange}
    />
  )
}
