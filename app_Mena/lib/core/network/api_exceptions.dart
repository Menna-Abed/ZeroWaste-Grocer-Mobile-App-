import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../offline/offline_queue_service.dart';
import '../theme/app_colors.dart';

/// Domain-friendly exception representing an HTTP 403 Forbidden authorization error.
class ForbiddenAccessException implements Exception {
  const ForbiddenAccessException([
    this.message = 'Access denied: you are not authorized to access this branch or action.',
  ]);

  factory ForbiddenAccessException.fromDioException(DioException error) {
    return ForbiddenAccessException(extractForbiddenMessage(error));
  }

  final String message;

  @override
  String toString() => message;
}

/// A [DioException] subclass for HTTP 403 branch/role denial that renders a clean
/// user-facing message via [toString] while retaining [DioException] metadata.
class BranchForbiddenException extends DioException implements ForbiddenAccessException {
  BranchForbiddenException({
    required super.requestOptions,
    required String detail,
    super.response,
    super.stackTrace,
  }) : super(
          type: DioExceptionType.badResponse,
          message: detail,
          error: ForbiddenAccessException(detail),
        );

  factory BranchForbiddenException.fromDioException(DioException error) {
    final detail = extractForbiddenMessage(error);
    return BranchForbiddenException(
      requestOptions: error.requestOptions,
      detail: detail,
      response: error.response,
      stackTrace: error.stackTrace,
    );
  }

  factory BranchForbiddenException.forStore(int storeId, {String? path}) {
    final req = RequestOptions(path: path ?? '/stores/$storeId/inventory');
    final detail = 'Access denied: You are not authorized to access branch #$storeId.';
    return BranchForbiddenException(
      requestOptions: req,
      detail: detail,
      response: Response(
        requestOptions: req,
        statusCode: 403,
        data: {'detail': detail},
      ),
    );
  }

  @override
  String get message => super.message ?? const ForbiddenAccessException().message;

  @override
  String toString() => message;
}

/// Extracts a readable error detail string from a 403 [DioException].
String extractForbiddenMessage(DioException error) {
  if (error is BranchForbiddenException) {
    return error.message;
  }
  final data = error.response?.data;
  if (data is Map) {
    final detail = data['detail'] ?? data['message'];
    if (detail is String && detail.trim().isNotEmpty) {
      return detail.trim();
    }
  }
  final msg = error.message;
  if (msg != null && msg.trim().isNotEmpty && !msg.startsWith('This exception was thrown')) {
    return msg.trim();
  }
  return const ForbiddenAccessException().message;
}

/// Domain-friendly [DioException] representing an HTTP 401 Unauthorized / expired session error.
class SessionExpiredException extends DioException {
  SessionExpiredException({
    required super.requestOptions,
    String detail = 'Your session has expired. Please log in again.',
    super.response,
    super.stackTrace,
  }) : super(
          type: DioExceptionType.badResponse,
          message: detail,
        );

  factory SessionExpiredException.missingToken(RequestOptions options) {
    const detail = 'Authentication required. Please log in again.';
    return SessionExpiredException(
      requestOptions: options,
      detail: detail,
      response: Response(
        requestOptions: options,
        statusCode: 401,
        data: {'detail': detail},
      ),
    );
  }

  factory SessionExpiredException.fromDioException(DioException error) {
    if (error is SessionExpiredException) return error;
    final data = error.response?.data;
    String detail = 'Your session has expired. Please log in again.';
    if (data is Map) {
      final serverDetail = data['detail'] ?? data['message'];
      if (serverDetail is String && serverDetail.trim().isNotEmpty) {
        final trimmed = serverDetail.trim();
        if (trimmed.toLowerCase() != 'not authenticated') {
          detail = trimmed;
        }
      }
    }
    return SessionExpiredException(
      requestOptions: error.requestOptions,
      detail: detail,
      response: error.response ??
          Response(
            requestOptions: error.requestOptions,
            statusCode: 401,
            data: {'detail': detail},
          ),
      stackTrace: error.stackTrace,
    );
  }

  @override
  String get message => super.message ?? 'Your session has expired. Please log in again.';

  @override
  String toString() => message;
}

/// Safely displays a non-blocking friendly error banner if UI is mounted.
void _showGlobalErrorBanner(String message) {
  void showBanner() {
    final messenger = rootScaffoldMessengerKey.currentState;
    if (messenger == null || !messenger.mounted) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: AppColors.critical,
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  try {
    final binding = WidgetsBinding.instance;
    if (binding.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      binding.addPostFrameCallback((_) => showBanner());
    } else {
      showBanner();
    }
  } catch (_) {
    // Safe no-op when running pure Dart unit tests without WidgetsBinding.
  }
}

/// Safely displays a non-blocking friendly error banner for 403 errors if UI is mounted.
void notifyForbiddenAccess(String message) => _showGlobalErrorBanner(message);

/// Safely displays a non-blocking friendly error banner for expired/401 sessions if UI is mounted.
void notifySessionExpired(String message) => _showGlobalErrorBanner(message);

/// Returns true if the [DioException] represents an HTTP client rejection (4xx)
/// that should never be buffered into the offline retry queue.
bool isNonRetryableClientError(DioException error) {
  final status = error.response?.statusCode;
  return status != null && status >= 400 && status < 500;
}

/// Executes a remote repository call and maps HTTP 401/403 responses into friendly
/// exceptions so UI error states remain safe and readable.
Future<T> guardApiCall<T>(Future<T> Function() action) async {
  try {
    return await action();
  } on BranchForbiddenException {
    rethrow;
  } on SessionExpiredException {
    rethrow;
  } on DioException catch (e) {
    if (e.response?.statusCode == 403) {
      throw BranchForbiddenException.fromDioException(e);
    }
    if (e.response?.statusCode == 401 &&
        !e.requestOptions.path.contains('/auth/login')) {
      throw SessionExpiredException.fromDioException(e);
    }
    rethrow;
  }
}
