import type { JSONContent } from '@tiptap/core'
import { markdownDoc } from '@/features/docs/editor/markdown'
import type { ImportSource } from './fields'

// Descriptions in the file → the issue editor's JSON. Loaded only with the import page.

/** Text as paragraphs: blank lines split them, single line breaks are kept. */
export function plainTextDoc(text: string): JSONContent {
  return {
    type: 'doc',
    content: text
      .split(/\n\s*\n/)
      .map((block) => block.trim())
      .filter(Boolean)
      .map((block) => ({
        type: 'paragraph',
        content: block.split('\n').flatMap((line, i) => [...(i ? [{ type: 'hardBreak' }] : []), ...(line ? [{ type: 'text', text: line }] : [])]),
      })),
  }
}

/**
 * Linear and Notion write Markdown; Jira writes its own wiki markup, which reads better as plain
 * text than as Markdown gone wrong. Anything the schema refuses falls back to plain text too.
 */
export function descriptionDoc(text: string, source: ImportSource): JSONContent | null {
  if (!text.trim()) return null
  if (source !== 'jira') {
    try {
      return markdownDoc(text)
    } catch (error) {
      console.warn('[import] Description kept as plain text', error)
    }
  }
  return plainTextDoc(text)
}
