import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/extensions.dart';
import '../../../core/router/app_router.dart';
import '../../../data/models/game_config.dart';
import '../../../data/services/elo_service.dart';
import '../../blocs/settings/settings_bloc.dart';
import '../../blocs/theme/theme_bloc.dart';
import '../../../domain/engine/chess_engine.dart';
import '../../widgets/chess_piece_widget.dart';

class GameSetupScreen extends StatefulWidget {
  final GameMode initialMode;

  const GameSetupScreen({
    super.key,
    this.initialMode = GameMode.singlePlayer,
  });

  @override
  State<GameSetupScreen> createState() => _GameSetupScreenState();
}

class _GameSetupScreenState extends State<GameSetupScreen> {
  final TextEditingController _opponentNameController = TextEditingController();
  AIDifficulty _difficulty = AIDifficulty.intermediate;
  String _playerColor = 'white';
  String _customStartColor = 'white';
  Color _whitePieceColor = Colors.white;
  Color _blackPieceColor = Colors.black;
  String _boardTheme = 'classic';
  String _pieceStyle = '3d';
  String _pieceShape = 'classic';
  int? _timeControl;
  int _incrementSeconds = 0;
  bool _loadedThemePrefs = false;

  bool get _isTwoPlayer => widget.initialMode == GameMode.twoPlayer;

  @override
  void dispose() {
    _opponentNameController.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loadedThemePrefs) return;
    final themeState = context.read<ThemeBloc>().state;
    final settingsState = context.read<SettingsBloc>().state;
    _boardTheme = themeState.boardTheme;
    _pieceStyle = themeState.pieceStyle;
    _pieceShape = themeState.pieceShape;
    final lastDiffStr = settingsState.aiLastDifficulty;
    _difficulty = lastDiffStr == 'basic'
        ? AIDifficulty.basic
        : lastDiffStr == 'intermediate'
            ? AIDifficulty.intermediate
            : lastDiffStr == 'advanced'
                ? AIDifficulty.advanced
                : lastDiffStr == 'aiMode'
                    ? AIDifficulty.aiMode
                    : AIDifficulty.impossible;
    _loadedThemePrefs = true;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.midnight,
      body: Container(
        decoration: const BoxDecoration(gradient: AppTheme.backgroundGradient),
        child: SafeArea(
          child: CustomScrollView(
            slivers: [
              SliverAppBar(
                backgroundColor: Colors.transparent,
                elevation: 0,
                leading: IconButton(
                  icon: const Icon(Icons.arrow_back_rounded,
                      color: AppTheme.textPrimary, size: 28),
                  onPressed: () => context.pop(),
                ),
                title: Text(
                  _isTwoPlayer ? '👥 Two Player Setup' : '🤖 New Game vs AI',
                  style: GoogleFonts.fredoka(
                      color: AppTheme.textPrimary,
                      fontSize: 22,
                      fontWeight: FontWeight.w600),
                ),
                centerTitle: true,
              ),
              SliverPadding(
                padding: const EdgeInsets.all(20),
                sliver: SliverList(
                  delegate: SliverChildListDelegate([
                    if (_isTwoPlayer) ...[
                      // ── OPPONENT NAME ──
                      _sectionCard(
                        title: '👤 Opponent Name',
                        child: _buildOpponentNameInput(),
                      ).animate().fadeIn(delay: 100.ms).slideY(begin: 0.1),

                      const SizedBox(height: 18),

                      // ── TIME CONTROL ──
                      _sectionCard(
                        title: '⏱️ Time Mode',
                        child: _buildTimeControlSelector(),
                      ).animate().fadeIn(delay: 160.ms).slideY(begin: 0.1),

                      const SizedBox(height: 18),
                    ] else ...[
                      // ── DIFFICULTY ──
                      _sectionCard(
                        title: '🧠 Difficulty',
                        child: _buildDifficultySelector(),
                      ).animate().fadeIn(delay: 100.ms).slideY(begin: 0.1),

                      const SizedBox(height: 18),

                      // ── COLOR ──
                      _sectionCard(
                        title: '♟️ Play As',
                        child: _buildColorSelector(),
                      ).animate().fadeIn(delay: 200.ms).slideY(begin: 0.1),

                      const SizedBox(height: 18),
                    ],

                    // ── BOARD THEME ──
                    _sectionCard(
                      title: '🎨 Board Theme',
                      child: _buildThemeSelector(),
                    ).animate().fadeIn(delay: 300.ms).slideY(begin: 0.1),

                    const SizedBox(height: 18),

                    // ── PIECES STYLE ──
                    _sectionCard(
                      title: '♟️ Pieces Style',
                      child: _buildPieceStyleSelector(),
                    ).animate().fadeIn(delay: 350.ms).slideY(begin: 0.1),

                    const SizedBox(height: 18),

                    // ── PIECES SHAPE ──
                    _sectionCard(
                      title: '🧩 Pieces Shape & Preview',
                      child: _buildPieceShapeAndPreview(),
                    ).animate().fadeIn(delay: 400.ms).slideY(begin: 0.1),

                    const SizedBox(height: 18),

                    const SizedBox(height: 36),

                    // ── BIG START BUTTON ──
                    SizedBox(
                      width: double.infinity,
                      height: 64,
                      child: ElevatedButton.icon(
                        onPressed: _startGame,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.accentCyan,
                          foregroundColor: AppTheme.midnight,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(22)),
                          elevation: 10,
                          shadowColor:
                              AppTheme.accentCyan.withValues(alpha: 0.5),
                        ),
                        icon: const Icon(Icons.play_arrow_rounded, size: 34),
                        label: Text(
                          'Start Game! 🚀',
                          style: GoogleFonts.fredoka(
                              fontSize: 22, fontWeight: FontWeight.w700),
                        ),
                      ),
                    )
                        .animate()
                        .fadeIn(delay: 500.ms)
                        .scale(begin: const Offset(0.9, 0.9)),
                  ]),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sectionCard({required String title, required Widget child}) {
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        gradient: AppTheme.cardGradient,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
        boxShadow: AppTheme.cardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title,
              style: GoogleFonts.fredoka(
                color: AppTheme.textPrimary,
                fontSize: 20,
                fontWeight: FontWeight.w600,
              )),
          const SizedBox(height: 18),
          child,
        ],
      ),
    );
  }

  Widget _buildDifficultySelector() {
    final settings = context.watch<SettingsBloc>().state;
    final level = switch (_difficulty) {
      AIDifficulty.basic => settings.aiEasyLevel,
      AIDifficulty.intermediate => settings.aiMediumLevel,
      AIDifficulty.advanced => settings.aiHardLevel,
      AIDifficulty.impossible => settings.aiImpossibleLevel,
      AIDifficulty.aiMode => settings.aiImpossibleLevel,
    };
    final info = _difficultyInfo(_difficulty);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppTheme.surface.withValues(alpha: 0.35),
            borderRadius: BorderRadius.circular(18),
            border:
                Border.all(color: AppTheme.goldPrimary.withValues(alpha: 0.2)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(info['emoji']!, style: const TextStyle(fontSize: 26)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(info['name']!,
                            style: GoogleFonts.fredoka(
                                color: AppTheme.textPrimary,
                                fontWeight: FontWeight.w700,
                                fontSize: 16)),
                        Text(info['desc']!,
                            style: GoogleFonts.baloo2(
                                color: AppTheme.textSecondary, fontSize: 13)),
                      ],
                    ),
                  ),
                  if (_difficulty != AIDifficulty.aiMode)
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: AppTheme.goldPrimary.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text('$level/100',
                          style: GoogleFonts.fredoka(
                              color: AppTheme.goldPrimary,
                              fontWeight: FontWeight.w700)),
                    ),
                ],
              ),
              if (_difficulty != AIDifficulty.aiMode) ...[
                const SizedBox(height: 10),
                SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    activeTrackColor: AppTheme.goldPrimary,
                    inactiveTrackColor: AppTheme.surface,
                    thumbColor: AppTheme.accentCyan,
                    overlayColor: AppTheme.accentCyan.withValues(alpha: 0.16),
                    trackHeight: 8,
                  ),
                  child: Slider(
                    min: _difficulty == AIDifficulty.basic
                        ? 0
                        : _difficulty == AIDifficulty.intermediate
                            ? 10
                            : _difficulty == AIDifficulty.advanced
                                ? 20
                                : 50,
                    max: _difficulty == AIDifficulty.basic
                        ? 10
                        : _difficulty == AIDifficulty.intermediate
                            ? 20
                            : _difficulty == AIDifficulty.advanced
                                ? 50
                                : 100,
                    divisions: _difficulty == AIDifficulty.basic
                        ? 10
                        : _difficulty == AIDifficulty.intermediate
                            ? 10
                            : _difficulty == AIDifficulty.advanced
                                ? 30
                                : 50,
                    value: level.toDouble().clamp(
                          _difficulty == AIDifficulty.basic
                              ? 0.0
                              : _difficulty == AIDifficulty.intermediate
                                  ? 10.0
                                  : _difficulty == AIDifficulty.advanced
                                      ? 20.0
                                      : 50.0,
                          _difficulty == AIDifficulty.basic
                              ? 10.0
                              : _difficulty == AIDifficulty.intermediate
                                  ? 20.0
                                  : _difficulty == AIDifficulty.advanced
                                      ? 50.0
                                      : 100.0,
                        ),
                    label: '$level',
                    onChanged: (value) {
                      final modeName = switch (_difficulty) {
                        AIDifficulty.basic => 'easy',
                        AIDifficulty.intermediate => 'medium',
                        AIDifficulty.advanced => 'hard',
                        _ => 'impossible',
                      };
                      context.read<SettingsBloc>().add(
                          SettingsAIModeLevelEvent(modeName, value.round()));
                    },
                  ),
                ),
              ],
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _difficultyChip('Easy', AIDifficulty.basic),
                  _difficultyChip('Balanced', AIDifficulty.intermediate),
                  _difficultyChip('Hard', AIDifficulty.advanced),
                  _difficultyChip('Impossible', AIDifficulty.impossible),
                  _difficultyChip('🧠 AI', AIDifficulty.aiMode),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _difficultyChip(String label, AIDifficulty difficulty) {
    final selected = _difficulty == difficulty;
    final settingsModeKey = switch (difficulty) {
      AIDifficulty.basic => 'basic',
      AIDifficulty.intermediate => 'intermediate',
      AIDifficulty.advanced => 'advanced',
      AIDifficulty.aiMode => 'aiMode',
      _ => 'impossible',
    };
    final elo = EloService.ratingForDifficulty(settingsModeKey);
    return ChoiceChip(
      selected: selected,
      onSelected: (_) {
        setState(() => _difficulty = difficulty);
        context
            .read<SettingsBloc>()
            .add(SettingsAILastDifficultyEvent(settingsModeKey));
      },
      label: Text('$label ($elo)', style: GoogleFonts.fredoka(fontSize: 12)),
      labelStyle:
          TextStyle(color: selected ? AppTheme.midnight : AppTheme.textPrimary),
      selectedColor: AppTheme.goldPrimary,
      backgroundColor: AppTheme.surface.withValues(alpha: 0.7),
    );
  }

  Widget _buildColorSelector() {
    return Column(
      children: [
        Row(
            children: ['white', 'custom', 'black'].map((color) {
          final isSelected = _playerColor == color;
          return Expanded(
            child: GestureDetector(
              onTap: () => setState(() => _playerColor = color),
              child: AnimatedContainer(
                duration: 250.ms,
                margin: const EdgeInsets.symmetric(horizontal: 5),
                height: 88,
                decoration: BoxDecoration(
                  color: isSelected
                      ? AppTheme.goldPrimary.withValues(alpha: 0.18)
                      : AppTheme.surface.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color:
                        isSelected ? AppTheme.goldPrimary : Colors.transparent,
                    width: 2,
                  ),
                ),
                child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(_colorEmoji(color),
                          style: const TextStyle(fontSize: 32)),
                      const SizedBox(height: 6),
                      Text(_colorName(color),
                          style: GoogleFonts.fredoka(
                            color: isSelected
                                ? AppTheme.goldPrimary
                                : AppTheme.textSecondary,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          )),
                    ]),
              ),
            ),
          );
        }).toList()),
        if (_playerColor == 'custom') ...[
          const SizedBox(height: 14),
          _buildCustomColorControls(),
        ],
      ],
    );
  }

  Widget _buildCustomColorControls() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.surface.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.goldPrimary.withValues(alpha: 0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Custom Piece Colors',
              style: GoogleFonts.fredoka(
                color: AppTheme.textPrimary,
                fontSize: 16,
                fontWeight: FontWeight.w600,
              )),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                  child: _colorPill(
                      'Start As',
                      _customStartColor == 'white'
                          ? AppTheme.boardThemes['classic']!.light
                          : AppTheme.boardThemes['classic']!.dark, () {
                setState(() {
                  _customStartColor =
                      _customStartColor == 'white' ? 'black' : 'white';
                });
              }, labelSuffix: _customStartColor.capitalize())),
              const SizedBox(width: 10),
              Expanded(
                  child: _colorPill('White Pieces', _whitePieceColor, () async {
                final picked = await _pickColor(context, _whitePieceColor);
                if (picked != null) setState(() => _whitePieceColor = picked);
              })),
              const SizedBox(width: 10),
              Expanded(
                  child: _colorPill('Black Pieces', _blackPieceColor, () async {
                final picked = await _pickColor(context, _blackPieceColor);
                if (picked != null) setState(() => _blackPieceColor = picked);
              })),
            ],
          ),
          const SizedBox(height: 8),
          Text('Tap a color chip to choose your custom palette.',
              style: GoogleFonts.baloo2(
                color: AppTheme.textMuted,
                fontSize: 12,
              )),
        ],
      ),
    );
  }

  Widget _colorPill(String label, Color color, VoidCallback onTap,
      {String? labelSuffix}) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 64,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.22),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: color.withValues(alpha: 0.9), width: 2),
        ),
        child: Center(
          child: Text(
            labelSuffix == null ? label : '$label\n$labelSuffix',
            textAlign: TextAlign.center,
            style: GoogleFonts.fredoka(
              color: AppTheme.textPrimary,
              fontSize: 12,
              fontWeight: FontWeight.w600,
              height: 1.1,
            ),
          ),
        ),
      ),
    );
  }

  Future<Color?> _pickColor(BuildContext context, Color initial) async {
    const swatches = [
      Color(0xFFFFFFFF),
      Color(0xFF111111),
      Color(0xFFFFD93D),
      Color(0xFF6BCB77),
      Color(0xFF74B9FF),
      Color(0xFFFF6B9D),
      Color(0xFFFF8A5C),
      Color(0xFFA29BFE),
      Color(0xFFF5E6CA),
      Color(0xFF8B6B4A),
      Color(0xFF2ECC71),
      Color(0xFFE74C3C),
    ];
    Color selected = initial;

    return showDialog<Color>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.navyCard,
        title: Text('Pick Color',
            style: GoogleFonts.fredoka(color: AppTheme.textPrimary)),
        content: StatefulBuilder(
          builder: (context, setLocalState) {
            return SizedBox(
              width: 280,
              child: Wrap(
                spacing: 10,
                runSpacing: 10,
                children: swatches.map((c) {
                  final isSelected = c == selected;
                  return GestureDetector(
                    onTap: () => setLocalState(() => selected = c),
                    child: Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: c,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: isSelected
                              ? AppTheme.goldPrimary
                              : Colors.white24,
                          width: isSelected ? 3 : 1,
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            );
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('Cancel',
                style: GoogleFonts.fredoka(color: AppTheme.textMuted)),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, selected),
            child: Text('Apply',
                style: GoogleFonts.fredoka(color: AppTheme.midnight)),
          ),
        ],
      ),
    );
  }

  Widget _buildThemeSelector() {
    final themes = [
      'classic',
      'stellar',
      'green',
      'royal',
      'electric',
      'cherry',
      'sage',
      'amoled'
    ];

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
          children: themes.map((theme) {
        final isSelected = _boardTheme == theme;
        final themeData =
            AppTheme.boardThemes[theme] ?? AppTheme.boardThemes['classic']!;
        return GestureDetector(
          onTap: () {
            setState(() => _boardTheme = theme);
            context.read<ThemeBloc>().add(
                  ThemeChangeEvent(
                    boardTheme: _boardTheme,
                    pieceShape: _pieceShape,
                    pieceStyle: _pieceStyle,
                  ),
                );
          },
          child: AnimatedContainer(
            duration: 250.ms,
            margin: const EdgeInsets.only(right: 12),
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: isSelected
                  ? AppTheme.goldPrimary.withValues(alpha: 0.2)
                  : AppTheme.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: isSelected ? AppTheme.goldPrimary : Colors.transparent,
                width: 2,
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: [
                      Expanded(
                        child: Row(
                          children: [
                            Expanded(child: Container(color: themeData.light)),
                            Expanded(child: Container(color: themeData.dark)),
                          ],
                        ),
                      ),
                      Expanded(
                        child: Row(
                          children: [
                            Expanded(child: Container(color: themeData.dark)),
                            Expanded(child: Container(color: themeData.light)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(theme.capitalize(),
                    style: GoogleFonts.fredoka(
                      color: isSelected
                          ? AppTheme.goldPrimary
                          : AppTheme.textSecondary,
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                    )),
                const SizedBox(width: 8),
              ],
            ),
          ),
        );
      }).toList()),
    );
  }

  Widget _buildPieceStyleSelector() {
    final styles = [
      {'id': '3d', 'name': 'Classic 3D', 'icon': '♟️'},
      {'id': 'neon', 'name': 'Neon', 'icon': '✨'},
      {'id': 'metal', 'name': 'Metallic Gold', 'icon': '🪙'},
      {'id': 'flat', 'name': 'Minimal Flat', 'icon': '平'},
      {'id': 'glass', 'name': 'Glass / Crystal', 'icon': '💎'},
      {'id': 'wood', 'name': 'Classic Wood', 'icon': '🪵'},
      {'id': 'luxury', 'name': 'Luxury Gold & Black', 'icon': '👑'},
      {'id': 'royal', 'name': 'Royal', 'icon': '⚜️'},
    ];

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
          children: styles.map((s) {
        final id = s['id']!;
        final isSelected = _pieceStyle == id;
        return GestureDetector(
          onTap: () {
            setState(() => _pieceStyle = id);
            context.read<ThemeBloc>().add(
                  ThemeChangeEvent(
                    boardTheme: _boardTheme,
                    pieceShape: _pieceShape,
                    pieceStyle: _pieceStyle,
                  ),
                );
          },
          child: AnimatedContainer(
            duration: 250.ms,
            margin: const EdgeInsets.only(right: 12),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: isSelected
                  ? AppTheme.goldPrimary.withValues(alpha: 0.2)
                  : AppTheme.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: isSelected ? AppTheme.goldPrimary : Colors.transparent,
                width: 2,
              ),
            ),
            child: Row(
              children: [
                Text(s['icon']!, style: const TextStyle(fontSize: 18)),
                const SizedBox(width: 8),
                Text(s['name']!,
                    style: GoogleFonts.fredoka(
                      color: isSelected
                          ? AppTheme.goldPrimary
                          : AppTheme.textSecondary,
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                    )),
              ],
            ),
          ),
        );
      }).toList()),
    );
  }

  Widget _buildOpponentNameInput() {
    return TextField(
      controller: _opponentNameController,
      maxLength: 24,
      textInputAction: TextInputAction.done,
      style: GoogleFonts.fredoka(
        color: AppTheme.textPrimary,
        fontSize: 16,
        fontWeight: FontWeight.w600,
      ),
      decoration: InputDecoration(
        hintText: 'Enter opponent name (default: Black)',
        hintStyle: GoogleFonts.baloo2(
          color: AppTheme.textMuted,
          fontSize: 14,
        ),
        prefixIcon: const Icon(Icons.person_outline_rounded,
            color: AppTheme.accentCyan),
        filled: true,
        fillColor: AppTheme.surface.withValues(alpha: 0.5),
        counterStyle: GoogleFonts.baloo2(color: AppTheme.textMuted),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.1)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.1)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: AppTheme.accentCyan, width: 2),
        ),
      ),
    );
  }

  Widget _buildTimeControlSelector() {
    const options = <(String, int?, int)>[
      ('No Clock', null, 0),
      ('3+0', 180, 0),
      ('5+0', 300, 0),
      ('10+0', 600, 0),
      ('10+5', 600, 5),
      ('15+10', 900, 10),
      ('30+0', 1800, 0),
    ];

    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: options.map((opt) {
        final label = opt.$1;
        final seconds = opt.$2;
        final inc = opt.$3;
        final selected = _timeControl == seconds && _incrementSeconds == inc;
        return ChoiceChip(
          selected: selected,
          onSelected: (_) {
            setState(() {
              _timeControl = seconds;
              _incrementSeconds = inc;
            });
          },
          label: Text(
            label,
            style: GoogleFonts.fredoka(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: selected ? AppTheme.midnight : AppTheme.textPrimary,
            ),
          ),
          selectedColor: AppTheme.accentCyan,
          backgroundColor: AppTheme.surface.withValues(alpha: 0.7),
          side: BorderSide(
            color: selected
                ? AppTheme.accentCyan
                : Colors.white.withValues(alpha: 0.08),
          ),
        );
      }).toList(),
    );
  }

  void _startGame() {
    if (_isTwoPlayer) {
      final rawName = _opponentNameController.text.trim();
      final opponentName = rawName.isNotEmpty ? rawName : 'Black';
      context.go(
        '/game/play',
        extra: GameConfig(
          mode: GameMode.twoPlayer,
          playerColor: 'white',
          opponentName: opponentName,
          timeControl: _timeControl,
          incrementSeconds: _incrementSeconds,
          boardTheme: _boardTheme,
          pieceShape: _pieceShape,
          pieceStyle: _pieceStyle,
          hintsEnabled: true,
        ),
      );
      return;
    }

    final useCustomColors = _playerColor == 'custom';
    final resolvedColor = useCustomColors ? _customStartColor : _playerColor;

    final settingsState = context.read<SettingsBloc>().state;

    final finalLevel = switch (_difficulty) {
      AIDifficulty.basic => settingsState.aiEasyLevel,
      AIDifficulty.intermediate => settingsState.aiMediumLevel,
      AIDifficulty.advanced => settingsState.aiHardLevel,
      AIDifficulty.impossible => settingsState.aiImpossibleLevel,
      AIDifficulty.aiMode => settingsState.aiImpossibleLevel,
    };

    context.go('/game/play',
        extra: GameConfig(
          mode: GameMode.singlePlayer,
          difficulty: _difficulty,
          difficultyLevel: finalLevel,
          playerColor: resolvedColor,
          boardTheme: _boardTheme,
          pieceShape: _pieceShape,
          pieceStyle: _pieceStyle,
          whitePieceColor: useCustomColors ? _whitePieceColor : null,
          blackPieceColor: useCustomColors ? _blackPieceColor : null,
          hintsEnabled: true, // simplified configuration
        ));
  }

  AIDifficulty _difficultyFromLevel(num value) {
    final level = value.round();
    if (level <= 10) return AIDifficulty.basic;
    if (level <= 20) return AIDifficulty.intermediate;
    if (level <= 50) return AIDifficulty.advanced;
    return AIDifficulty.impossible;
  }

  Map<String, String> _difficultyInfo(AIDifficulty d) {
    final elo = EloService.ratingForDifficulty(switch (d) {
      AIDifficulty.basic => 'basic',
      AIDifficulty.intermediate => 'intermediate',
      AIDifficulty.advanced => 'advanced',
      AIDifficulty.aiMode => 'aiMode',
      AIDifficulty.impossible => 'impossible',
    });
    return switch (d) {
      AIDifficulty.basic => {
          'emoji': '🌱',
          'name': 'Easy ($elo)',
          'desc': 'Perfect for beginners!'
        },
      AIDifficulty.intermediate => {
          'emoji': '⚔️',
          'name': 'Medium ($elo)',
          'desc': 'A good challenge!'
        },
      AIDifficulty.advanced => {
          'emoji': '🔥',
          'name': 'Hard ($elo)',
          'desc': 'Serious play!'
        },
      AIDifficulty.impossible => {
          'emoji': '🤖',
          'name': 'Impossible ($elo)',
          'desc': 'Can you beat the machine?'
        },
      AIDifficulty.aiMode => {
          'emoji': '🧠',
          'name': 'AI Mode ($elo)',
          'desc': 'Adaptive neural network AI'
        },
    };
  }

  String _colorEmoji(String color) => switch (color) {
        'white' => '♔',
        'black' => '♚',
        _ => '🎨',
      };
  String _colorName(String color) => switch (color) {
        'white' => 'White',
        'black' => 'Black',
        _ => 'Custom',
      };

  String _cap(String s) =>
      s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';

  void _updateTheme() {
    context.read<ThemeBloc>().add(ThemeChangeEvent(
        boardTheme: _boardTheme,
        pieceShape: _pieceShape,
        pieceStyle: _pieceStyle));
  }

  Widget _buildPieceShapeAndPreview() {
    final isShuffled = _pieceShape == 'shuffled';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppTheme.surface.withValues(alpha: 0.3),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                      color: AppTheme.goldPrimary.withValues(alpha: 0.3)),
                ),
                child: Row(
                  children: [
                    _getPieceAvatar(_pieceShape),
                    const SizedBox(width: 12),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('CURRENT SHAPE',
                            style: GoogleFonts.fredoka(
                                color: AppTheme.textSecondary,
                                fontSize: 10,
                                fontWeight: FontWeight.bold)),
                        Text(_cap(_pieceShape.replaceAll('_', ' ')),
                            style: GoogleFonts.fredoka(
                                color: AppTheme.textPrimary,
                                fontSize: 16,
                                fontWeight: FontWeight.w600)),
                      ],
                    ),
                    const Spacer(),
                    if (!isShuffled) ...[
                      IconButton(
                        icon: const Icon(Icons.shuffle_rounded,
                            color: AppTheme.accentCyan, size: 20),
                        onPressed: () {
                          setState(() => _pieceShape = 'shuffled');
                          _updateTheme();
                        },
                        tooltip: 'Toggle Shuffle Mode',
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        _glassButton(
          icon: Icons.grid_view_rounded,
          label: 'Change Shapes (55+ Styles)',
          onTap: () => _showPieceSelector(context),
        ),
        const SizedBox(height: 16),
        _buildCurrentThemeKeyPiecesPreview(),
      ],
    );
  }

  Widget _buildCurrentThemeKeyPiecesPreview() {
    if (_pieceShape == 'shuffled') {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: AppTheme.surface.withValues(alpha: 0.3),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppTheme.accentCyan.withValues(alpha: 0.3)),
        ),
        child: Column(
          children: [
            const Icon(Icons.shuffle_rounded,
                color: AppTheme.accentCyan, size: 32),
            const SizedBox(height: 8),
            Text('SHUFFLE MODE',
                style: GoogleFonts.fredoka(
                    color: AppTheme.accentCyan,
                    fontSize: 14,
                    fontWeight: FontWeight.bold)),
            Text('A new random theme every game!',
                style: GoogleFonts.fredoka(
                    color: AppTheme.textSecondary, fontSize: 10)),
          ],
        ),
      );
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.surface.withValues(alpha: 0.3),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.goldPrimary.withValues(alpha: 0.3)),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Live Preview: ${_cap(_pieceShape)}',
                  style: GoogleFonts.fredoka(
                      color: AppTheme.textSecondary,
                      fontSize: 12,
                      fontWeight: FontWeight.w600)),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                    color: AppTheme.goldPrimary.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(8)),
                child: Text(_pieceStyle.toUpperCase(),
                    style: GoogleFonts.fredoka(
                        color: AppTheme.goldPrimary,
                        fontSize: 10,
                        fontWeight: FontWeight.bold)),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _piecePreview(_pieceShape, PieceType.king, 48),
              _piecePreview(_pieceShape, PieceType.queen, 48),
              _piecePreview(_pieceShape, PieceType.knight, 48),
              _piecePreview(_pieceShape, PieceType.rook, 48),
              _piecePreview(_pieceShape, PieceType.pawn, 48),
            ],
          ),
        ],
      ),
    );
  }

  Widget _piecePreview(String shape, PieceType type, double size) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(8),
      ),
      child: ChessPieceWidget(
        piece: ChessPiece(type: type, color: PieceColor.white),
        shape: shape,
        style: _pieceStyle,
        size: size * 0.8,
      ),
    );
  }

  Widget _getPieceAvatar(String id) {
    if (id == 'shuffled') {
      return Icon(Icons.shuffle,
          size: 16,
          color: _pieceShape == 'shuffled' ? AppTheme.midnight : Colors.white);
    }

    return Padding(
      padding: const EdgeInsets.all(2.0),
      child: ChessPieceWidget(
        piece: ChessPiece(type: PieceType.knight, color: PieceColor.white),
        shape: id,
        style: _pieceStyle,
        size: 18,
      ),
    );
  }

  Widget _glassButton(
      {required IconData icon,
      required String label,
      required VoidCallback onTap}) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.05),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: AppTheme.skyBlue, size: 20),
            const SizedBox(width: 10),
            Text(label,
                style: GoogleFonts.fredoka(
                    color: AppTheme.skyBlue,
                    fontSize: 13,
                    fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }

  Widget _glassAction(
      {required IconData icon,
      required double size,
      required VoidCallback onTap}) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.1), shape: BoxShape.circle),
        child: Icon(icon, color: AppTheme.textPrimary, size: size - 12),
      ),
    );
  }

  Widget _pychessPreview(String shape) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          _piecePreview(shape, PieceType.king, 38),
          _piecePreview(shape, PieceType.knight, 38),
          _piecePreview(shape, PieceType.pawn, 38),
        ],
      ),
    );
  }

  void _showPieceSelector(BuildContext context) {
    const basicShapes = [
      'classic',
      'modern',
      'angular',
      'neo',
      'wood',
      'fantasy',
      'iconic',
      'artwork'
    ];
    final List<String> allShapes =
        {...basicShapes, ...PiecePathProvider.pychessShapes}.toList();

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (context) => Container(
        height: MediaQuery.of(context).size.height * 0.85,
        decoration: BoxDecoration(
          color: AppTheme.midnight,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(32)),
          border: Border.all(color: AppTheme.skyBlue.withValues(alpha: 0.1)),
        ),
        child: Column(
          children: [
            const SizedBox(height: 12),
            Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(2))),
            Padding(
              padding: const EdgeInsets.all(24),
              child: Row(
                children: [
                  Text('Piece Shapes',
                      style: GoogleFonts.fredoka(
                          color: AppTheme.textPrimary,
                          fontSize: 22,
                          fontWeight: FontWeight.bold)),
                  const Spacer(),
                  _glassAction(
                      icon: Icons.close_rounded,
                      size: 32,
                      onTap: () => Navigator.pop(context)),
                ],
              ),
            ),
            Expanded(
              child: GridView.builder(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  crossAxisSpacing: 16,
                  mainAxisSpacing: 16,
                  childAspectRatio: 1.2,
                ),
                itemCount: allShapes.length,
                itemBuilder: (context, index) {
                  final s = allShapes[index];
                  final isSelected = _pieceShape == s;
                  final displayName =
                      s.replaceAll('_', ' ').replaceAll(' SVG', '');

                  return GestureDetector(
                    onTap: () {
                      setState(() => _pieceShape = s);
                      _updateTheme();
                      Navigator.pop(context);
                    },
                    child: Container(
                      decoration: BoxDecoration(
                        color: isSelected
                            ? AppTheme.goldPrimary.withValues(alpha: 0.1)
                            : Colors.white.withValues(alpha: 0.03),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                            color: isSelected
                                ? AppTheme.goldPrimary
                                : Colors.white10,
                            width: 2),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          _pychessPreview(s),
                          const SizedBox(height: 10),
                          Text(_cap(displayName),
                              style: GoogleFonts.fredoka(
                                  color: isSelected
                                      ? AppTheme.goldPrimary
                                      : AppTheme.textSecondary,
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold),
                              textAlign: TextAlign.center,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MiniKingPainter extends CustomPainter {
  final Color fill;
  final Color stroke;

  const _MiniKingPainter({required this.fill, required this.stroke});

  @override
  void paint(Canvas canvas, Size s) {
    final p = Path();
    final w = s.width;
    final h = s.height;

    p.addRRect(RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.45, h * 0.06, w * 0.1, h * 0.18),
      Radius.circular(w * 0.03),
    ));
    p.addRRect(RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.39, h * 0.11, w * 0.22, h * 0.08),
      Radius.circular(w * 0.03),
    ));
    p.addRRect(RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.34, h * 0.24, w * 0.32, h * 0.35),
      Radius.circular(w * 0.08),
    ));
    p.addRRect(RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.25, h * 0.62, w * 0.5, h * 0.2),
      Radius.circular(w * 0.08),
    ));

    final fillPaint = Paint()
      ..style = PaintingStyle.fill
      ..color = fill;
    final strokePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.04
      ..color = stroke;

    canvas.drawPath(p, fillPaint);
    canvas.drawPath(p, strokePaint);
  }

  @override
  bool shouldRepaint(covariant _MiniKingPainter oldDelegate) {
    return oldDelegate.fill != fill || oldDelegate.stroke != stroke;
  }
}
