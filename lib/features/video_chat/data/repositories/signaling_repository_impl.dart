import '../../domain/entities/session.dart';
import '../../domain/repositories/signaling_repository.dart';
import '../datasources/signaling_remote_datasource.dart';

/// Implementasi [SignalingRepository] di atas WebSocket + Dio datasource.
class SignalingRepositoryImpl implements SignalingRepository {
  SignalingRepositoryImpl([SignalingRemoteDataSource? dataSource])
      : _dataSource = dataSource ?? SignalingRemoteDataSource();

  final SignalingRemoteDataSource _dataSource;

  @override
  bool get isConnected => _dataSource.isConnected;

  @override
  void connect({
    required void Function(Map<String, dynamic> message) onMessage,
    required void Function() onClosed,
  }) =>
      _dataSource.connect(onMessage: onMessage, onClosed: onClosed);

  @override
  void join(Filters filters) => _dataSource.send(filters.toJoinMessage());

  @override
  void next() => _dataSource.send({'type': 'next'});

  @override
  void stop() => _dataSource.send({'type': 'stop'});

  @override
  void sendChat(String text) => _dataSource.send({'type': 'chat', 'text': text});

  @override
  void report(String reason) =>
      _dataSource.send({'type': 'report', 'reason': reason});

  @override
  void sendSignal(Map<String, dynamic> data) =>
      _dataSource.send({'type': 'signal', 'data': data});

  @override
  void disconnect() => _dataSource.disconnect();

  @override
  Future<List<Map<String, dynamic>>> fetchIceServers() =>
      SignalingRemoteDataSource.fetchIceServers();
}
