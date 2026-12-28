import type { JSONContent } from '@tiptap/core'
import { getSchema } from '@tiptap/core'
import Highlight from '@tiptap/extension-highlight'
import { TaskItem, TaskList } from '@tiptap/extension-list'
import { MarkdownManager } from '@tiptap/markdown'
import StarterKit from '@tiptap/starter-kit'
import { DocTableKit } from './table'

// Markdown → the docs editor's JSON. Only ever loaded on demand (a Markdown paste, the issue import).
// The nodes and marks have the editor's names (extensions.ts), without what only editing needs:
// CodeBlockLowlight saves the same `codeBlock` with a `language`, so the plain code block reads
// the same and keeps highlight.js out of this chunk.
const extensions = [
  StarterKit.configure({ heading: { levels: [1, 2, 3] }, link: { autolink: false, defaultProtocol: 'https' } }),
  Highlight,
  TaskList,
  TaskItem.configure({ nested: true }),
  ...DocTableKit,
]
const schema = getSchema(extensions)
const markdown = new MarkdownManager({ extensions })

const BLOCKS = new Set([
  'paragraph',
  'heading',
  'bulletList',
  'orderedList',
  'taskList',
  'codeBlock',
  'blockquote',
  'horizontalRule',
  'table',
])

/** Images become links: the editor's image node holds only files stored in Calsko. Code is left as written. */
function imagesAsLinks(text: string): string {
  return text
    .split(/(```[\s\S]*?(?:```|$)|`[^`\n]*`)/)
    .map((part, i) =>
      i % 2
        ? part
        : part.replace(/!\[([^\]]*)\]\(([^)\s]+)[^)]*\)/g, (_m, alt: string, url: string) => `[${alt.trim() || 'Image'}](${url})`),
    )
    .join('')
}

/** Inline content left at the top level goes into paragraphs; headings deeper than H3 become H3. */
function tidy(doc: JSONContent): JSONContent {
  const content: JSONContent[] = []
  let loose: JSONContent[] = []
  const flush = () => {
    if (loose.length) content.push({ type: 'paragraph', content: loose })
    loose = []
  }
  for (const node of doc.content ?? []) {
    if (!BLOCKS.has(node.type ?? '')) {
      loose.push(node)
      continue
    }
    flush()
    content.push(node.type === 'heading' ? { ...node, attrs: { ...node.attrs, level: Math.min(3, Number(node.attrs?.level) || 1) } } : node)
  }
  flush()
  return { type: 'doc', content }
}

/** Throws when the text can't be read as something the editor can show (callers fall back to plain text). */
export function markdownDoc(text: string): JSONContent {
  const doc = tidy(markdown.parse(imagesAsLinks(text)))
  schema.nodeFromJSON(doc).check()
  if (!doc.content?.length) throw new Error('Nothing to show')
  return doc
}
