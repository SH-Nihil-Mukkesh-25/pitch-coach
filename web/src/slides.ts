/** Opens a PDF on this device. The file itself is never uploaded; only slide pictures go to the visitor's own AI account. */
import type { Slide } from './coach'

export const MAX_SLIDES = 20

export async function openDeck(file: File): Promise<Slide[]> {
  if (file.size > 40e6) throw new Error('That file is over 40 MB. Export a smaller PDF and try again.')
  const pdf = await import('pdfjs-dist')
  pdf.GlobalWorkerOptions.workerSrc = (await import('pdfjs-dist/build/pdf.worker.min.mjs?url')).default
  const task = pdf.getDocument({ data: await file.arrayBuffer() })
  const doc = await task.promise.catch(() => {
    throw new Error('That does not open as a PDF. In PowerPoint or Google Slides, use Download as PDF.')
  })
  if (doc.numPages > MAX_SLIDES) throw new Error(`That deck has ${doc.numPages} slides. ${MAX_SLIDES} is the most this can review.`)
  const out: Slide[] = []
  for (let n = 1; n <= doc.numPages; n++) {
    const page = await doc.getPage(n), size = page.getViewport({ scale: 1 })
    const viewport = page.getViewport({ scale: 960 / Math.max(size.width, size.height) })
    const canvas = Object.assign(document.createElement('canvas'), { width: Math.round(viewport.width), height: Math.round(viewport.height) })
    await page.render({ canvas, viewport }).promise
    const text = (await page.getTextContent()).items.map(i => ('str' in i ? i.str : '')).join(' ').replace(/\s+/g, ' ').trim()
    out.push({ image: canvas.toDataURL('image/jpeg', 0.8), text })
  }
  task.destroy()
  return out
}
