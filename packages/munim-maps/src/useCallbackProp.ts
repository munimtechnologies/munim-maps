import { useRef } from 'react'
import { callback } from 'react-native-nitro-modules'

type Wrapped<A extends unknown[]> = ReturnType<
  typeof callback<(...args: A) => void>
>

/**
 * A callback prop for a Nitro view. It is `undefined` until the prop is
 * first given, then the same wrapper for the life of the view, calling the
 * latest function (nothing while the prop is `undefined`).
 *
 * Fabric throws in `cloneNodeWithNewProps` when a function prop changes to
 * `undefined` (`onUserLocationChange={cond ? fn : undefined}`), and a new
 * inline function on every render would send the prop to the view each
 * time.
 */
export function useCallbackProp<A extends unknown[]>(
  fn: ((...args: A) => void) | undefined
): Wrapped<A> | undefined {
  const latest = useRef(fn)
  latest.current = fn
  const wrapper = useRef<Wrapped<A> | undefined>(undefined)
  if (fn && !wrapper.current) {
    wrapper.current = callback((...args: A) => latest.current?.(...args))
  }
  return wrapper.current
}

/** Stays true once `value` has been true. */
export function useSticky(value: boolean): boolean {
  const seen = useRef(value)
  if (value) seen.current = true
  return seen.current
}
