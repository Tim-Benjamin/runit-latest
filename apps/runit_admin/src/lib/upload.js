import { supabase } from './supabase'

/** Uploads to the public `media` bucket; returns the public https URL. */
export async function uploadMedia(file, folder) {
  const ext = (file.name.split('.').pop() || 'bin').toLowerCase()
  const path = `${folder}/${crypto.randomUUID()}.${ext}`
  const { error } = await supabase.storage.from('media').upload(path, file, {
    cacheControl: '31536000',
    contentType: file.type || undefined,
    upsert: false,
  })
  if (error) throw new Error(error.message)
  return supabase.storage.from('media').getPublicUrl(path).data.publicUrl
}

/** Grabs a frame from a video file as a JPEG (for status thumbnails). */
export function videoThumbnail(file, at = 0.5) {
  return new Promise((resolve) => {
    const video = document.createElement('video')
    video.preload = 'metadata'
    video.muted = true
    video.playsInline = true
    video.src = URL.createObjectURL(file)
    video.onloadeddata = () => { video.currentTime = Math.min(at, (video.duration || 1) / 2) }
    video.onseeked = () => {
      const canvas = document.createElement('canvas')
      const scale = Math.min(1, 720 / Math.max(video.videoWidth, video.videoHeight))
      canvas.width = Math.round(video.videoWidth * scale)
      canvas.height = Math.round(video.videoHeight * scale)
      canvas.getContext('2d').drawImage(video, 0, 0, canvas.width, canvas.height)
      canvas.toBlob((blob) => {
        URL.revokeObjectURL(video.src)
        resolve(blob ? new File([blob], 'thumb.jpg', { type: 'image/jpeg' }) : null)
      }, 'image/jpeg', 0.8)
    }
    video.onerror = () => resolve(null)
  })
}
