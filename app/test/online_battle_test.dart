import 'package:bloc_test/bloc_test.dart';
import 'package:chess_master/core/di/injection_container.dart' as di;
import 'package:chess_master/data/models/user_model.dart';
import 'package:chess_master/presentation/blocs/auth/auth_bloc.dart';
import 'package:chess_master/presentation/blocs/multiplayer/multiplayer_bloc.dart';
import 'package:chess_master/presentation/screens/multiplayer/lobby_screen.dart';
import 'package:chess_master/presentation/screens/multiplayer/matchmaking_screen.dart';
import 'package:chess_master/presentation/screens/leaderboard/leaderboard_screen.dart';
import 'package:chess_master/data/services/mission_service.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:mocktail/mocktail.dart';

class _Mp extends MockBloc<MultiplayerEvent, MultiplayerState>
    implements MultiplayerBloc {}

class _Auth extends MockBloc<AuthEvent, AuthState> implements AuthBloc {}

class _Missions extends Mock implements MissionService {}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    registerFallbackValue(MpCancelMatchmakingEvent());
  });
  late _Mp mp;
  late _Auth auth;
  setUp(() {
    mp = _Mp();
    auth = _Auth();
    when(() => auth.state).thenReturn(const AuthAuthenticatedState(UserModel(
        id: 'me',
        username: 'Me',
        xp: 10,
        isOnline: true,
        stats: UserStats(),
        deviceId: 'test')));
    when(() => mp.state)
        .thenReturn(const MultiplayerState(status: MultiplayerStatus.inLobby));
    final dio = Dio();
    dio.interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
      final player = {
        'id': 'me',
        'username': 'A very long name to test wrapping',
        'elo_rating': 1520,
        'rank': 7,
        'online_games': 6,
        'online_wins': 4,
        'daily_progress': 2,
        'recent_form': ['L', 'W', 'D', 'W', 'W']
      };
      handler.resolve(Response<Map<String, dynamic>>(
          requestOptions: options,
          statusCode: 200,
          data: options.path.endsWith('/me')
              ? player
              : {
                  'leaderboard': [
                    player,
                    {'rank': 0, 'username': 'Offline'}
                  ]
                }));
    }));
    di.sl.registerSingleton<Dio>(dio);
    final missions = _Missions();
    when(() => missions.refreshBounty()).thenAnswer((_) async => null);
    di.sl.registerSingleton<MissionService>(missions);
  });
  tearDown(() async {
    await di.sl.reset();
  });

  Future<void> render(WidgetTester tester, Widget screen) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MultiBlocProvider(providers: [
      BlocProvider<AuthBloc>.value(value: auth),
      BlocProvider<MultiplayerBloc>.value(value: mp)
    ], child: MaterialApp(home: screen)));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
  }

  testWidgets(
      'phone lobby shows form, goal, clock picker, inbox and play action',
      (tester) async {
    await render(tester, const LobbyScreen());
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('2 / 3'), 140,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('2 / 3'), findsOneWidget);
    expect(find.text('L'), findsOneWidget);
    await tester.ensureVisible(find.text('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    expect(find.textContaining('1/4+0'), findsNothing);
    await tester.tap(find.text('Bullet · 2+1'));
    await tester.pumpAndSettle();
    verify(() => mp.add(const MpChangeSelectedTimeEvent('2+1'))).called(1);
    await tester.tap(find.byTooltip('Battle requests'));
    await tester.pumpAndSettle();
    expect(find.text('Game Requests'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Find match · 10+0'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Find match · 10+0'));
    verify(() => mp.add(MpStartMatchmakingEvent())).called(1);
  });

  testWidgets('global rankings use online totals and omit rank zero',
      (tester) async {
    await render(tester, const LeaderboardScreen());
    expect(find.text('Your rank  #7'), findsOneWidget);
    expect(find.text('4 wins · 6 games'), findsOneWidget);
    expect(find.text('Offline'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('system back cancels a search and timer measures elapsed time',
      (tester) async {
    when(() => mp.state).thenReturn(
        const MultiplayerState(status: MultiplayerStatus.matchmaking));
    await render(tester, const MatchSearchView());
    await tester.pump(const Duration(seconds: 21));
    expect(find.text('0:21'), findsOneWidget);
    await tester.binding.handlePopRoute();
    verify(() => mp.add(MpCancelMatchmakingEvent())).called(1);
  });
}
