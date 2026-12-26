import 'dart:io';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../utils/constants.dart';
import '../services/db_helper.dart';
import '../services/sync_service.dart';
import 'settings_provider.dart';
import 'sync_provider.dart';

class AuthProvider with ChangeNotifier {
  FirebaseAuth? _auth;
  User? _user;
  bool _isLoading = false;
  String? _errorMessage;
  bool _isFirebaseInitialized = false;
  User? get user => _user;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;
  bool get isAuthenticated => _user != null;
  bool get isFirebaseInitialized => _isFirebaseInitialized;

  /// Oturumu kullanıcı kapatmadan bitti (ör. şifre başka cihazda değişti).
  bool _sessionLost = false;

  /// Çıkışı ya da hesap silmeyi kullanıcı başlattı.
  bool _leaving = false;

  final FirebaseAuth? _givenAuth;
  final SyncService _sync;

  AuthProvider({FirebaseAuth? auth, SyncService? sync})
      : _givenAuth = auth,
        _sync = sync ?? SyncService() {
    _init();
  }

  void _init() {
    try {
      final auth = _auth = _givenAuth ?? FirebaseAuth.instance;
      _isFirebaseInitialized = true;
      _user = auth.currentUser;

      auth.authStateChanges().listen((user) {
        // Cihazdaki kayıtlar silinmez: kayıtlar hesaba göre ayrıldığından
        // başkası göremez, sahibi yeniden giriş yapınca geri gelir.
        if (user == null && _user != null && !_leaving) _sessionLost = true;
        _user = user;
        if (user != null) _rememberLogin();
        notifyListeners();
      });
    } catch (e) {
      _isFirebaseInitialized = false;
      debugPrint('Firebase not initialized: $e');
    }
  }

  /// Oturum kendiliğinden kapandıysa bir kez true döner.
  bool takeSessionLost() {
    final lost = _sessionLost;
    _sessionLost = false;
    return lost;
  }

  /// Firebase'in göndereceği e-postalar uygulamanın dilinde olur.
  Future<void> _useAppLanguage() async {
    try {
      await _auth!.setLanguageCode(await SettingsProvider.savedLanguage());
    } catch (e) {
      debugPrint('Email language error: $e');
    }
  }

  /// E-posta doğrulandıysa bunu öğrenir; Firebase kendiliğinden bildirmez.
  Future<void> refreshVerification() async {
    if (_user?.emailVerified != false) return;
    try {
      await _user!.reload();
      final fresh = _auth!.currentUser;
      if (fresh == null) return; // Oturum bitti; dinleyici ilgilenir.
      _user = fresh;
      notifyListeners();
    } catch (e) {
      debugPrint('Refresh user error: $e');
    }
  }

  // Oturumun açık olup olmadığını yalnızca Firebase bilir ([user]). Buradaki
  // işaret, uygulama kapalıyken biten oturumu fark edip açıklamak içindir.

  Future<void> _rememberLogin() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(AppConstants.keyIsLoggedIn, true);
  }

  Future<void> _forgetLogin() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(AppConstants.keyIsLoggedIn);
  }

  /// Kullanıcı çıkış yapmadığı halde açılışta oturum yok.
  Future<bool> endedWhileClosed() async {
    if (!_isFirebaseInitialized || _user != null) return false;
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(AppConstants.keyIsLoggedIn) ?? false;
  }

  Future<bool> signInWithEmailPassword(String email, String password) async {
    if (!_isFirebaseInitialized || _auth == null) {
      _errorMessage = 'firebase_not_initialized';
      notifyListeners();
      return false;
    }

    try {
      _isLoading = true;
      _errorMessage = null;
      notifyListeners();
      _leaving = false;

      final userCredential = await _auth!.signInWithEmailAndPassword(
        email: email,
        password: password,
      );

      _user = userCredential.user;

      await _rememberLogin();

      _isLoading = false;
      notifyListeners();
      return true;
    } on FirebaseAuthException catch (e) {
      _errorMessage = _getErrorKey(e.code, e.message ?? '');
      _isLoading = false;
      notifyListeners();
      return false;
    } catch (e) {
      _errorMessage = 'error_generic';
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  Future<bool> registerWithEmailPassword(
    String email,
    String password,
    String displayName,
  ) async {
    if (!_isFirebaseInitialized || _auth == null) {
      _errorMessage = 'firebase_not_initialized';
      notifyListeners();
      return false;
    }

    try {
      _isLoading = true;
      _errorMessage = null;
      notifyListeners();
      _leaving = false;

      final userCredential = await _auth!.createUserWithEmailAndPassword(
        email: email,
        password: password,
      );

      _user = userCredential.user;

      await _rememberLogin();
      await _completeProfile(displayName);

      _isLoading = false;
      notifyListeners();
      return true;
    } on FirebaseAuthException catch (e) {
      _errorMessage = _getErrorKey(e.code, e.message ?? '');
      _isLoading = false;
      notifyListeners();
      return false;
    } catch (e) {
      _errorMessage = 'error_generic';
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  /// Yeni hesaba adı yazar ve doğrulama e-postasını gönderir. Hesap artık
  /// açıldığından buradaki bir aksama kaydı başarısız saymaz; e-posta
  /// profilden yeniden istenebilir.
  Future<void> _completeProfile(String displayName) async {
    try {
      if (displayName.isNotEmpty) {
        await _user?.updateDisplayName(displayName);
        await _user?.reload();
        _user = _auth!.currentUser ?? _user;
      }
    } catch (e) {
      debugPrint('Display name error: $e');
    }
    try {
      if (_user?.emailVerified == false) {
        await _useAppLanguage();
        await _user!.sendEmailVerification();
      }
    } catch (e) {
      debugPrint('Verification email error: $e');
    }
  }

  /// Hesabın görünen adını değiştirir; internet gerektirir.
  Future<bool> updateName(String name) async {
    final user = _user;
    if (user == null) return false;
    try {
      await user.updateDisplayName(name);
      await user.reload();
    } catch (e) {
      debugPrint('Name update error: $e');
      return false;
    }
    _user = _auth!.currentUser ?? _user;
    notifyListeners();
    return true;
  }

  /// Oturumu kapatır ve hesabın bu cihazdaki kayıtlarını siler.
  Future<bool> signOut() async {
    final userId = _user?.uid;
    _leaving = true;
    try {
      await _auth?.signOut();
      _user = null;
      await _forgetLogin();
      if (userId != null) {
        await SyncService.forgetCopy(userId);
        await DBHelper.instance.clearUserData(userId);
        await SyncProvider.forget(userId);
      }
      notifyListeners();
      return true;
    } catch (e) {
      debugPrint('Sign out error: $e');
      _leaving = _user == null;
      _errorMessage = 'error_logout';
      notifyListeners();
      return false;
    }
  }

  Future<bool> resetPassword(String email) async {
    if (!_isFirebaseInitialized || _auth == null) {
      _errorMessage = 'firebase_not_initialized_password';
      notifyListeners();
      return false;
    }

    try {
      _isLoading = true;
      _errorMessage = null;
      notifyListeners();

      // Şifre sıfırlama e-postası gönder
      await _useAppLanguage();
      await _auth!.sendPasswordResetEmail(email: email);

      _isLoading = false;
      notifyListeners();
      return true;
    } on FirebaseAuthException catch (e) {
      debugPrint('Password reset error: ${e.code} - ${e.message}');
      _errorMessage = _getErrorKey(e.code, e.message ?? '');
      _isLoading = false;
      notifyListeners();
      return false;
    } catch (e) {
      debugPrint('Password reset generic error: $e');
      _errorMessage = 'error_generic';
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  String _getErrorKey(String code, String message) {
    final lowerCode = code.toLowerCase();
    final lowerMessage = message.toLowerCase();

    // Firebase Auth error codes
    if (lowerCode == 'weak-password' || 
        (lowerMessage.contains('password') && lowerMessage.contains('weak'))) {
      return 'error_weak_password';
    }
    if (lowerCode == 'email-already-in-use' || 
        (lowerMessage.contains('email') && lowerMessage.contains('already'))) {
      return 'error_email_in_use';
    }
    if (lowerCode == 'user-not-found' || 
        (lowerMessage.contains('user') && lowerMessage.contains('not found'))) {
      return 'error_user_not_found';
    }
    if (lowerCode == 'wrong-password' || 
        lowerCode == 'invalid-credential' ||
        (lowerMessage.contains('invalid') && lowerMessage.contains('credentials'))) {
      return 'error_wrong_password';
    }
    if (lowerCode == 'invalid-email' || 
        (lowerMessage.contains('invalid') && lowerMessage.contains('email'))) {
      return 'error_invalid_email';
    }
    if (lowerCode == 'user-disabled') {
      return 'error_user_disabled';
    }
    if (lowerCode == 'too-many-requests' || 
        (lowerMessage.contains('too many') || lowerMessage.contains('rate limit'))) {
      return 'error_too_many_requests';
    }
    if (lowerCode == 'operation-not-allowed') {
      return 'error_operation_not_allowed';
    }
    // Şifre sıfırlama için özel hatalar
    if (lowerCode == 'invalid-email' || lowerCode == 'missing-email') {
      return 'error_invalid_email';
    }

    return 'error_generic';
  }

  Future<bool> changePassword(
    String currentPassword,
    String newPassword,
  ) async {
    if (!_isFirebaseInitialized || _auth == null || _user == null) {
      _errorMessage = 'firebase_not_initialized';
      notifyListeners();
      return false;
    }

    try {
      _isLoading = true;
      _errorMessage = null;
      notifyListeners();

      // Firebase'de şifre değiştirme için önce mevcut şifre ile yeniden kimlik doğrulama yapılmalı
      final credential = EmailAuthProvider.credential(
        email: _user!.email!,
        password: currentPassword,
      );
      
      await _user!.reauthenticateWithCredential(credential);
      await _user!.updatePassword(newPassword);

      _isLoading = false;
      notifyListeners();
      return true;
    } on FirebaseAuthException catch (e) {
      _errorMessage = _getErrorKey(e.code, e.message ?? '');
      _isLoading = false;
      notifyListeners();
      return false;
    } catch (e) {
      _errorMessage = 'error_generic';
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  /// Hesabı, buluttaki kopyayı ve cihazdaki kayıtları siler. Buluttaki kopya
  /// silinemezse hesap da silinmez; yoksa ona bir daha erişilemez.
  Future<bool> deleteAccount(String password) async {
    SyncService.paused = true;
    try {
      return await _deleteAccount(password);
    } finally {
      SyncService.paused = false;
    }
  }

  Future<bool> _deleteAccount(String password) async {
    final user = _user;
    if (!_isFirebaseInitialized || user == null) {
      _errorMessage = 'firebase_not_initialized';
      notifyListeners();
      return false;
    }

    bool fail(String key) {
      _errorMessage = key;
      _isLoading = false;
      _leaving = false;
      notifyListeners();
      return false;
    }

    _isLoading = true;
    _errorMessage = null;
    notifyListeners();
    try {
      // Firebase, hesabı silmeden önce şifreyi yeniden ister.
      await user.reauthenticateWithCredential(
        EmailAuthProvider.credential(email: user.email!, password: password),
      );
      try {
        await _sync.deleteAll();
      } catch (e) {
        debugPrint('Cloud delete error: $e');
        return fail('cloud_delete_failed');
      }
      _leaving = true;
      await user.delete();
    } on FirebaseAuthException catch (e) {
      return fail(_getErrorKey(e.code, e.message ?? ''));
    } catch (e) {
      debugPrint('Delete account error: $e');
      return fail('error_generic');
    }

    // Hesap artık yok; yerel temizlikteki bir aksama sonucu değiştirmez.
    _user = null;
    try {
      await _forgetLogin();
      await _deleteLocalFiles(user.uid);
      await DBHelper.instance.clearUserData(user.uid);
      await SyncProvider.forget(user.uid);
    } catch (e) {
      debugPrint('Local cleanup error: $e');
    }
    _isLoading = false;
    notifyListeners();
    return true;
  }

  /// Hesabın ürün fotoğrafları ile dışa aktarılmış rapor ve yedek dosyaları.
  Future<void> _deleteLocalFiles(String userId) async {
    final photos = {
      for (final row in await DBHelper.instance.query(
        'products',
        where: 'user_id = ?',
        whereArgs: [userId],
      ))
        if (row['image_path'] case final String path) p.basename(path),
    };
    final exported = RegExp(
      r'^smartstock_(backup_)?\d{8}_\d{6}\.(db|pdf|xlsx)$',
    );
    final docs = await getApplicationDocumentsDirectory();
    await for (final file in docs.list()) {
      final name = p.basename(file.path);
      if (file is File && (photos.contains(name) || exported.hasMatch(name))) {
        await file.delete();
      }
    }
    // Paylaşım için geçici klasöre yazılan rapor ve yedekler.
    final temp = await getTemporaryDirectory();
    await for (final dir in temp.list()) {
      final name = p.basename(dir.path);
      if (dir is Directory &&
          (name == 'ss_export' || name.startsWith('ss_backup_'))) {
        await dir.delete(recursive: true);
      }
    }
  }

  Future<bool> sendEmailVerification() async {
    if (!_isFirebaseInitialized || _auth == null || _user == null) {
      _errorMessage = 'firebase_not_initialized';
      notifyListeners();
      return false;
    }

    try {
      _isLoading = true;
      _errorMessage = null;
      notifyListeners();

      // Firebase'de email doğrulama linki gönder
      await _useAppLanguage();
      await _user!.sendEmailVerification();

      _isLoading = false;
      notifyListeners();
      return true;
    } catch (e) {
      _errorMessage = 'error_generic';
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }
}
