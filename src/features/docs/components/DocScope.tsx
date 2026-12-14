import { Globe, Goal } from 'lucide-react'
import { workspaceTypes } from '@/features/teams/permissions'
import type { DocSummary } from '../api'

/**
 * "Group-wide", the plan a group-level file belongs to (it sits in the plan's folder: only the people
 * working on the plan open it), or the workspace (type icon + title) a doc is assigned to.
 */
export function DocScope({ doc, plan }: { doc: Pick<DocSummary, 'workspace'>; plan?: string }) {
  if (!doc.workspace && plan) {
    return (
      <span className="flex min-w-0 items-center gap-1.5 text-xs text-muted-foreground" title="A plan’s file: only the people working on the plan can open it">
        <Goal className="size-3.5 shrink-0" />
        <span className="truncate">{plan}</span>
      </span>
    )
  }
  if (!doc.workspace) {
    return (
      <span className="flex items-center gap-1.5 text-xs text-muted-foreground">
        <Globe className="size-3.5 shrink-0" />
        Group-wide
      </span>
    )
  }
  const Icon = workspaceTypes[doc.workspace.type].icon
  return (
    <span className="flex min-w-0 items-center gap-1.5 text-xs text-muted-foreground">
      <Icon className="size-3.5 shrink-0" />
      <span className="truncate">{doc.workspace.title}</span>
    </span>
  )
}
