import api, {clearToken, getToken} from './api'

export const IDLE_TIMEOUT_MS = 30 * 60 * 1000
const CHECK_EVERY_MS = 15 * 1000
const ACTIVITY_EVENTS = ['pointerdown', 'pointermove', 'keydown', 'scroll', 'touchstart']
// sessionStorage, so a reload or a discarded tab does not restart the idle period
const LAST_ACTIVITY_KEY = 'eftiLastActivity'

export async function logout() {
  const token = getToken()
  // dropped before the request, so a slow answer cannot wipe a token from a newer login
  clearToken()
  sessionStorage.removeItem(LAST_ACTIVITY_KEY)
  await api.post('/auth/logout', undefined, token ? {Authorization: 'Bearer ' + token} : undefined).catch(() => {})
  if (!getToken()) window.location.href = '/'
}

export function markActivity() {
  sessionStorage.setItem(LAST_ACTIVITY_KEY, String(Date.now()))
}

/** Client-side only: the server does not track inactivity, a copied token stays valid until it expires.
 * Logs out after IDLE_TIMEOUT_MS without user activity in this tab. Returns a stop function. */
export function startIdleLogout(): () => void {
  let done = false
  const expired = () => {
    const last = Number(sessionStorage.getItem(LAST_ACTIVITY_KEY))
    return !!getToken() && !!last && Date.now() - last >= IDLE_TIMEOUT_MS
  }
  const check = () => {
    if (done || !expired()) return
    done = true
    logout()
  }
  const onActivity = () => {
    // after sleep the first event must not revive an expired session
    if (expired()) return check()
    // pointermove and scroll fire continuously
    if (Date.now() - Number(sessionStorage.getItem(LAST_ACTIVITY_KEY)) >= 5000) markActivity()
  }
  if (!sessionStorage.getItem(LAST_ACTIVITY_KEY)) markActivity()
  check()
  ACTIVITY_EVENTS.forEach(e => window.addEventListener(e, onActivity, true))
  const timer = setInterval(check, CHECK_EVERY_MS)
  return () => {
    clearInterval(timer)
    ACTIVITY_EVENTS.forEach(e => window.removeEventListener(e, onActivity, true))
  }
}
