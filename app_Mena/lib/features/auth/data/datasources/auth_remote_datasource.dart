import 'dart:convert';

import 'package:dio/dio.dart';
import '../../domain/models/app_user.dart';
import '../models/user_model.dart';

class AuthRemoteDataSource {
  const AuthRemoteDataSource(this._dio);

  final Dio _dio;

  AppUser _withResolvedAvatar(AppUser user, {String? currentToken}) {
    var result = user;
    if (result.token.isEmpty && currentToken != null) {
      result = result.copyWith(token: currentToken);
    }
    final rawAvatar = (result.avatarUrl ?? '').trim();
    if (rawAvatar.startsWith('/')) {
      final baseUri = Uri.tryParse(_dio.options.baseUrl);
      if (baseUri != null && baseUri.hasScheme && baseUri.host.isNotEmpty) {
        final origin = Uri(
          scheme: baseUri.scheme,
          host: baseUri.host,
          port: baseUri.hasPort ? baseUri.port : null,
        );
        result = result.copyWith(avatarUrl: origin.resolve(rawAvatar).toString());
      }
    }
    return result;
  }

  Future<AppUser> login(String email, String password) async {
    final response = await _dio.post(
      '/auth/login',
      data: {
        'email': email,
        'password': password,
      },
    );

    final data = response.data as Map<String, dynamic>;
    return _withResolvedAvatar(UserModel.fromJson(data).toDomain());
  }

  Future<List<Store>> getStores() async {
    final response = await _dio.get('/stores');
    final list = response.data as List<dynamic>;
    return list
        .map((item) => StoreModel.fromJson(item as Map<String, dynamic>).toDomain())
        .toList();
  }

  Future<AppUser> updateProfile({
    String? fullName,
    String? username,
    String? email,
    String? avatarUrl,
    String? currentToken,
  }) async {
    final response = await _dio.patch(
      '/auth/profile',
      data: {
        'full_name': ?fullName,
        'username': ?username,
        'email': ?email,
        'avatar_url': ?avatarUrl,
      },
    );
    final data = response.data as Map<String, dynamic>;
    return _withResolvedAvatar(
      UserModel.fromJson(data).toDomain(),
      currentToken: currentToken,
    );
  }

  Future<AppUser> uploadAvatar({
    required List<int> bytes,
    required String filename,
    String? contentType,
    String? currentToken,
  }) async {
    final response = await _dio.post(
      '/auth/profile/avatar',
      data: {
        'filename': filename,
        'content_type': ?contentType,
        'data_base64': base64Encode(bytes),
      },
    );
    final data = response.data as Map<String, dynamic>;
    return _withResolvedAvatar(
      UserModel.fromJson(data).toDomain(),
      currentToken: currentToken,
    );
  }

  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    await _dio.post(
      '/auth/profile/password',
      data: {
        'current_password': currentPassword,
        'new_password': newPassword,
        'confirm_password': newPassword,
      },
    );
  }
}
