import '../mock_database.dart';
import 'package:zerowaste_grocer/features/auth/domain/models/app_user.dart';

class AuthMockDataSource {
  final MockDatabase _db = MockDatabase.instance;

  Future<AppUser> login(String email, String password) async {
    await Future.delayed(const Duration(milliseconds: 200));
    return _db.authenticate(email, password);
  }

  Future<List<Store>> getStores() async {
    await Future.delayed(const Duration(milliseconds: 200));
    return _db.getStores();
  }

  Future<AppUser> updateProfile({
    String? fullName,
    String? username,
    String? email,
    String? avatarUrl,
    String? currentToken,
  }) async {
    await Future.delayed(const Duration(milliseconds: 100));
    return _db.updateOwnProfile(
      fullName: fullName,
      username: username,
      email: email,
      avatarUrl: avatarUrl,
    );
  }

  Future<AppUser> uploadAvatar({
    required List<int> bytes,
    required String filename,
    String? contentType,
    String? currentToken,
  }) async {
    await Future.delayed(const Duration(milliseconds: 120));
    return _db.uploadOwnAvatar(
      bytes: bytes,
      filename: filename,
      contentType: contentType,
    );
  }

  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    await Future.delayed(const Duration(milliseconds: 100));
    _db.changeOwnPassword(
      currentPassword: currentPassword,
      newPassword: newPassword,
    );
  }

  Future<void> logout() async {
    _db.clearCurrentUser();
  }
}
