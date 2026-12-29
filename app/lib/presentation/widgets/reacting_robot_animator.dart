part of 'reacting_robot_widget.dart';

extension ReactingRobotAnimator on _ReactingRobotWidgetState {
  /// Compact blinking robot face icon (fixed 40x40 footprint).
  Widget _buildBlinkingIcon() {
    return AnimatedBuilder(
      animation: Listenable.merge([_blinkController, _pulseController]),
      builder: (context, _) {
        final pulse = _pulseController.value;
        final blinkScale = 1.0 - (_blinkController.value * 0.85);
        final borderAlpha = 0.45 + (pulse * 0.55);
        final glowAlpha = 0.14 + (pulse * 0.24);

        return Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: const Color(0xFF1A1A2E),
            shape: BoxShape.circle,
            border: Border.all(
              color: _moodColor.withValues(alpha: borderAlpha),
              width: 2,
            ),
            boxShadow: [
              BoxShadow(
                color: _moodColor.withValues(alpha: glowAlpha),
                blurRadius: 10 + (pulse * 4),
                spreadRadius: 1,
              ),
            ],
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              // Mini blinking eyes
              Positioned(
                top: 13,
                left: 10,
                child: _buildEye(blinkScale),
              ),
              Positioned(
                top: 13,
                right: 10,
                child: _buildEye(blinkScale),
              ),
              // Subtle mood mouth
              Positioned(
                bottom: 9,
                child: _buildMouth(),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildEye(double blinkScale) {
    return Container(
      width: 6,
      height: math.max(1.2, 6.0 * blinkScale),
      decoration: BoxDecoration(
        color: _eyeColor,
        borderRadius: BorderRadius.circular(4),
        boxShadow: [
          BoxShadow(
            color: _eyeColor.withValues(alpha: 0.7),
            blurRadius: 4,
          ),
        ],
      ),
    );
  }

  Widget _buildMouth() {
    final isHappy = _mood == RobotMood.happy ||
        _mood == RobotMood.impressed ||
        _mood == RobotMood.celebrating;
    final isWorried =
        _mood == RobotMood.worried || _mood == RobotMood.disappointed;

    if (isHappy) {
      return CustomPaint(
        size: const Size(14, 4),
        painter: _SmilePainter(color: _moodColor.withValues(alpha: 0.8)),
      );
    }
    if (isWorried) {
      return CustomPaint(
        size: const Size(14, 4),
        painter: _FrownPainter(color: _moodColor.withValues(alpha: 0.8)),
      );
    }
    return Container(
      width: 10,
      height: 2,
      decoration: BoxDecoration(
        color: _moodColor.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(2),
      ),
    );
  }
}
