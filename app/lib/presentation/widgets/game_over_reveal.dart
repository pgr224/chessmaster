import 'dart:async';

import 'package:flutter/material.dart';

class GameOverReveal extends StatefulWidget {
  const GameOverReveal({
    super.key,
    required this.showFinalPosition,
    this.delay = const Duration(milliseconds: 1200),
    this.introDuration = const Duration(milliseconds: 800),
    this.intro,
    required this.child,
  });

  final bool showFinalPosition;
  final Duration delay;
  final Duration introDuration;
  final Widget? intro;
  final Widget child;

  @override
  State<GameOverReveal> createState() => _GameOverRevealState();
}

class _GameOverRevealState extends State<GameOverReveal> {
  Timer? _timer;
  bool _ready = false;
  bool _showIntro = false;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _startReveal();
  }

  void _startReveal() {
    final generation = ++_generation;
    if (!widget.showFinalPosition) {
      _ready = true;
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || generation != _generation) return;
      _timer = Timer(widget.delay, () {
        if (!mounted || generation != _generation) return;
        if (widget.intro == null) {
          setState(() => _ready = true);
          return;
        }
        setState(() => _showIntro = true);
        _timer = Timer(widget.introDuration, () {
          if (mounted && generation == _generation)
            setState(() => _ready = true);
        });
      });
    });
  }

  @override
  void didUpdateWidget(covariant GameOverReveal oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.showFinalPosition != widget.showFinalPosition) {
      _timer?.cancel();
      _ready = _showIntro = false;
      _startReveal();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(fit: StackFit.expand, children: [
        const ModalBarrier(dismissible: false, color: Colors.transparent),
        if (_ready)
          widget.child
        else if (_showIntro && widget.intro != null)
          widget.intro!,
      ]);
}
