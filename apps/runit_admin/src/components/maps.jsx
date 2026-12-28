import { useEffect, useRef } from 'react'
import L from 'leaflet'
import { TileLayer, useMap } from 'react-leaflet'
import { initials } from '../lib/format'

export function Tiles() {
  return (
    <TileLayer
      url="https://{s}.basemaps.cartocdn.com/rastertiles/voyager/{z}/{x}/{y}{r}.png"
      attribution='&copy; <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a> &copy; <a href="https://carto.com/attributions">CARTO</a>'
      subdomains="abcd"
      maxZoom={20}
    />
  )
}

export function runnerIcon({ name, color, live = true, selected = false }) {
  return L.divIcon({
    className: '',
    iconSize: [40, 40],
    iconAnchor: [20, 20],
    popupAnchor: [0, -18],
    html: `<div class="runner-pin" style="transform: scale(${selected ? 1.2 : 1}); transition: transform .2s">
      ${live ? `<span class="halo" style="border:3px solid ${color}"></span>` : ''}
      <span class="disc" style="background:${color}; opacity:${live ? 1 : 0.55}">${initials(name)}</span>
    </div>`,
  })
}

export function stopIcon(letter, color) {
  return L.divIcon({
    className: '',
    iconSize: [26, 26],
    iconAnchor: [13, 30],
    html: `<div class="stop-pin" style="background:${color}"><b>${letter}</b></div>`,
  })
}

/**
 * A marker that glides to its new position instead of jumping.
 * Imperative on purpose: react-leaflet re-creates markers on icon changes.
 */
export function GlidingMarker({ position, icon, onClick, popup, zIndexOffset = 0 }) {
  const map = useMap()
  const marker = useRef(null)
  const frame = useRef(0)

  useEffect(() => {
    const m = L.marker(position, { icon, zIndexOffset }).addTo(map)
    marker.current = m
    return () => { cancelAnimationFrame(frame.current); m.remove() }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [map])

  useEffect(() => { marker.current?.setIcon(icon) }, [icon])
  useEffect(() => { marker.current?.setZIndexOffset(zIndexOffset) }, [zIndexOffset])

  useEffect(() => {
    const m = marker.current
    if (!m) return
    m.off('click')
    if (onClick) m.on('click', onClick)
    if (popup) m.bindPopup(popup); else m.unbindPopup()
  }, [onClick, popup])

  useEffect(() => {
    const m = marker.current
    if (!m) return
    const from = m.getLatLng()
    const to = L.latLng(position)
    if (from.distanceTo(to) < 0.5) return
    cancelAnimationFrame(frame.current)
    const start = performance.now()
    const dur = 1400
    const step = (now) => {
      const t = Math.min(1, (now - start) / dur)
      const e = t < 0.5 ? 2 * t * t : 1 - Math.pow(-2 * t + 2, 2) / 2
      m.setLatLng([from.lat + (to.lat - from.lat) * e, from.lng + (to.lng - from.lng) * e])
      if (t < 1) frame.current = requestAnimationFrame(step)
    }
    frame.current = requestAnimationFrame(step)
  }, [position[0], position[1]]) // eslint-disable-line react-hooks/exhaustive-deps

  return null
}

/** Moves the map when `target` changes ([lat, lng, zoom]). */
export function FlyTo({ target }) {
  const map = useMap()
  useEffect(() => {
    if (target) map.flyTo([target[0], target[1]], target[2] ?? 17, { duration: 0.9 })
  }, [target, map])
  return null
}

/** Fit the map to a GeoJSON boundary once it loads. */
export function FitGeoJson({ geojson }) {
  const map = useMap()
  useEffect(() => {
    if (!geojson) return
    try {
      const b = L.geoJSON(geojson).getBounds()
      if (b.isValid()) map.fitBounds(b, { padding: [30, 30] })
    } catch { /* bad shape */ }
  }, [geojson, map])
  return null
}
