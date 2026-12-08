import {afterEach, beforeEach, describe, expect, it, vi} from 'vitest'
import api, {getToken, setToken} from './api'
import {IDLE_TIMEOUT_MS, logout, startIdleLogout} from './idleLogout'

describe('idle logout', () => {
  let stop: () => void

  beforeEach(() => {
    vi.useFakeTimers()
    sessionStorage.clear()
    setToken('jwt')
    vi.spyOn(api, 'post').mockResolvedValue({})
  })

  afterEach(() => {
    stop()
    vi.useRealTimers()
    vi.restoreAllMocks()
  })

  it('logs out after the idle period', async () => {
    stop = startIdleLogout()
    await vi.advanceTimersByTimeAsync(IDLE_TIMEOUT_MS + 15_000)
    expect(api.post).toHaveBeenCalledTimes(1)
    expect(api.post).toHaveBeenCalledWith('/auth/logout', undefined, {Authorization: 'Bearer jwt'})
    expect(getToken()).to.equal(null)
  })

  it('activity restarts the idle period', async () => {
    stop = startIdleLogout()
    await vi.advanceTimersByTimeAsync(IDLE_TIMEOUT_MS - 60_000)
    window.dispatchEvent(new Event('keydown'))
    await vi.advanceTimersByTimeAsync(IDLE_TIMEOUT_MS - 60_000)
    expect(api.post).not.toHaveBeenCalled()
  })

  it('an expired session is logged out at once after a reload', async () => {
    sessionStorage.setItem('eftiLastActivity', String(Date.now() - IDLE_TIMEOUT_MS))
    stop = startIdleLogout()
    expect(api.post).toHaveBeenCalledTimes(1)
  })

  it('the first event after sleep does not revive an expired session', () => {
    stop = startIdleLogout()
    vi.setSystemTime(Date.now() + IDLE_TIMEOUT_MS) // the clock moves, the check timer has not fired yet
    window.dispatchEvent(new Event('pointerdown'))
    expect(api.post).toHaveBeenCalledTimes(1)
  })

  it('a slow logout answer does not wipe a newer login', async () => {
    let answer = (_: unknown) => {}
    vi.spyOn(api, 'post').mockReturnValue(new Promise(resolve => answer = resolve))
    stop = startIdleLogout()
    const done = logout()
    setToken('new')
    answer({})
    await done
    expect(getToken()).to.equal('new')
  })
})
