import { useRef, useState } from 'react'
import { ImagePlus } from 'lucide-react'

/** Drag-and-drop or click to pick a file; shows a preview. */
export default function Upload({ accept, file, onFile, hint }) {
  const input = useRef(null)
  const [over, setOver] = useState(false)
  const url = file ? URL.createObjectURL(file) : null
  const isVideo = file?.type?.startsWith('video/')
  return (
    <div className={`upload ${over ? 'over' : ''}`}
      onClick={() => input.current?.click()}
      onDragOver={(e) => { e.preventDefault(); setOver(true) }}
      onDragLeave={() => setOver(false)}
      onDrop={(e) => { e.preventDefault(); setOver(false); const f = e.dataTransfer.files?.[0]; if (f) onFile(f) }}>
      {file ? (isVideo ? <video src={url} muted autoPlay loop playsInline /> : <img src={url} alt="" />) : <ImagePlus size={30} color="var(--cyprus)" />}
      <div style={{ fontWeight: 700 }}>{file ? file.name : 'Drop a file or click to choose'}</div>
      {hint && <div className="small muted">{hint}</div>}
      <input ref={input} type="file" accept={accept} hidden onChange={(e) => { const f = e.target.files?.[0]; if (f) onFile(f); e.target.value = '' }} />
    </div>
  )
}
