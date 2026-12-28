import type { Range } from '@tiptap/core'
import { Table, TableCell, TableHeader, TableRow } from '@tiptap/extension-table'
import type { Node as ProseMirrorNode } from '@tiptap/pm/model'

/** What an inline atom inside a cell reads as (the text copy never carries a linked item's title). */
function leafText(node: ProseMirrorNode): string {
  if (node.type.name === 'fileLink') return node.attrs.kind === 'diagram' ? '[diagram]' : '[doc]'
  return ' '
}

/**
 * Tables. The plain-text copy (documents.content, and what's copied as text) keeps one line per
 * row, `Plan | Price`, so search and Calsko AI can still tell which cells belong together.
 */
const DocTable = Table.extend({
  renderText(props) {
    const { node: table, pos } = props
    // TipTap passes the asked-for range too, but its type leaves it out.
    const { range } = props as { range?: Range }
    const from = range?.from ?? 0
    const to = range?.to ?? Infinity
    const rows: string[] = []
    table.forEach((row, rowOffset) => {
      const cells: string[] = []
      row.forEach((cell, cellOffset) => {
        // +1 into the table, +1 into the row, +1 into the cell.
        const start = pos + rowOffset + cellOffset + 3
        const end = start + cell.content.size
        // Only the part that was asked for: copying a word in a cell copies that word.
        if (end < from || start > to) return
        cells.push(cell.textBetween(Math.max(from, start) - start, Math.min(to, end) - start, ' ', leafText))
      })
      if (cells.length) rows.push(cells.join(' | '))
    })
    return rows.join('\n')
  },
}).configure({ cellMinWidth: 120 })

export const DocTableKit = [DocTable, TableRow, TableHeader, TableCell]
