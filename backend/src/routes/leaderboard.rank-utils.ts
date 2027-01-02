export type LeaderboardSortType = 'xp' | 'wins' | 'streak' | 'elo'

export type LeaderboardStatRow = {
  id: string
  xp: number
  wins: number
  longest_streak: number
  elo_rating: number
  online_games: number
  games_played: number
}

export function normalizeLeaderboardSortType(type: string | null | undefined): LeaderboardSortType {
  if (type === 'wins' || type === 'streak' || type === 'elo') {
    return type
  }
  return 'xp'
}

export function getLeaderboardSortValue(
  row: LeaderboardStatRow,
  type: LeaderboardSortType,
): number {
  if (type === 'wins') return row.wins
  if (type === 'streak') return row.longest_streak
  if (type === 'elo') return row.elo_rating
  return row.xp
}

export function isLeaderboardEligible(row: Pick<LeaderboardStatRow, 'id' | 'games_played' | 'online_games'>, type: LeaderboardSortType): boolean {
  return !row.id.startsWith('guest_') && (type === 'elo' ? row.online_games : row.games_played) >= 1
}

export function computeLeaderboardListRanks(
  rows: LeaderboardStatRow[],
  type: LeaderboardSortType,
): Map<string, number> {
  const eligible = rows
    .filter(row => isLeaderboardEligible(row, type))
    .slice()
    .sort((a, b) => {
      const diff = getLeaderboardSortValue(b, type) - getLeaderboardSortValue(a, type)
      if (diff !== 0) return diff
      if(b.xp!==a.xp)return b.xp-a.xp
      return a.id.localeCompare(b.id)
    })

  const ranks = new Map<string, number>()
  let previousValue: number | null = null
  let previousXP: number | null = null
  let previousRank = 0

  for (let i = 0; i < eligible.length; i++) {
    const row = eligible[i]
    const value = getLeaderboardSortValue(row, type)
    const rank = previousValue !== null && value === previousValue && row.xp === previousXP ? previousRank : i + 1
    ranks.set(row.id, rank)
    previousXP = row.xp
    previousValue = value
    previousRank = rank
  }

  return ranks
}

export function computeLeaderboardUserRank(
  rows: LeaderboardStatRow[],
  userId: string,
  type: LeaderboardSortType,
): number {
  const me = rows.find((row) => row.id === userId)
  if (!me || !isLeaderboardEligible(me, type)) {
    return 0
  }

  const myValue = getLeaderboardSortValue(me, type)
  const betterCount = rows.filter(
    (row) => isLeaderboardEligible(row, type) && (getLeaderboardSortValue(row, type) > myValue || (getLeaderboardSortValue(row,type) === myValue && row.xp > me.xp)),
  ).length

  return betterCount + 1
}
