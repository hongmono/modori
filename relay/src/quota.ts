// What the relay keeps about one phone: today's counts and, after a revocation,
// which generation of handles is still good. No token, address or time of day.
import { LIFE_DAYS } from "./handle.ts";

/** Per phone and UTC day. Quiet signals have their own count so they cannot use up messages. */
export const LIMITS = { loud: 500, quiet: 200 };
export type Volume = keyof typeof LIMITS;
export type State = { day: number; loud: number; quiet: number; generation: number; revoked: number };
export type Verdict = "ok" | "gone" | "limit";

export const fresh: State = { day: 0, loud: 0, quiet: 0, generation: 0, revoked: 0 };

/**
 * Only the relay seals handles, and it seals the generation it knows. So a handle from a later
 * generation proves a revocation that this record has not heard of: the other server took it.
 */

/** The state to store, or the same object when nothing changed and nothing needs writing. */
export function spend(state: State, generation: number, volume: Volume, day: number): [Verdict, State] {
  if (generation < state.generation) return ["gone", state];
  const known = generation === state.generation ? state : { ...state, generation, revoked: day };
  const now = known.day === day ? known : { ...known, day, loud: 0, quiet: 0 };
  if (now[volume] >= LIMITS[volume]) return ["limit", state];
  return ["ok", { ...now, [volume]: now[volume] + 1 }];
}

/** Every handle issued so far stops working, not only the one presented. */
export function revoke(state: State, generation: number, day: number): State {
  if (generation < state.generation) return state;
  return { ...state, generation: generation + 1, revoked: day };
}

/** After the day ends: what must stay, and until which day. Null means delete everything. */
export function tidy(state: State, day: number): { state: State; until: number } | null {
  const until = state.revoked + LIFE_DAYS + 1;
  if (state.generation === 0 || day > until) return null;
  return { state: { ...state, day: 0, loud: 0, quiet: 0 }, until };
}
