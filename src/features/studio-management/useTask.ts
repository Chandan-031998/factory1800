import { useState } from 'react'

export function useTask() {
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState<unknown>()
  async function run<T>(task: () => Promise<T>) {
    setError(undefined)
    setBusy(true)
    try { return await task() } catch (reason) { setError(reason) } finally { setBusy(false) }
  }
  return { busy, error, run }
}
