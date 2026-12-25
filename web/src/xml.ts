/** An element of an XML file: its plain name, its attributes, what is in it. */
export interface Node { name: string; attributes: Map<string, string>; children: (Node | string)[] }

const entities: Record<string, string> = { amp: '&', lt: '<', gt: '>', quot: '"', apos: '\'' }

/** The outermost element. What comes before a mistake counts, as the system's reader has it (a browser's gives nothing then). */
export function parseXML(text: string): Node | undefined {
  const own = { ...entities }, open: Node[] = []; let root: Node | undefined, at = 0
  const plain = (s: string) => !s.includes('&') ? s : s.replace(/&(#x[0-9a-f]+|#[0-9]+|[^;\s&]+);/gi, (all, k: string) => {
    if (k[0] !== '#') return own[k] ?? all
    const code = /^#x/i.test(k) ? parseInt(k.slice(2), 16) : parseInt(k.slice(1), 10)
    return code <= 0x10FFFF ? String.fromCodePoint(code) : ''
  })
  const add = (s: string) => { if (s) open.at(-1)?.children.push(s) }
  const tag = /<([^\s/>]+)((?:\s+[^\s=/>]+\s*=\s*(?:"[^"]*"|'[^']*'))*)\s*(\/?)>/y, attribute = /([^\s=/>]+)\s*=\s*(?:"([^"]*)"|'([^']*)')/g
  const after = (end: string, from: number) => { const i = text.indexOf(end, from); return i < 0 ? text.length : i + end.length }
  while (at < text.length) {
    const next = text.indexOf('<', at)
    if (next < 0) break
    add(plain(text.slice(at, next)))
    at = next
    if (text.startsWith('<!--', at)) at = after('-->', at + 4)
    else if (text.startsWith('<![CDATA[', at)) { const end = after(']]>', at + 9); add(text.slice(at + 9, end - 3)); at = end }
    else if (text.startsWith('<?', at)) at = after('?>', at + 2)
    else if (text.startsWith('<!', at)) {   // a DOCTYPE, which may name entities (older Illustrator files do)
      const inner = text.indexOf('[', at), end = text.indexOf('>', at), last = inner >= 0 && inner < end ? after(']', inner) : at
      for (const m of text.slice(at, last).matchAll(/<!ENTITY\s+(\S+)\s+(?:"([^"]*)"|'([^']*)')/g)) own[m[1]!] = m[2] ?? m[3] ?? ''
      at = after('>', last)
    } else if (text.startsWith('</', at)) {
      const end = after('>', at)
      if (open.pop()?.name !== text.slice(at + 2, end - 1).trim()) return root
      at = end
      if (!open.length) return root
    } else {
      tag.lastIndex = at
      const m = tag.exec(text)
      if (!m) return root
      const node: Node = { name: m[1]!, attributes: new Map(), children: [] }
      for (const a of m[2]!.matchAll(attribute)) node.attributes.set(a[1]!, plain(a[2] ?? a[3] ?? '').replace(/[\t\n\r]/g, ' '))
      if (open.length) open.at(-1)!.children.push(node); else if (!root) root = node
      if (!m[3]) open.push(node); else if (!open.length) return root
      at = tag.lastIndex
    }
  }
  return root
}
