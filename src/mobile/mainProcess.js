import { App } from '@capacitor/app'
import { Capacitor } from '@capacitor/core'
import { Browser } from '@capacitor/browser'
import { Filesystem, Directory } from '@capacitor/filesystem'
import { Preferences } from '@capacitor/preferences'
import settingsSchema from '../../electron/plugins/electronStore/schema.js'

const SETTINGS_STORAGE_KEY = 'muffon.android.settings.v1'
const eventHandlers = new Map()
let settingsCache

function getDefaultSettings () {
  return Object.fromEntries(
    Object.entries(settingsSchema).map(([key, item]) => {
      const value = item.default ?? item.anyOf?.find(option => Object.hasOwn(option, 'default'))?.default
      return [key, value ?? null]
    })
  )
}

function parseJson (value) {
  if (typeof value !== 'string') return value
  try { return JSON.parse(value) } catch { return value }
}

function parseBytes (base64) {
  const binary = atob(base64)
  const bytes = new Uint8Array(binary.length)
  for (let index = 0; index < binary.length; index += 1) bytes[index] = binary.charCodeAt(index)
  return bytes
}

function toBase64 (bytes) {
  let binary = ''
  const chunkSize = 0x8000
  for (let offset = 0; offset < bytes.length; offset += chunkSize) {
    binary += String.fromCharCode(...bytes.subarray(offset, offset + chunkSize))
  }
  return btoa(binary)
}

function randomHex (length) {
  const bytes = crypto.getRandomValues(new Uint8Array(length))
  return Array.from(bytes, value => value.toString(16).padStart(2, '0')).join('')
}

function emit (command, value) {
  const handlers = eventHandlers.get(command)
  if (!handlers) return
  for (const callback of handlers) {
    try { callback({ type: 'muffon-android', command }, value) } catch (error) { console.error(error) }
  }
}

async function readSettings () {
  if (settingsCache) return settingsCache
  const defaults = getDefaultSettings()
  try {
    const result = await Preferences.get({ key: SETTINGS_STORAGE_KEY })
    settingsCache = { ...defaults, ...(result.value ? JSON.parse(result.value) : {}) }
  } catch {
    try {
      settingsCache = { ...defaults, ...JSON.parse(localStorage.getItem(SETTINGS_STORAGE_KEY) || '{}') }
    } catch {
      settingsCache = defaults
    }
  }
  return settingsCache
}

async function writeSettings (values) {
  const settings = await readSettings()
  Object.assign(settings, values)
  settingsCache = settings
  const value = JSON.stringify(settings)
  try {
    await Preferences.set({ key: SETTINGS_STORAGE_KEY, value })
  } catch {
    localStorage.setItem(SETTINGS_STORAGE_KEY, value)
  }
  return settings
}

async function readStoredFile (path) {
  if (path instanceof Blob) return new Uint8Array(await path.arrayBuffer())
  if (typeof path !== 'string' || !path) throw new Error('Dateipfad fehlt.')
  if (path.startsWith('data:')) {
    return parseBytes(path.slice(path.indexOf(',') + 1))
  }
  const result = await Filesystem.readFile({ path, directory: Directory.Data })
  return parseBytes(result.data)
}

async function decryptStoredFile ({ filePath, key, iv }) {
  const encrypted = await readStoredFile(filePath)
  const cryptoKey = await crypto.subtle.importKey(
    'raw', new TextEncoder().encode(key),
    { name: 'AES-CBC' }, false, ['decrypt']
  )
  return crypto.subtle.decrypt(
    { name: 'AES-CBC', iv: new TextEncoder().encode(iv) },
    cryptoKey,
    encrypted
  )
}

async function saveAudioFile ({ trackData: rawTrackData }) {
  const trackData = parseJson(rawTrackData)
  const audioUrl = trackData?.audio?.link
  if (!audioUrl) throw new Error('Für diesen Titel wurde keine Audiodatei gefunden.')

  const response = await fetch(audioUrl)
  if (!response.ok) throw new Error(`Download fehlgeschlagen (${response.status}).`)
  const audioBytes = new Uint8Array(await response.arrayBuffer())
  const key = randomHex(16)
  const iv = randomHex(8)
  const cryptoKey = await crypto.subtle.importKey(
    'raw', new TextEncoder().encode(key),
    { name: 'AES-CBC' }, false, ['encrypt']
  )
  const encrypted = await crypto.subtle.encrypt(
    { name: 'AES-CBC', iv: new TextEncoder().encode(iv) },
    cryptoKey,
    audioBytes
  )
  const fileName = crypto.randomUUID()
  await Filesystem.writeFile({
    path: fileName,
    data: toBase64(new Uint8Array(encrypted)),
    directory: Directory.Data
  })

  delete trackData.audio.link
  trackData.audio.local = { path: fileName, key, iv }
  trackData.uuid = fileName
  trackData.created = new Date().toISOString()
  return trackData
}

function sanitizeString (value) {
  const parser = new DOMParser()
  const documentValue = parser.parseFromString(String(value ?? ''), 'text/html')
  documentValue.querySelectorAll('script, style, iframe, object, embed, form').forEach(element => element.remove())
  documentValue.querySelectorAll('*').forEach(element => {
    for (const attribute of [...element.attributes]) {
      if (/^on/i.test(attribute.name) || /^(javascript|vbscript):/i.test(attribute.value.trim())) {
        element.removeAttribute(attribute.name)
      }
    }
  })
  return documentValue.body.innerHTML
}

async function sendAsyncCommand (command, value, extraValue) {
  switch (command) {
    case 'get-system-name': return 'android'
    case 'check-if-is-development': return false
    case 'check-native-theme': return { isDarkMode: window.matchMedia?.('(prefers-color-scheme: dark)').matches ?? false }
    case 'get-settings': return { ...(await readSettings()) }
    case 'get-settings-key': return (await readSettings())[value]
    case 'call-update-store': {
      const data = parseJson(value) || {}
      const settings = await readSettings()
      Object.assign(settings, data)
      settingsCache = settings
      if (extraValue?.isSave !== false) {
        const storedValue = JSON.stringify(settings)
        try { await Preferences.set({ key: SETTINGS_STORAGE_KEY, value: storedValue }) }
        catch { localStorage.setItem(SETTINGS_STORAGE_KEY, storedValue) }
      }
      emit('update-store', data)
      return settings
    }
    case 'add-settings-key-value': {
      const data = value || {}
      const settings = await readSettings()
      const current = Array.isArray(settings[data.key]) ? [...settings[data.key]] : []
      current.push(parseJson(data.value))
      await writeSettings({ [data.key]: current })
      return current
    }
    case 'delete-settings-key-value': {
      const data = value || {}
      const settings = await readSettings()
      const current = Array.isArray(settings[data.key]) ? settings[data.key] : []
      const next = current.filter(item => item?.uuid !== data.valueId)
      await writeSettings({ [data.key]: next })
      return next
    }
    case 'clear-cache': {
      if ('caches' in window) {
        const cacheNames = await caches.keys()
        await Promise.all(cacheNames.map(name => caches.delete(name)))
      }
      return true
    }
    case 'read-file': return readStoredFile(value?.filePath)
    case 'decrypt-file': return decryptStoredFile(value || {})
    case 'save-audio-file': return saveAudioFile(value || {})
    case 'delete-audio-file': {
      try { await Filesystem.deleteFile({ path: value, directory: Directory.Data }) } catch {}
      return true
    }
    case 'read-audio-file-cover': return value?.imageData?.[0] || value?.imageData || null
    case 'read-file-details': {
      const file = value?.filePath
      return { birthtimeMs: file instanceof File ? file.lastModified : Date.now(), size: file instanceof File ? file.size : 0 }
    }
    case 'read-audio-file-metadata': {
      const file = value?.filePath
      if (!(file instanceof File)) throw new Error('Diese lokale Datei kann auf Android nicht gelesen werden.')
      const title = file.name.replace(/\.[^.]+$/, '')
      return { common: { title, artist: '', album: '', picture: [] }, format: { duration: 0 } }
    }
    case 'read-remote-audio-file-metadata': {
      const url = value?.fileUrl
      const response = await fetch(url, { method: 'HEAD' })
      const length = Number(response.headers.get('content-length') || 0)
      return { format: { bitrate: length ? length * 8 : null, size: length || null }, common: {} }
    }
    default: return null
  }
}

function sendCommand (command, value) {
  const data = parseJson(value)
  switch (command) {
    case 'set-title':
      document.title = data ? `${data} · Muffon` : 'Muffon'
      break
    case 'navigate': emit('navigate', data); break
    case 'add-tab': emit('add-tab', data); break
    case 'set-active-tab': emit('set-active-tab', data); break
    case 'update-tab': emit('update-tab', data); break
    case 'delete-tab': emit('delete-tab', data); break
    case 'clear-tabs': emit('clear-tabs'); break
    case 'logout': emit('logout'); break
    case 'account-delete': emit('account-delete'); break
    case 'call-open-deep-link': break
    case 'call-quit':
    case 'quit': break
    case 'set-language':
      writeSettings({ 'profile.language': data })
      break
    case 'open-external-url': emit('open-external-url', data); break
    // Desktop-only integrations: intentionally inert on Android.
    case 'set-tray-tooltip':
    case 'toggle-tray':
    case 'connect-discord':
    case 'disconnect-discord':
    case 'set-discord-activity':
    case 'reset-discord-activity': break
    // Background image events are handled in-app when the source already has a stored data URL.
    case 'create-background-image': {
      const imageData = data?.imageData || ''
      if (!imageData.startsWith('data:image/')) break
      const imageId = crypto.randomUUID()
      const imageBytes = parseBytes(imageData.slice(imageData.indexOf(',') + 1))
      Filesystem.writeFile({
        path: imageId,
        data: toBase64(imageBytes),
        directory: Directory.Data
      }).then(() => emit('create-background-image', { id: imageId, path: imageId }))
        .catch(error => console.error('Hintergrundbild konnte nicht gespeichert werden:', error))
      break
    }
    case 'change-background-image': emit('change-background-image', data); break
    case 'reset-background-image': emit('reset-background-image'); break
    case 'delete-background-image':
      Filesystem.deleteFile({ path: data?.imageId, directory: Directory.Data }).catch(() => {})
      emit('delete-background-image', data)
      break
    default: emit(command, data)
  }
}

export function installMobileMainProcess () {
  if (window.mainProcess) return

  window.mainProcess = {
    getFilePath: file => file,
    openExternalLink: async url => {
      if (/^https?:\/\//i.test(String(url))) {
        await Browser.open({ url: String(url) })
      } else {
        window.location.href = String(url)
      }
    },
    sendCommand,
    sendAsyncCommand,
    addCommandHandler: (command, callback) => {
      if (!eventHandlers.has(command)) eventHandlers.set(command, new Set())
      eventHandlers.get(command).add(callback)
      return { remove: () => eventHandlers.get(command)?.delete(callback) }
    },
    sanitizeString
  }

  if (Capacitor.isNativePlatform()) {
    App.addListener('backButton', ({ canGoBack }) => {
      if (canGoBack || window.history.length > 1) window.history.back()
      else App.exitApp()
    })

    App.addListener('appUrlOpen', event => {
      try {
        const url = new URL(event.url)
        const path = `${url.pathname}${url.search}${url.hash}`.replace(/^\//, '')
        if (path) emit('open-deep-link', { path })
      } catch (error) {
        console.warn('Muffon deep link could not be opened:', error)
      }
    })
  }
}
