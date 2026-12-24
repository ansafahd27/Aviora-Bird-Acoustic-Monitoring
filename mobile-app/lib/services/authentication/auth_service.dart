import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../models/app_session_model.dart';
import '../api/api_service.dart';
import '../api/firebase_service.dart';

class AuthException implements Exception {
  const AuthException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Authenticates with the backend, then uses its Firebase custom token.
class AuthService {
  AuthService({
    ApiService? apiService,
    FirebaseAuth? firebaseAuth,
    FirebaseService? firebaseService,
  }) : _api = apiService ?? ApiService(),
       _auth = firebaseAuth,
       _firebase = firebaseService ?? FirebaseService.instance;

  final ApiService _api;
  final FirebaseAuth? _auth;
  FirebaseAuth get _firebaseAuth => _auth ?? FirebaseAuth.instance;
  final FirebaseService _firebase;
  static const String _sessionStorageKey = 'aviora_active_session_v1';

  Future<AppSession> loginMember({
    required String organizationId,
    required String email,
    required String password,
  }) => _login(
    organizationId: organizationId,
    email: email,
    password: password,
    accountType: 'member',
  );

  Future<AppSession> loginOrganization({
    required String email,
    required String password,
  }) => _login(email: email, password: password, accountType: 'organization');

  Future<AppSession> _login({
    String? organizationId,
    required String email,
    required String password,
    required String accountType,
  }) async {
    if (email.trim().isEmpty ||
        password.isEmpty ||
        (accountType == 'member' &&
            (organizationId == null || organizationId.trim().isEmpty))) {
      throw AuthException(
        accountType == 'member'
            ? 'Organization ID, email, and password are required.'
            : 'Email and password are required.',
      );
    }

    var signedIn = false;
    try {
      final response = accountType == 'member'
          ? await _api.loginMember(
              organizationId: organizationId!,
              email: email,
              password: password,
            )
          : await _api.loginOrganization(email: email, password: password);
      final customToken =
          (response['customToken'] ?? response['firebaseCustomToken'])
              ?.toString();
      if (customToken == null || customToken.isEmpty) {
        throw const AuthException(
          'The backend did not return a Firebase custom token.',
        );
      }

      final credential = await _firebaseAuth.signInWithCustomToken(customToken);
      final user = credential.user;
      if (user == null) {
        throw const AuthException(
          'Firebase custom-token sign-in returned no user.',
        );
      }
      signedIn = true;
      final idToken = await user.getIdToken(true);
      if (idToken == null || idToken.isEmpty) {
        throw const AuthException('Firebase did not issue an ID token.');
      }
      final tokenResult = await user.getIdTokenResult();
      final claims = tokenResult.claims ?? const <String, dynamic>{};
      final orgId =
          (response['organizationId'] ??
                  response['orgId'] ??
                  claims['organizationId'] ??
                  claims['orgId'])
              ?.toString();
      if (orgId == null || orgId.trim().isEmpty) {
        throw const AuthException(
          'The authenticated account has no organization claim.',
        );
      }
      final tokenRole = claims['role']?.toString() ?? '';
      final role = tokenRole.isNotEmpty
          ? tokenRole
          : (response['role'] ?? '').toString();
      if (role.isEmpty) {
        throw const AuthException('The authenticated account has no role.');
      }
      final isAdmin = role == 'admin' || role == 'administrator';
      if ((accountType == 'organization' && !isAdmin) ||
          (accountType == 'member' && isAdmin)) {
        throw const AuthException(
          'The selected login type does not match the account role.',
        );
      }

      final organization = await _firebase.getOrganizationProfile(orgId);
      if (organization == null || !organization.isActive) {
        throw const AuthException(
          'This organization account is inactive or unavailable.',
        );
      }

      final session = AppSession(
        accountType: accountType == 'organization'
            ? AccountType.organization
            : AccountType.member,
        accountId:
            (response['memberId'] ??
                    response['accountId'] ??
                    claims['memberId'] ??
                    response['uid'] ??
                    claims['uid'] ??
                    user.uid)
                .toString(),
        organizationId: orgId,
        displayName:
            (response['displayName'] ??
                    claims['displayName'] ??
                    organization.details.name)
                .toString(),
        email: (response['email'] ?? user.email ?? email.trim()).toString(),
        role: role,
      );
      await saveSession(session);
      return session;
    } on ApiException catch (error) {
      throw AuthException(error.message);
    } on FirebaseAuthException catch (error) {
      if (signedIn) await _firebaseAuth.signOut();
      throw AuthException(error.message ?? 'Firebase sign-in failed.');
    } catch (error) {
      if (signedIn) await _firebaseAuth.signOut();
      if (error is AuthException) rethrow;
      debugPrint('AuthService login failed: $error');
      throw AuthException('Sign-in failed: $error');
    }
  }

  Future<void> changePassword({
    required AppSession session,
    required String currentPassword,
    required String newPassword,
    required String confirmNewPassword,
  }) async {
    if (currentPassword.isEmpty ||
        newPassword.isEmpty ||
        confirmNewPassword.isEmpty) {
      throw const AuthException('All fields are required.');
    }
    if (newPassword.length < 10) {
      throw const AuthException(
        'New password must contain at least 10 characters.',
      );
    }
    if (newPassword != confirmNewPassword) {
      throw const AuthException('New password and confirmation do not match.');
    }
    if (newPassword == currentPassword) {
      throw const AuthException(
        'New password must be different from the current password.',
      );
    }

    try {
      await _api.changePassword(
        organizationId: session.organizationId,
        accountId: session.accountId,
        accountType: session.isOrganization ? 'admins' : 'members',
        currentPassword: currentPassword,
        newPassword: newPassword,
      );
    } on ApiException catch (error) {
      throw AuthException(error.message);
    }
  }

  Future<AppSession?> restoreSession() async {
    try {
      final user = _firebaseAuth.currentUser;
      if (user == null) {
        await _clearSessionMetadata();
        return null;
      }
      await user.getIdToken(true);
      final tokenResult = await user.getIdTokenResult();
      final claims = tokenResult.claims ?? const <String, dynamic>{};
      final orgId =
          (claims['organizationId'] ?? claims['orgId'])?.toString() ?? '';
      if (orgId.isEmpty) {
        await clearSession();
        return null;
      }
      final organization = await _firebase.getOrganizationProfile(orgId);
      if (organization == null || !organization.isActive) {
        await clearSession();
        return null;
      }

      final prefs = await SharedPreferences.getInstance();
      final cached = prefs.getString(_sessionStorageKey);
      final cachedSession = cached == null
          ? null
          : AppSession.fromJson(jsonDecode(cached) as Map<String, dynamic>);
      final role = claims['role']?.toString() ?? cachedSession?.role ?? '';
      if (role.isEmpty) {
        await clearSession();
        return null;
      }
      final isAdmin = role == 'admin' || role == 'administrator';
      final accountType = isAdmin
          ? AccountType.organization
          : AccountType.member;
      return AppSession(
        accountType: accountType,
        accountId: (claims['memberId'] ?? claims['uid'] ?? user.uid).toString(),
        organizationId: orgId,
        displayName:
            claims['displayName']?.toString() ??
            cachedSession?.displayName ??
            organization.details.name,
        email: user.email ?? cachedSession?.email ?? '',
        role: role,
      );
    } catch (error) {
      debugPrint('AuthService session restore failed: $error');
      await _clearSessionMetadata();
      return null;
    }
  }

  Future<void> saveSession(AppSession session) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_sessionStorageKey, jsonEncode(session.toJson()));
  }

  Future<void> clearSession() async {
    await _firebaseAuth.signOut();
    await _clearSessionMetadata();
  }

  Future<void> _clearSessionMetadata() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_sessionStorageKey);
  }
}
