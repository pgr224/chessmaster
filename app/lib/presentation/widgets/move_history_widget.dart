import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../core/theme/app_theme.dart';
import '../../data/models/coach_model.dart';
import '../../domain/engine/chess_engine.dart';
import '../blocs/game/game_bloc.dart';

class MoveHistoryWidget extends StatefulWidget {
  final List<Move> moves;
  final Axis scrollDirection;
  final String? currentFen; // Required to explain historical moves
  final List<String> fens; // Historical FENs
  final Map<int, CoachFeedback> moveAnalysisByIndex;

  const MoveHistoryWidget({
    super.key,
    required this.moves,
    this.scrollDirection = Axis.vertical,
    this.currentFen,
    this.fens = const [],
    this.moveAnalysisByIndex = const {},
  });

  @override
  State<MoveHistoryWidget> createState() => _MoveHistoryWidgetState();
}

class _MoveHistoryWidgetState extends State<MoveHistoryWidget> {
  final _scrollController = ScrollController();

  @override
  void didUpdateWidget(MoveHistoryWidget old) {
    super.didUpdateWidget(old);
    if (widget.moves.length != old.moves.length ||
        widget.moveAnalysisByIndex.length != old.moveAnalysisByIndex.length) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scrollController.hasClients) {
          _scrollController.animateTo(
            _scrollController.position.maxScrollExtent,
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOutCubic,
          );
        }
      });
    }
  }

  Color _classificationColor(MoveClassification c) => switch (c) {
        MoveClassification.brilliant => AppTheme.lavender,
        MoveClassification.best => AppTheme.accentGreen,
        MoveClassification.good => AppTheme.skyBlue,
        MoveClassification.needsImprovement => AppTheme.goldPrimary,
        MoveClassification.mistake => AppTheme.accentOrange,
        MoveClassification.blunder => AppTheme.accentRed,
      };

  String _shortLabel(MoveClassification c) => switch (c) {
        MoveClassification.brilliant => 'Brilliant',
        MoveClassification.best => 'Best',
        MoveClassification.good => 'Good',
        MoveClassification.needsImprovement => 'Inaccuracy',
        MoveClassification.mistake => 'Mistake',
        MoveClassification.blunder => 'Blunder',
      };

  String _formatBetterMove(String uci) {
    if (uci.length >= 4) {
      final from = uci.substring(0, 2);
      final to = uci.substring(2, 4);
      final promo = uci.length > 4 ? '=${uci.substring(4).toUpperCase()}' : '';
      return '$from→$to$promo';
    }
    return uci;
  }

  Widget _buildAnalysisRow({
    required String moveLabel,
    required Move playedMove,
    required CoachFeedback analysis,
  }) {
    final accent = _classificationColor(analysis.classification);
    final accuracyPct = analysis.accuracyPercent.round();
    final playedUci = playedMove.toAlgebraic();
    final showBetter =
        analysis.hasBetterMove && analysis.bestMoveAlgebraic != playedUci;

    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: accent.withValues(alpha: 0.09),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: accent.withValues(alpha: 0.22)),
        ),
        child: Wrap(
          spacing: 6,
          runSpacing: 2,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              '${analysis.classification.emoji} $moveLabel · ${_shortLabel(analysis.classification)}',
              style: GoogleFonts.fredoka(
                color: accent,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                '$accuracyPct%',
                style: GoogleFonts.fredoka(
                  color: accent,
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (showBetter)
              Text(
                'Better: ${_formatBetterMove(analysis.bestMoveAlgebraic!)}',
                style: GoogleFonts.fredoka(
                  color: AppTheme.textSecondary,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.moves.isEmpty) {
      return Center(
        child: Text('Waiting for moves...',
            style: GoogleFonts.baloo2(
                color: AppTheme.textMuted,
                fontSize: 13,
                fontWeight: FontWeight.w500)),
      );
    }

    final moveCount = (widget.moves.length / 2).ceil();
    final isVertical = widget.scrollDirection == Axis.vertical;

    return ListView.builder(
      controller: _scrollController,
      scrollDirection: widget.scrollDirection,
      physics: const BouncingScrollPhysics(),
      padding: isVertical
          ? const EdgeInsets.symmetric(vertical: 6)
          : const EdgeInsets.symmetric(horizontal: 16),
      itemCount: moveCount,
      itemBuilder: (context, index) {
        final whiteIdx = index * 2;
        final blackIdx = index * 2 + 1;
        final whiteMove =
            widget.moves.length > whiteIdx ? widget.moves[whiteIdx] : null;
        final blackMove =
            widget.moves.length > blackIdx ? widget.moves[blackIdx] : null;
        final whiteAnalysis = widget.moveAnalysisByIndex[whiteIdx];
        final blackAnalysis = widget.moveAnalysisByIndex[blackIdx];

        return Padding(
          padding: isVertical
              ? const EdgeInsets.only(bottom: 8)
              : const EdgeInsets.only(right: 8),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: AppTheme.surface.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.white.withValues(alpha: 0.05)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 24,
                      child: Text('${index + 1}.',
                          style: GoogleFonts.fredoka(
                              color: AppTheme.textMuted,
                              fontSize: 11,
                              fontWeight: FontWeight.w600)),
                    ),
                    const SizedBox(width: 4),
                    if (whiteMove != null)
                      Expanded(
                        child: InkWell(
                          onTap: () {
                            final fen = widget.fens.length > whiteIdx
                                ? widget.fens[whiteIdx]
                                : widget.currentFen;
                            if (fen != null) {
                              context.read<GameBloc>().add(
                                  GameExplainMoveEvent(
                                      move: whiteMove, fen: fen));
                            }
                          },
                          borderRadius: BorderRadius.circular(4),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 4, vertical: 2),
                            child: Text(
                              whiteMove.algebraic ?? whiteMove.toAlgebraic(),
                              style: GoogleFonts.fredoka(
                                  color: AppTheme.textPrimary,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700),
                            ),
                          ),
                        ),
                      ),
                    if (blackMove != null)
                      Expanded(
                        child: InkWell(
                          onTap: () {
                            final fen = widget.fens.length > blackIdx
                                ? widget.fens[blackIdx]
                                : widget.currentFen;
                            if (fen != null) {
                              context.read<GameBloc>().add(
                                  GameExplainMoveEvent(
                                      move: blackMove, fen: fen));
                            }
                          },
                          borderRadius: BorderRadius.circular(4),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 4, vertical: 2),
                            child: Text(
                              blackMove.algebraic ?? blackMove.toAlgebraic(),
                              style: GoogleFonts.fredoka(
                                  color: AppTheme.textSecondary,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                if (isVertical &&
                    whiteMove != null &&
                    whiteAnalysis != null)
                  _buildAnalysisRow(
                    moveLabel:
                        whiteMove.algebraic ?? whiteMove.toAlgebraic(),
                    playedMove: whiteMove,
                    analysis: whiteAnalysis,
                  ),
                if (isVertical &&
                    blackMove != null &&
                    blackAnalysis != null)
                  _buildAnalysisRow(
                    moveLabel:
                        blackMove.algebraic ?? blackMove.toAlgebraic(),
                    playedMove: blackMove,
                    analysis: blackAnalysis,
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }
}
