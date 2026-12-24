import 'package:flutter/foundation.dart';
import '../models/app_session_model.dart';
import '../services/authentication/auth_service.dart';

/// Manages active authentication state and session lifecycle.
class SessionProvider extends ChangeNotifier {
  SessionProvider({AuthService? authService})
    : _authService = authService ?? AuthService();

  final AuthService _authService;

  AppSession? _session;
  bool _isInitializing = true;
  bool _isLoading = false;
  String? _errorMessage;

  AppSession? get session => _session;
  bool get isAuthenticated => _session != null;
  bool get isInitializing => _isInitializing;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;

  /// Check for an existing saved session on startup.
  Future<void> initialize() async {
    _isInitializing = true;
    _errorMessage = null;
    notifyListeners();

    try {
      _session = await _authService.restoreSession();
    } catch (e) {
      debugPrint('SessionProvider init error: $e');
      _session = null;
    } finally {
      _isInitializing = false;
      notifyListeners();
    }
  }

  /// Perform organization login.
  Future<bool> loginOrganization({
    required String email,
    required String password,
  }) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      _session = await _authService.loginOrganization(
        email: email,
        password: password,
      );
      return true;
    } on AuthException catch (e) {
      _errorMessage = e.message;
      return false;
    } catch (e) {
      _errorMessage = 'An unexpected login error occurred: $e';
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Perform member login.
  Future<bool> loginMember({
    required String organizationId,
    required String email,
    required String password,
  }) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      _session = await _authService.loginMember(
        organizationId: organizationId,
        email: email,
        password: password,
      );
      return true;
    } on AuthException catch (e) {
      _errorMessage = e.message;
      return false;
    } catch (e) {
      _errorMessage = 'An unexpected login error occurred: $e';
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Update display name in active session and save to persistence.
  Future<void> updateDisplayName(String newName) async {
    if (_session == null) return;
    await updateProfile(displayName: newName);
  }

  /// Update editable profile values in the active session and persistence.
  Future<void> updateProfile({String? displayName, String? email}) async {
    if (_session == null) return;
    _session = AppSession(
      accountType: _session!.accountType,
      accountId: _session!.accountId,
      organizationId: _session!.organizationId,
      displayName: displayName ?? _session!.displayName,
      email: email ?? _session!.email,
      role: _session!.role,
    );
    await _authService.saveSession(_session!);
    notifyListeners();
  }

  /// Change organization password.
  Future<void> changeOrganizationPassword({
    required String currentPassword,
    required String newPassword,
    required String confirmNewPassword,
  }) async {
    if (_session == null) {
      throw const AuthException('No active organization session.');
    }

    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      await _authService.changePassword(
        session: _session!,
        currentPassword: currentPassword,
        newPassword: newPassword,
        confirmNewPassword: confirmNewPassword,
      );
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Change member's own password.
  Future<void> changeMemberPassword({
    required String currentPassword,
    required String newPassword,
    required String confirmNewPassword,
  }) async {
    if (_session == null) {
      throw const AuthException('No active session.');
    }

    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      await _authService.changePassword(
        session: _session!,
        currentPassword: currentPassword,
        newPassword: newPassword,
        confirmNewPassword: confirmNewPassword,
      );
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Log out and clear state.
  Future<void> logout() async {
    await _authService.clearSession();
    _session = null;
    _errorMessage = null;
    notifyListeners();
  }
}
