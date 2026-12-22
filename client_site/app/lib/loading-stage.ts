import { useEffect, useState } from 'react'

export type Stage = 'quiet' | 'skeleton' | 'slow'

const SKELETON_AFTER_MS = 1000
const SLOW_AFTER_MS = 6000

export function stageAt(elapsedMs: number): Stage {
  if (elapsedMs < SKELETON_AFTER_MS) return 'quiet'
  if (elapsedMs < SLOW_AFTER_MS) return 'skeleton'
  return 'slow'
}

// The stage is kept with the restart key it belongs to, so a restart shows 'quiet' on the very first render.
export function useLoadingStage(active: boolean, restartKey: unknown): Stage {
  const [run, setRun] = useState<{ key: unknown; stage: Stage }>({
    key: restartKey,
    stage: 'quiet',
  })

  useEffect(() => {
    if (!active) return
    setRun({ key: restartKey, stage: 'quiet' })
    const skeleton = setTimeout(
      () => setRun({ key: restartKey, stage: 'skeleton' }),
      SKELETON_AFTER_MS,
    )
    const slow = setTimeout(() => setRun({ key: restartKey, stage: 'slow' }), SLOW_AFTER_MS)
    return () => {
      clearTimeout(skeleton)
      clearTimeout(slow)
    }
  }, [active, restartKey])

  return active && run.key === restartKey ? run.stage : 'quiet'
}
