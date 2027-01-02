export interface QueuedPlayer {
  id: string;
  username: string;
  rating: number;
  timeControl: string;
  joinedAt: number;
  socket: WebSocket;
}

// Both the immediate search and alarm must use the same widening policy.
function waitForGap(gap: number): number {
  if (gap <= 50) return 0
  if (gap <= 100) return 5000
  if (gap <= 200) return 10000
  return Infinity
}

export class Matchmaker {
  private queue: QueuedPlayer[] = [];

  public add(player: QueuedPlayer): void {
    // Basic deduplication
    this.queue = this.queue.filter(p => p.id !== player.id);
    this.queue.push(player);
  }

  public findMatches(now = Date.now()): Array<[QueuedPlayer, QueuedPlayer]> {
    const matches: Array<[QueuedPlayer, QueuedPlayer]> = [];

    // Sort by join time
    this.queue.sort((a, b) => a.joinedAt - b.joinedAt);

    const used = new Set<string>();

    for (let i = 0; i < this.queue.length; i++) {
      const p1 = this.queue[i];
      if (used.has(p1.id)) continue;

      for (let j = i + 1; j < this.queue.length; j++) {
        const p2 = this.queue[j];
        if (used.has(p2.id)) continue;

        const ratingDiff = Math.abs(p1.rating - p2.rating);
        const sameTimeControl = p1.timeControl === p2.timeControl;
        if (sameTimeControl && now - p1.joinedAt >= waitForGap(ratingDiff)) {
          matches.push([p1, p2]);
          used.add(p1.id);
          used.add(p2.id);
          break;
        }
      }
    }

    // Update queue to remove matched players
    this.queue = this.queue.filter(p => !used.has(p.id));

    return matches;
  }

  // Only wake the lobby if a waiting pair can become eligible.
  public nextCheck(): number | null {
    let next = Infinity
    for (let i = 0; i < this.queue.length; i++) {
      const first = this.queue[i]
      for (let j = i + 1; j < this.queue.length; j++) {
        const second = this.queue[j]
        if (first.timeControl !== second.timeControl) continue
        const gap = Math.abs(first.rating - second.rating)
        next = Math.min(next, first.joinedAt + waitForGap(gap))
      }
    }
    return Number.isFinite(next) ? next : null
  }
}
