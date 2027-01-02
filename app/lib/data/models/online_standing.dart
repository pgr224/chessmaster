import 'package:dio/dio.dart';

/// Global Elo combines the two modes that award rating on the server.
class OnlineStanding {
  final String id;
  final String username;
  final int rank;
  final int elo;
  final int xp;
  final int? games;
  final int? wins;
  final int totalWins;
  final int totalLosses;
  final int totalDraws;
  final int bestStreak;
  final bool hunter;
  final int? dailyProgress;
  final List<String> form;

  OnlineStanding.fromJson(Map<String, dynamic> data)
      : id = data['id']?.toString() ?? '',
        username = data['username']?.toString() ?? 'Player',
        rank = _number(data['rank']) ?? 0,
        elo = _number(data['elo_rating']) ?? 0,
        xp = _number(data['xp']) ?? 0,
        games = _number(data['online_games']),
        wins = _number(data['online_wins']),
        totalWins = _number(data['wins']) ?? 0,
        totalLosses = _number(data['losses']) ?? 0,
        totalDraws = _number(data['draws']) ?? 0,
        bestStreak = _number(data['longest_streak']) ?? 0,
        hunter = data['is_bounty_hunter'] == true,
        dailyProgress = _number(data['daily_progress'])?.clamp(0, 3),
        form = (data['recent_form'] is List
                ? data['recent_form'] as List
                : const [])
            .whereType<String>()
            .where(const {'W', 'D', 'L'}.contains)
            .take(5)
            .toList();

  static int? _number(Object? raw) =>
      raw is num ? raw.toInt() : int.tryParse(raw.toString());

  static Future<OnlineStanding> fetch(Dio dio, String id) async {
    final response = await dio.get<Map<String, dynamic>>(
      '/api/leaderboard/rank/${Uri.encodeComponent(id)}',
      queryParameters: {'type': 'elo'},
    );
    final data = response.data;
    if (data == null || data['rank'] == null || response.statusCode != 200) {
      throw const FormatException('Rank unavailable');
    }
    return OnlineStanding.fromJson(data);
  }
}
