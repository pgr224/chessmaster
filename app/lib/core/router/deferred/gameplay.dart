// Related screens share one deferred library to avoid many tiny downloads.
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../di/injection_container.dart' as di;
import '../../../data/repositories/auth_repository.dart';
import '../../../data/repositories/game_repository.dart';
import '../../../data/repositories/puzzle_repository.dart';
import '../../../data/services/achievement_service.dart';
import '../../../data/services/mission_service.dart';
import '../../../presentation/blocs/game/game_bloc.dart';
import '../../../presentation/blocs/theme/theme_bloc.dart';

export '../../../presentation/screens/game/game_screen.dart' show GameScreen;
export '../../../presentation/screens/game/game_setup_screen.dart'
    show GameSetupScreen;
export '../../../presentation/screens/multiplayer/game_room_screen.dart'
    show GameRoomScreen;
export '../../../presentation/screens/tutorial/tutorial_screen.dart'
    show TutorialScreen;

/// Wraps [child] in the [GameBloc] provider a gameplay route needs.
///
/// The bloc is built here — inside the deferred library — instead of in the
/// router or the startup container, so a cold start never constructs gameplay
/// state and the eager bundle never has to carry `GameBloc`.
Widget wrapGameBloc(Widget child, {Key? key}) {
  return BlocProvider<GameBloc>(
    key: key,
    create: (_) => GameBloc(
      di.sl<GameRepository>(),
      di.sl<AuthRepository>(),
      di.sl<PuzzleRepository>(),
      di.sl<ThemeBloc>(),
      di.sl<AchievementService>(),
      di.sl<MissionService>(),
    ),
    child: child,
  );
}
