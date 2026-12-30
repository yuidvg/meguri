// 抽出用。セレクタはアダプタの定数だけを使い、店舗の HTML を再出力しない。
import { parseDocument } from 'htmlparser2'
import { selectAll, is } from 'css-select'
import { isTag, hasChildren, type AnyNode, type Element } from 'domhandler'
import { textContent, removeElement } from 'domutils'

class Nodes {
  constructor(nodes: AnyNode[]) {
    this.nodes = nodes
  }
  readonly nodes: AnyNode[]
  get length() {
    return this.nodes.length
  }
  toArray() {
    return this.nodes
  }
  each(fn: (index: number, e: AnyNode) => void) {
    this.nodes.forEach((e, i) => fn(i, e))
  }
  first() {
    return this.eq(0)
  }
  eq(i: number) {
    return new Nodes(this.nodes.slice(i, i + 1))
  }
  text() {
    return textContent(this.nodes)
  }
  attr(key: string) {
    const e = this.nodes[0]
    return e && isTag(e) ? (e.attribs[key] as string | undefined) : undefined
  }
  is(selector: string) {
    return this.nodes.some((n) => isTag(n) && is<AnyNode, Element>(n, selector))
  }
  contents() {
    return new Nodes(this.nodes.flatMap((n) => (hasChildren(n) ? n.children : [])))
  }
  find(selector: string) {
    return new Nodes(
      this.nodes.flatMap((n) => (hasChildren(n) ? selectAll<AnyNode, Element>(selector, n) : [])),
    )
  }
  remove() {
    for (const e of this.nodes) if (isTag(e)) removeElement(e)
  }
  closest(selector: string) {
    for (let n: AnyNode | null = this.nodes[0]; n; n = n.parent)
      if (isTag(n) && is<AnyNode, Element>(n, selector)) return new Nodes([n])
    return new Nodes([])
  }
  nextAll(selector: string) {
    const nodes: Element[] = []
    for (let n = this.nodes[0]?.next; n; n = n.next)
      if (isTag(n) && is<AnyNode, Element>(n, selector)) nodes.push(n)
    return new Nodes(nodes)
  }
}

export function load(html: string) {
  const root = new Nodes([parseDocument(html, { withStartIndices: true })])
  function select(key: string | AnyNode, within = root) {
    return typeof key === 'string' ? within.find(key) : new Nodes([key])
  }
  select.root = () => root
  return select
}
export type Dom = ReturnType<typeof load>
