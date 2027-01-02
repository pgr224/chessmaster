import { Hono } from 'hono'
import type { Env } from '../index'
import type { AppVariables } from '../auth_utils'
import { authMiddleware } from '../middleware/auth'
import { normalizeLeaderboardSortType, type LeaderboardSortType } from './leaderboard.rank-utils'

const leaderboard = new Hono<{ Bindings: Env; Variables: AppVariables }>()
leaderboard.use('/rank/*', authMiddleware)

// Both endpoints rank the entire eligible population before filtering or
// limiting. The id stabilizes pagination only, so equal Elo and XP share rank.
function standings(type: LeaderboardSortType) {
  const column = { elo: 'elo_rating', wins: 'wins', streak: 'longest_streak', xp: 'xp' }[type]
  const games = type === 'elo' ? 'online_games' : 'games_played'
  return `
    WITH players AS (
      SELECT u.id, u.username, u.avatar_url, u.xp, u.is_online,
             COALESCE(s.wins,0) AS wins, COALESCE(s.losses,0) AS losses,
             COALESCE(s.draws,0) AS draws, COALESCE(s.games_played,0) AS games_played,
             COALESCE(s.longest_streak,0) AS longest_streak, COALESCE(s.elo_rating,0) AS elo_rating,
             COALESCE(s.multiplayer_games,0) + COALESCE(s.tournament_games,0) AS online_games,
             COALESCE(s.multiplayer_wins,0) + COALESCE(s.tournament_wins,0) AS online_wins,
             COALESCE(ROUND(s.wins * 100.0 / NULLIF(s.games_played,0),1),0) AS win_rate
      FROM users u LEFT JOIN user_stats s ON u.id = s.user_id
      WHERE u.id NOT GLOB 'guest_*'
    ), ranked AS (
      SELECT *, RANK() OVER (ORDER BY ${column} DESC, xp DESC) AS rank
      FROM players WHERE ${games} > 0
    )`
}

leaderboard.get('/', async (c) => {
  const requested = Number(c.req.query('limit') ?? 50)
  const limit = Number.isInteger(requested) ? Math.min(100, Math.max(1, requested)) : 50
  const type = normalizeLeaderboardSortType(c.req.query('type'))
  try {
    const rows = await c.env.DB.prepare(`${standings(type)}
      SELECT * FROM ranked ORDER BY rank, id LIMIT ?`).bind(limit).all()
    const hunters = new Set<string>()
    try {
      const awards = await c.env.DB.prepare(
        "SELECT DISTINCT user_id FROM bounty_awards WHERE datetime(expires_at)>datetime('now')"
      ).all<{user_id: string}>()
      for (const award of awards.results) hunters.add(award.user_id)
    } catch (error) {
      console.warn('Bounty badges unavailable', error)
    }
    return c.json({ leaderboard: rows.results.map(row => ({
      ...row, is_bounty_hunter: hunters.has(row.id as string),
    })) })
  } catch (error) {
    console.error('Leaderboard unavailable', error)
    return c.json({ error: 'Leaderboard unavailable' }, 503)
  }
})

leaderboard.get('/rank/:userId', async (c) => {
  const userId = c.req.param('userId')
  const type = normalizeLeaderboardSortType(c.req.query('type'))
  try {
    const me = await c.env.DB.prepare(`${standings(type)}
      SELECT p.*, COALESCE(r.rank,0) AS rank
      FROM players p LEFT JOIN ranked r ON r.id=p.id WHERE p.id=?`).bind(userId).first()
    const stats = me ?? { id: userId, rank: 0, xp: 0, wins: 0, losses: 0, games_played: 0,
      online_games: 0, online_wins: 0, elo_rating: 0, win_rate: 0 }
    if (type !== 'elo' || c.get('user').sub !== userId) return c.json(stats)

    // Only the signed-in player sees their recent form and daily goal.
    try {
      const recent = await c.env.DB.prepare(`
        SELECT CASE WHEN result='draw' THEN 'D'
                    WHEN (result='white' AND white_user_id=?) OR (result='black' AND black_user_id=?) THEN 'W'
                    ELSE 'L' END AS outcome, date(completed_at)=date('now') AS today
        FROM games
        WHERE (white_user_id=? OR black_user_id=?) AND mode IN ('multiplayer','tournament')
          AND status='completed' AND result IS NOT NULL AND rated=1
        ORDER BY completed_at DESC, id DESC LIMIT 5
      `).bind(userId,userId,userId,userId).all<{outcome:string; today:number}>()
      return c.json({ ...stats, recent_form: recent.results.map(row => row.outcome),
        daily_progress: Math.min(3, recent.results.filter(row => row.today).length) })
    } catch (error) {
      console.warn('Recent results unavailable', error)
      return c.json(stats)
    }
  } catch (error) {
    console.error('Rank unavailable', error)
    return c.json({ error: 'Rank unavailable' }, 503)
  }
})

export { leaderboard as leaderboardRoutes }
