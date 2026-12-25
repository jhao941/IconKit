import { Picture } from './picture.js'

/** A .icon as it lies on a server, in a dropped or chosen folder, or in a zip: icon.json, and the pictures by the names it calls them. */
export class IconFile {
  readonly json: unknown
  private readonly asset: (name: string) => Promise<Blob>
  private readonly known = new Map<string, Promise<Picture | undefined>>()
  private constructor(json: unknown, asset: (name: string) => Promise<Blob>) { this.json = json; this.asset = asset }

  /** Read once, then kept. undefined: there is none, or it can't be read. */
  picture(name: string): Promise<Picture | undefined> {
    let p = this.known.get(name)
    if (!p) this.known.set(name, p = this.asset(name).then(b => Picture.read(b, name)).catch(() => undefined))
    return p
  }

  /** From an address, such as `icons/Example.icon`: a folder there, with everything in it as it is. */
  static async at(url: string | URL): Promise<IconFile> {
    const base = String(url).replace(/\/?$/, '/'), escaped = (s: string) => s.split('/').map(encodeURIComponent).join('/')
    const get = async (path: string) => { const r = await fetch(base + escaped(path)); if (!r.ok) throw new Error(`${path}: ${r.status}`); return r.blob() }
    return new IconFile(JSON.parse(await (await get('icon.json')).text()), n => get('Assets/' + n))
  }

  /** From files by their paths, with or without the folder's own name in front. */
  static async from(files: Map<string, () => Promise<Blob>>): Promise<IconFile> {
    const at = [...files.keys()].filter(p => /(^|\/)icon\.json$/.test(p) && !p.startsWith('__MACOSX')).sort((a, b) => a.length - b.length)[0]
    if (at === undefined) throw new Error('no icon.json')
    const base = at.slice(0, -'icon.json'.length)
    const get = (path: string) => {   // (zips and folders may write accents either way)
      const f = files.get(base + path) ?? files.get((base + path).normalize('NFD')) ?? files.get((base + path).normalize('NFC'))
      return f ? f() : Promise.reject(new Error(`${path} is missing`))
    }
    return new IconFile(JSON.parse(await (await get('icon.json')).text()), n => get('Assets/' + n))
  }

  /** From `<input type="file" webkitdirectory>`, or a zip chosen in a plain one. */
  static fromInput(list: Iterable<File>): Promise<IconFile> {
    const files = [...list], one = files[0]
    if (files.length === 1 && one && !one.webkitRelativePath) return IconFile.fromZip(one)
    return IconFile.from(new Map(files.map(f => [f.webkitRelativePath || f.name, async () => f])))
  }

  /**
   * From a drop; to be called while the event is being handled. To Safari on a Mac that knows the format a .icon is one thing, not a
   * folder: it won't let a page look into it, but hands it over as a zip.
   */
  static async fromDrop(data: DataTransfer): Promise<IconFile> {
    const item = data.items[0], entry = item?.webkitGetAsEntry(), file = item?.getAsFile()   // (now, before the drop is over)
    if (entry?.isDirectory) try { return await IconFile.fromFolder(entry as FileSystemDirectoryEntry) } catch (e) { if (!file) throw e }
    if (!file) throw new Error('nothing to read')
    return IconFile.fromZip(file)
  }
  private static async fromFolder(folder: FileSystemDirectoryEntry): Promise<IconFile> {
    const files = new Map<string, () => Promise<Blob>>()
    const walk = async (e: FileSystemEntry): Promise<void> => {
      if (e.isFile) { files.set(e.fullPath.slice(1), () => new Promise((ok, no) => (e as FileSystemFileEntry).file(ok, no))); return }
      const reader = (e as FileSystemDirectoryEntry).createReader()
      for (;;) {   // (it gives a hundred at a time)
        const some = await new Promise<FileSystemEntry[]>((ok, no) => reader.readEntries(ok, no))
        if (!some.length) return
        for (const x of some) await walk(x)
      }
    }
    await walk(folder)
    return IconFile.from(files)
  }

  static async fromZip(zip: Blob): Promise<IconFile> {
    const b = new DataView(await zip.arrayBuffer()), files = new Map<string, () => Promise<Blob>>(), text = new TextDecoder()
    let end = b.byteLength - 22
    while (end >= 0 && b.getUint32(end, true) !== 0x06054b50) end--
    if (end < 0) throw new Error('not a zip')
    for (let i = b.getUint16(end + 10, true), p = b.getUint32(end + 16, true); i > 0; i--) {
      const packed = b.getUint16(p + 10, true) !== 0, size = b.getUint32(p + 20, true), n = b.getUint16(p + 28, true), at = b.getUint32(p + 42, true)
      files.set(text.decode(new Uint8Array(b.buffer, p + 46, n)), async () => {
        const raw = new Blob([new Uint8Array(b.buffer as ArrayBuffer, at + 30 + b.getUint16(at + 26, true) + b.getUint16(at + 28, true), size)])
        return packed ? new Response(raw.stream().pipeThrough(new DecompressionStream('deflate-raw'))).blob() : raw
      })
      p += 46 + n + b.getUint16(p + 30, true) + b.getUint16(p + 32, true)
    }
    return IconFile.from(files)
  }
}
