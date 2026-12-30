import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/router/app_router.dart';
import '../../core/theme/app_theme.dart';
import '../models/achievement_model.dart';
import '../repositories/auth_repository.dart';

class AchievementService {
  final SharedPreferences _prefs;
  final AuthRepository? _authRepository;
  List<Achievement> _achievements = [];
  bool _serverSyncAvailable = true;

  AchievementService(this._prefs, [this._authRepository]) {
    _loadAchievements();
  }

  List<Achievement> get achievements => _achievements;

  void _loadAchievements() {
    final savedData = _prefs.getString('achievements');
    if (savedData != null) {
      try {
        final List<dynamic> saved = jsonDecode(savedData) as List<dynamic>;
        final savedMap = <String, Map<String, dynamic>>{};
        for (final item in saved) {
          if (item is Map<String, dynamic>) {
            savedMap[item['id'] as String] = item;
          }
        }
        _achievements = allAchievements.map((template) {
          final saved = savedMap[template.id];
          if (saved != null) {
            return Achievement.fromSavedJson(saved, template);
          }
          return template;
        }).toList();
      } catch (_) {
        _achievements = List.from(allAchievements);
      }
    } else {
      _achievements = List.from(allAchievements);
    }
  }

  Future<void> _saveAchievements() async {
    final list = _achievements.map((a) => a.toJson()).toList();
    await _prefs.setString('achievements', jsonEncode(list));
  }

  int unlockAchievement(String id, {bool syncToServer = true}) {
    if (_prefs.getBool(AuthRepository.guestSessionKey) == true) return 0;
    final index = _achievements.indexWhere((a) => a.id == id);
    if (index != -1 && !_achievements[index].isUnlocked) {
      final achievement = _achievements[index];
      _achievements[index] = achievement.copyWith(
        isUnlocked: true,
        unlockedAt: DateTime.now(),
        currentProgress: achievement.requiredCount ?? 0,
      );
      _saveAchievements();
      _showUnlockNotification(_achievements[index]);

      if (syncToServer) {
        _syncUnlockWithServer(_achievements[index]);
      }
      return achievement.points;
    }
    return 0;
  }

  Future<void> _syncUnlockWithServer(Achievement achievement) async {
    if (_prefs.getBool(AuthRepository.guestSessionKey) == true ||
        _authRepository == null ||
        !_serverSyncAvailable) return;

    try {
      final userData = _prefs.getString('user_data');
      if (userData == null) return;

      final userMap = jsonDecode(userData);
      if (userMap is! Map<String, dynamic>) return;
      final userId = userMap['id'] as String?;
      if (userId == null || userId.isEmpty) return;

      final synced = await _authRepository.unlockAchievement(
        userId: userId,
        achievementId: achievement.id,
        points: achievement.points,
      );
      if (!synced) {
        _serverSyncAvailable = false;
      }
    } catch (e) {
      debugPrint('Error syncing achievement to server: $e');
    }
  }

  /// Reconciles local achievements with those stored on the server.
  /// Called after successful login/profile fetch.
  void syncAchievements(List<String> serverAchievementIds) {
    _serverSyncAvailable = true;
    bool changed = false;
    for (final id in serverAchievementIds) {
      final index = _achievements.indexWhere((a) => a.id == id);
      if (index != -1 && !_achievements[index].isUnlocked) {
        _achievements[index] = _achievements[index].copyWith(
          isUnlocked: true,
          unlockedAt: DateTime.now(),
          currentProgress: _achievements[index].requiredCount ?? 0,
        );
        changed = true;
      }
    }

    if (changed) {
      _saveAchievements();
    }
  }

  int updateProgress(String id, int currentProgress,
      {bool syncToServer = true}) {
    final index = _achievements.indexWhere((a) => a.id == id);
    if (index != -1 && !_achievements[index].isUnlocked) {
      if (currentProgress > _achievements[index].currentProgress) {
        final requiredCount = _achievements[index].requiredCount ?? 1;
        if (currentProgress >= requiredCount) {
          return unlockAchievement(id, syncToServer: syncToServer);
        } else {
          _achievements[index] = _achievements[index].copyWith(
            currentProgress: currentProgress,
          );
          _saveAchievements();
        }
      }
    }
    return 0;
  }

  void _showUnlockNotification(Achievement achievement) {
    final context = AppRouter.rootNavigatorKey.currentContext;
    if (context != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          elevation: 8,
          behavior: SnackBarBehavior.floating,
          backgroundColor: AppTheme.navyCard,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(
              color: AppTheme.goldPrimary.withValues(alpha: 0.5),
              width: 2,
            ),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          margin: const EdgeInsets.only(top: 50, left: 16, right: 16),
          duration: const Duration(seconds: 4),
          content: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: AppTheme.goldPrimary.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Center(
                  child: Text(achievement.icon,
                      style: const TextStyle(fontSize: 24)),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Achievement Unlocked!',
                      style: GoogleFonts.fredoka(
                        color: AppTheme.goldPrimary,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 0.5,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      achievement.title,
                      style: GoogleFonts.fredoka(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: AppTheme.goldPrimary.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '+${achievement.points} XP',
                  style: GoogleFonts.fredoka(
                    color: AppTheme.goldPrimary,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
  }

  /// Increments the local counter stored under [key] and feeds the running
  /// total into [achievementId]'s progress. Returns the points earned.
  int recordLocalCounter(String key, String achievementId,
      {bool syncToServer = true}) {
    final count = (_prefs.getInt(key) ?? 0) + 1;
    _prefs.setInt(key, count);
    return updateProgress(achievementId, count, syncToServer: syncToServer);
  }

  /// Counts one multiplayer game toward Daily Warrior, resetting the counter
  /// when the calendar day changes. Returns the points earned.
  int recordMultiplayerGameToday({bool syncToServer = true}) {
    final today = DateTime.now().toIso8601String().split('T')[0];
    final count = _prefs.getString('last_mp_date') == today
        ? (_prefs.getInt('daily_mp_count') ?? 0) + 1
        : 1;
    _prefs.setString('last_mp_date', today);
    _prefs.setInt('daily_mp_count', count);
    return updateProgress('daily_warrior', count, syncToServer: syncToServer);
  }

  int evaluateSpecialActions(String action, {bool syncToServer = true}) {
    int points = 0;
    if (action == 'undo') {
      points += unlockAchievement('first_undo', syncToServer: syncToServer);
    }
    if (action == 'tutorial') {
      points +=
          unlockAchievement('complete_tutorial', syncToServer: syncToServer);
    }
    if (action == 'donate_xp') {
      points += unlockAchievement('donate_xp', syncToServer: syncToServer);
    }
    if (action == 'chat') {
      int chatCount = _prefs.getInt('chat_messages_sent') ?? 0;
      chatCount++;
      _prefs.setInt('chat_messages_sent', chatCount);
      points +=
          updateProgress('gg_champion', chatCount, syncToServer: syncToServer);
      points += unlockAchievement('chat_game', syncToServer: syncToServer);
    }
    if (action == 'puzzle_rush') {
      points +=
          unlockAchievement('puzzle_rush_survive', syncToServer: syncToServer);
    }
    return points;
  }
}
