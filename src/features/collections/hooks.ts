import { useSuspenseQuery } from '@tanstack/react-query'
import { useEffect, useState } from 'react'
import { useAuth } from '@/features/auth/hooks'
import { useCurrentTeam } from '@/features/teams/hooks'
import { teamCollectionsQuery, teamWorkspacesQuery } from '@/features/workspaces/api'
import {
  availableCollections,
  COLLECTION_VIEW_EVENT,
  inCollection,
  pickCollection,
  readCollectionView,
  rememberCollectionView,
} from './view'

/**
 * The group's collection with this id (name and type, for "Development" labels), from the shell's
 * cache: no request. null for none or one the caller can't see.
 */
export function useCollection(collectionId: string | null | undefined) {
  const { team } = useCurrentTeam()
  const collections = useSuspenseQuery(teamCollectionsQuery(team.id)).data
  return (collectionId && collections.find((c) => c.id === collectionId)) || null
}

/** The collection remembered for a group in this browser; follows changes made anywhere in the tab. */
function useRememberedCollection(teamId: string) {
  const [remembered, setRemembered] = useState(() => readCollectionView(teamId))
  useEffect(() => {
    const update = () => setRemembered(readCollectionView(teamId))
    update()
    window.addEventListener(COLLECTION_VIEW_EVENT, update)
    return () => window.removeEventListener(COLLECTION_VIEW_EVENT, update)
  }, [teamId])
  return remembered
}

/**
 * The collection being looked at in the current group, and the group's workspaces narrowed to it.
 * `collection` is null in a group without collections: then nothing is narrowed. Reads only what the
 * shell already loaded (one cache entry), so it adds no request wherever it is used.
 *
 * `inView(workspaceId, collectionId)` is for lists that mix scopes: a group-level row (workspace null)
 * shows in every view unless it was put in another collection the person can switch to. (One in a
 * collection they can't switch to was shared with them or made by them: it shows everywhere.)
 *
 * `home` is the collection new group-level things go in: the one being looked at, when the person is in
 * it (null otherwise, and in groups without collections: then they are for the whole group).
 */
export function useCollectionView() {
  const { user } = useAuth()
  const { team, can } = useCurrentTeam()
  const collections = useSuspenseQuery(teamCollectionsQuery(team.id)).data
  const everything = useSuspenseQuery(teamWorkspacesQuery(team.id)).data
  const remembered = useRememberedCollection(team.id)
  const available = availableCollections(collections, everything, user.id, can.isAdmin)
  const collection = pickCollection(available, remembered, user.id)
  // Things outside any collection belong to the whole group, so every view shows them.
  const workspaces = collection
    ? everything.filter((w) => w.collection_id === collection.id || !collections.some((c) => c.id === w.collection_id))
    : everything
  const ids = new Set(workspaces.map((w) => w.id))
  const showsGroupItem = (collectionId: string | null | undefined) =>
    !collection || !collectionId || collectionId === collection.id || !available.some((c) => c.id === collectionId)
  return {
    collection,
    collections: available,
    workspaces,
    home: collection && inCollection(collection, user.id, can.isAdmin) ? collection : null,
    inView: (workspaceId: string | null, collectionId?: string | null) =>
      workspaceId === null ? showsGroupItem(collectionId) : !collection || ids.has(workspaceId),
    /** The name of any collection of the group (for "Development only" labels); null if unknown. */
    collectionName: (collectionId: string | null | undefined) =>
      (collectionId && collections.find((c) => c.id === collectionId)?.name) || null,
    setCollection: (collectionId: string) => rememberCollectionView(team.id, collectionId),
  }
}
