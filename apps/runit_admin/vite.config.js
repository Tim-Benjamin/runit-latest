import { existsSync, readFileSync } from 'node:fs'
import { resolve } from 'node:path'
import { defineConfig, loadEnv } from 'vite'
import react from '@vitejs/plugin-react'

// Reuse the apps' env.json at the project root, so the keys live in one place.
// A .env.local in this folder still wins if you ever need different values.
function fromEnvJson() {
  const file = resolve(import.meta.dirname, '../../env.json')
  if (!existsSync(file)) return {}
  try {
    const env = JSON.parse(readFileSync(file, 'utf8'))
    return {
      VITE_SUPABASE_URL: env.SUPABASE_URL,
      VITE_SUPABASE_PUBLISHABLE_KEY: env.SUPABASE_PUBLISHABLE_KEY,
    }
  } catch {
    return {}
  }
}

export default defineConfig(({ mode }) => {
  const local = loadEnv(mode, import.meta.dirname, 'VITE_')
  const shared = fromEnvJson()
  const pick = (k) => local[k] || shared[k] || ''
  return {
    plugins: [react()],
    server: { port: 5173 },
    define: {
      'import.meta.env.VITE_SUPABASE_URL': JSON.stringify(pick('VITE_SUPABASE_URL')),
      'import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY': JSON.stringify(pick('VITE_SUPABASE_PUBLISHABLE_KEY')),
    },
  }
})
