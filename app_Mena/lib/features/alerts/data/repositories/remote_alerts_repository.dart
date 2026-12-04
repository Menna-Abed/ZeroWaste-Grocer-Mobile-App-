import 'package:dio/dio.dart';
import '../../../../core/network/api_exceptions.dart';
import '../../domain/models/spoilage_alert.dart';
import '../../domain/repositories/alerts_repository.dart';
import '../datasources/alerts_remote_datasource.dart';

class RemoteAlertsRepository implements AlertsRepository {
  RemoteAlertsRepository({AlertsRemoteDataSource? remoteDataSource, Dio? dio})
      : _remoteDataSource = remoteDataSource ?? AlertsRemoteDataSource(dio ?? Dio());

  final AlertsRemoteDataSource _remoteDataSource;

  @override
  Future<List<SpoilageAlert>> getAlerts(int storeId) {
    return guardApiCall(() => _remoteDataSource.getAlerts(storeId));
  }

  @override
  Future<void> acceptMarkdown(String alertId) {
    return guardApiCall(() => _remoteDataSource.acceptMarkdown(alertId));
  }

  @override
  Future<void> dismiss(String alertId) {
    return guardApiCall(() => _remoteDataSource.dismiss(alertId));
  }
}
