import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/app_config.dart';
import '../../features/auth/presentation/auth_providers.dart';
import 'api_exceptions.dart';

/// Provider exposing configured Dio client for backend communication
final dioProvider = Provider<Dio>((ref) {
  final config = ref.watch(appConfigProvider);

  final dio = Dio(
    BaseOptions(
      baseUrl: config.baseUrl,
      connectTimeout: config.connectTimeout,
      receiveTimeout: config.receiveTimeout,
      headers: {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
      },
    ),
  );

  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, handler) {
        final isPublicAuthPath = options.path.contains('/auth/login') ||
            options.path.endsWith('/health');
        final currentUser = ref.read(currentUserProvider);
        if (currentUser != null && currentUser.token.isNotEmpty) {
          options.headers['Authorization'] = 'Bearer ${currentUser.token}';
        } else if (!isPublicAuthPath &&
            !options.headers.containsKey('Authorization')) {
          if (kDebugMode) {
            debugPrint('--> BLOCKED UNAUTHENTICATED ${options.method} ${options.uri}');
          }
          return handler.reject(
            SessionExpiredException.missingToken(options),
            true,
          );
        }
        if (kDebugMode) {
          debugPrint('--> ${options.method} ${options.uri}');
        }
        return handler.next(options);
      },
      onResponse: (response, handler) {
        if (kDebugMode) {
          debugPrint('<-- ${response.statusCode} ${response.requestOptions.uri}');
        }
        return handler.next(response);
      },
      onError: (DioException error, handler) {
        if (kDebugMode) {
          debugPrint('<-- ERROR ${error.response?.statusCode}: ${error.message} (${error.requestOptions.uri})');
        }
        if (error.response?.statusCode == 401) {
          final isLoginRequest = error.requestOptions.path.contains('/auth/login');
          if (!isLoginRequest) {
            final wasAuthenticated = ref.read(currentUserProvider) != null;
            ref.read(currentUserProvider.notifier).state = null;
            final sessionError = SessionExpiredException.fromDioException(error);
            if (wasAuthenticated) {
              notifySessionExpired(sessionError.message);
            }
            return handler.next(sessionError);
          }
        } else if (error.response?.statusCode == 403) {
          final forbiddenError = BranchForbiddenException.fromDioException(error);
          notifyForbiddenAccess(forbiddenError.message);
          return handler.next(forbiddenError);
        }
        return handler.next(error);
      },
    ),
  );

  return dio;
});
