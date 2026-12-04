import 'package:zerowaste_grocer/features/auth/domain/models/app_user.dart';
import 'package:zerowaste_grocer/features/auth/domain/repositories/auth_repository.dart';
import '../datasources/auth_mock_datasource.dart';

class MockAuthRepository implements AuthRepository {
  MockAuthRepository({AuthMockDataSource? dataSource})
      : _dataSource = dataSource ?? AuthMockDataSource();

  final AuthMockDataSource _dataSource;

  @override
  Future<AppUser> login(String email, String password) => _dataSource.login(email, password);

  @override
  Future<List<Store>> getStores() => _dataSource.getStores();

  @override
  Future<AppUser> updateProfile({
    String? fullName,
    String? username,
    String? email,
    String? avatarUrl,
    String? currentToken,
  }) =>
      _dataSource.updateProfile(
        fullName: fullName,
        username: username,
        email: email,
        avatarUrl: avatarUrl,
        currentToken: currentToken,
      );

  @override
  Future<AppUser> uploadAvatar({
    required List<int> bytes,
    required String filename,
    String? contentType,
    String? currentToken,
  }) =>
      _dataSource.uploadAvatar(
        bytes: bytes,
        filename: filename,
        contentType: contentType,
        currentToken: currentToken,
      );

  @override
  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) =>
      _dataSource.changePassword(
        currentPassword: currentPassword,
        newPassword: newPassword,
      );

  @override
  Future<void> logout() => _dataSource.logout();
}
