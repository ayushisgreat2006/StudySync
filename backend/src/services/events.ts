/**
 * Tiny in-process event log. Never store tokens, passwords or ciphertext.
 * Only the last N entries are kept, so a Render restart loses nothing important.
 */
export interface EventEntry {
  type: string;
  userId?: string;
  at: number;
}

const MAX = 200;
const ring: EventEntry[] = [];

export function logEvent(entry: EventEntry): void {
  ring.push(entry);
  if (ring.length > MAX) ring.shift();
}

export function recentEvents(limit = 50): EventEntry[] {
  return ring.slice(-limit);
}
