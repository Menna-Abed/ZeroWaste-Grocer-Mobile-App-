import '../models/app_user.dart';

abstract class AuthRepository {
  Future<AppUser> login(String email, String password);
  Future<List<Store>> getStores();
  Future<AppUser> updateProfile({
    String? fullName,
    String? username,
    String? email,
    String? avatarUrl,
    String? currentToken,
  });
  Future<AppUser> uploadAvatar({
    required List<int> bytes,
    required String filename,
    String? contentType,
    String? currentToken,
  });
  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  });
  Future<void> logout() async {}
}
