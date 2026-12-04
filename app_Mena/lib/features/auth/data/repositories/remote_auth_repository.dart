import 'package:dio/dio.dart';
import '../../../../core/network/api_exceptions.dart';
import '../../domain/models/app_user.dart';
import '../../domain/repositories/auth_repository.dart';
import '../datasources/auth_remote_datasource.dart';

class RemoteAuthRepository implements AuthRepository {
  RemoteAuthRepository({AuthRemoteDataSource? remoteDataSource, Dio? dio})
      : _remoteDataSource = remoteDataSource ?? AuthRemoteDataSource(dio ?? Dio());

  final AuthRemoteDataSource _remoteDataSource;

  @override
  Future<AppUser> login(String email, String password) {
    return _remoteDataSource.login(email, password);
  }

  @override
  Future<List<Store>> getStores() {
    return _remoteDataSource.getStores();
  }

  @override
  Future<AppUser> updateProfile({
    String? fullName,
    String? username,
    String? email,
    String? avatarUrl,
    String? currentToken,
  }) {
    return _remoteDataSource.updateProfile(
      fullName: fullName,
      username: username,
      email: email,
      avatarUrl: avatarUrl,
      currentToken: currentToken,
    );
  }

  @override
  Future<AppUser> uploadAvatar({
    required List<int> bytes,
    required String filename,
    String? contentType,
    String? currentToken,
  }) {
    return _remoteDataSource.uploadAvatar(
      bytes: bytes,
      filename: filename,
      contentType: contentType,
      currentToken: currentToken,
    );
  }

  @override
  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) =>
      guardApiCall(
        () => _remoteDataSource.changePassword(
          currentPassword: currentPassword,
          newPassword: newPassword,
        ),
      );

  @override
  Future<void> logout() async {
    // Stateless JWT auth; server-side token revocation not required.
  }
}
