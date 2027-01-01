import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../data/repositories/auth_repository.dart';
import '../../../data/models/user_model.dart';
import '../../../data/services/achievement_service.dart';

// ═══════════════════════════════════════════
// EVENTS
// ═══════════════════════════════════════════
abstract class AuthEvent extends Equatable {
  const AuthEvent();
  @override
  List<Object?> get props => [];
}

class AuthInitializeEvent extends AuthEvent {}

class AuthRegisterEvent extends AuthEvent {
  final String username;
  final String? avatarPath;
  const AuthRegisterEvent({required this.username, this.avatarPath});
  @override
  List<Object?> get props => [username, avatarPath];
}

class AuthUpdateProfileEvent extends AuthEvent {
  final String? username;
  final String? avatarPath;
  final String? localAvatar;
  final bool? isGhibli;
  const AuthUpdateProfileEvent(
      {this.username, this.avatarPath, this.localAvatar, this.isGhibli});
  @override
  List<Object?> get props => [username, avatarPath, localAvatar, isGhibli];
}

class AuthSignOutEvent extends AuthEvent {}

class AuthClearAllDataEvent extends AuthEvent {
  /// Debug event: clears all session + device data and returns to unauthenticated state
  const AuthClearAllDataEvent();
}

class AuthCheckStatusEvent extends AuthEvent {
  final bool refreshFromServer;
  const AuthCheckStatusEvent({this.refreshFromServer = false});
  @override
  List<Object?> get props => [refreshFromServer];
}

class AuthSilentLoginEvent extends AuthEvent {
  const AuthSilentLoginEvent();
}

class AuthGuestLoginEvent extends AuthEvent {
  const AuthGuestLoginEvent();
}

class AuthGuestGameEndedEvent extends AuthEvent {}

// ═══════════════════════════════════════════
// STATES
// ═══════════════════════════════════════════
abstract class AuthState extends Equatable {
  const AuthState();
  @override
  List<Object?> get props => [];
}

class AuthInitialState extends AuthState {}

class AuthLoadingState extends AuthState {}

class AuthUnauthenticatedState extends AuthState {}

class AuthAuthenticatedState extends AuthState {
  final UserModel user;
  const AuthAuthenticatedState(this.user);
  @override
  List<Object?> get props => [user];
}

class AuthErrorState extends AuthState {
  final String message;
  const AuthErrorState(this.message);
  @override
  List<Object?> get props => [message];
}

// ═══════════════════════════════════════════
// BLOC
// ═══════════════════════════════════════════
class AuthBloc extends Bloc<AuthEvent, AuthState> {
  final AuthRepository _repository;
  final AchievementService _achievementService;
  int _authAttempt = 0;

  AuthRepository get authRepository => _repository;

  AuthBloc(this._repository, this._achievementService)
      : super(AuthInitialState()) {
    on<AuthInitializeEvent>(_onInitialize);
    on<AuthRegisterEvent>(_onRegister);
    on<AuthUpdateProfileEvent>(_onUpdateProfile);
    on<AuthSignOutEvent>(_onSignOut);
    on<AuthClearAllDataEvent>(_onClearAllData);
    on<AuthCheckStatusEvent>(_onCheckStatus);
    on<AuthSilentLoginEvent>(_onSilentLogin);
    on<AuthGuestLoginEvent>(_onGuestLogin);
    on<AuthGuestGameEndedEvent>((event, emit) async {
      final guest = await _repository.resetGuestProgress();
      if (guest != null &&
          !emit.isDone &&
          state is AuthAuthenticatedState &&
          (state as AuthAuthenticatedState).user.isGuest)
        emit(AuthAuthenticatedState(guest));
    });
  }

  void _syncUserAchievements(UserModel user) {
    if (!user.isGuest) _achievementService.syncAchievements(user.achievements);
  }

  Future<void> _onCheckStatus(
      AuthCheckStatusEvent event, Emitter<AuthState> emit) async {
    final currentState = state;
    if (currentState is! AuthAuthenticatedState) return;
    try {
      final cachedUser = await _repository.getCurrentUser();
      if (cachedUser != null) {
        _syncUserAchievements(cachedUser);
        emit(AuthAuthenticatedState(cachedUser));
      }
      if (event.refreshFromServer && !currentState.user.isGuest) {
        final freshUser = await _repository
            .getCurrentUser(forceRefresh: true)
            .timeout(const Duration(seconds: 8), onTimeout: () => null);
        if (freshUser != null && !emit.isDone) {
          _syncUserAchievements(freshUser);
          emit(AuthAuthenticatedState(freshUser));
        }
      }
    } catch (e) {
      emit(AuthErrorState(e.toString()));
    }
  }

  Future<void> _onInitialize(
      AuthInitializeEvent event, Emitter<AuthState> emit) async {
    final attempt = ++_authAttempt;

    // 1) Local first: render the cached session (or onboarding) immediately
    //    without waiting on the network.
    UserModel? cachedUser;
    try {
      cachedUser = await _repository.getCachedUser();
    } catch (_) {
      cachedUser = null;
    }
    if (attempt != _authAttempt || emit.isDone) return;
    if (cachedUser != null) {
      _syncUserAchievements(cachedUser);
      emit(AuthAuthenticatedState(cachedUser));
    } else {
      emit(AuthUnauthenticatedState());
    }

    // 2) Account recovery in the background. The result is discarded when an
    //    explicit sign-in / guest / sign-out started meanwhile or the bloc
    //    is closing, so a late server answer can never override a choice the
    //    user already made.
    try {
      final refreshFromServer = cachedUser != null && !cachedUser.isGuest;
      final user = await _repository
          .getCurrentUser(forceRefresh: refreshFromServer)
          .timeout(const Duration(seconds: 8), onTimeout: () => null);
      if (user == null || attempt != _authAttempt || emit.isDone) return;
      _syncUserAchievements(user);
      emit(AuthAuthenticatedState(user));
    } catch (_) {
      // Network error — the locally rendered state already stands.
    }
  }

  Future<void> _onSilentLogin(
      AuthSilentLoginEvent event, Emitter<AuthState> emit) async {
    final attempt = ++_authAttempt;
    emit(AuthLoadingState());
    try {
      final user =
          await _repository.login().timeout(const Duration(seconds: 8));
      if (attempt != _authAttempt) return;
      _syncUserAchievements(user);
      emit(AuthAuthenticatedState(user));
    } catch (error) {
      if (attempt != _authAttempt) return;
      final cached = await _repository.getCachedUser();
      if (cached != null && !cached.isGuest) {
        _syncUserAchievements(cached);
        emit(AuthAuthenticatedState(cached));
      } else {
        emit(AuthErrorState(
            'Could not find or reach an account for this device. Create an account or keep playing offline.'));
      }
    }
  }

  Future<void> _onRegister(
      AuthRegisterEvent event, Emitter<AuthState> emit) async {
    final attempt = ++_authAttempt;
    emit(AuthLoadingState());
    try {
      final user = await _repository.register(
        username: event.username,
        avatarPath: event.avatarPath,
      );
      if (attempt != _authAttempt) return;
      _syncUserAchievements(user);
      emit(AuthAuthenticatedState(user));
    } catch (e) {
      if (attempt != _authAttempt) return;
      emit(AuthErrorState(e.toString()));
    }
  }

  Future<void> _onGuestLogin(
      AuthGuestLoginEvent event, Emitter<AuthState> emit) async {
    final attempt = ++_authAttempt;
    emit(AuthLoadingState());
    final guestUser = await _repository.startGuestSession();
    if (attempt == _authAttempt) emit(AuthAuthenticatedState(guestUser));
  }

  Future<void> _onUpdateProfile(
      AuthUpdateProfileEvent event, Emitter<AuthState> emit) async {
    final current = state;
    if (current is! AuthAuthenticatedState) return;
    try {
      final updated = await _repository.updateProfile(
        userId: current.user.id,
        username: event.username,
        avatarPath: event.avatarPath,
        localAvatar: event.localAvatar,
        isGhibli: event.isGhibli,
      );
      _syncUserAchievements(updated);
      emit(AuthAuthenticatedState(updated));
    } catch (e) {
      final errorMsg = e.toString();

      if (errorMsg.contains('COOLDOWN_ACTIVE')) {
        emit(AuthErrorState(
            'NAME_CHANGE_COOLDOWN::You can change your name once every 24 hours. Please try again later.'));
      } else if (errorMsg.contains('LIFETIME_LIMIT_REACHED')) {
        emit(AuthErrorState(
            'NAME_CHANGE_LIMIT::You have reached the maximum number of name changes (3 lifetime).'));
      } else if (errorMsg.contains('Username already taken')) {
        emit(AuthErrorState(
            'NAME_TAKEN::This username is already taken. Please choose another.'));
      } else {
        emit(AuthErrorState(errorMsg));
      }
    }
  }

  Future<void> _onSignOut(
      AuthSignOutEvent event, Emitter<AuthState> emit) async {
    _authAttempt++;
    await _repository.signOut();
    emit(AuthUnauthenticatedState());
  }

  Future<void> _onClearAllData(
      AuthClearAllDataEvent event, Emitter<AuthState> emit) async {
    /// Debug handler: clears all stored user session, device fingerprint, and auth token
    /// Forces app to show onboarding on next restart
    /// Useful for testing session persistence and cleanup flows
    await _repository.clearAllData();
    emit(AuthUnauthenticatedState());
  }
}
