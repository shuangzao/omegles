import '../entities/session.dart';
import '../repositories/signaling_repository.dart';

/// Use case sesi: satu aksi pengguna = satu class kecil di atas repository.
/// ViewModel memanggil use case, bukan repository langsung.
class JoinSession {
  const JoinSession(this._repository);
  final SignalingRepository _repository;
  void call(Filters filters) => _repository.join(filters);
}

class NextPartner {
  const NextPartner(this._repository);
  final SignalingRepository _repository;
  void call() => _repository.next();
}

class StopSession {
  const StopSession(this._repository);
  final SignalingRepository _repository;
  void call() => _repository.stop();
}

class SendChatMessage {
  const SendChatMessage(this._repository);
  final SignalingRepository _repository;
  void call(String text) => _repository.sendChat(text);
}

class ReportPartner {
  const ReportPartner(this._repository);
  final SignalingRepository _repository;
  void call(String reason) => _repository.report(reason);
}

class GetIceServers {
  const GetIceServers(this._repository);
  final SignalingRepository _repository;
  Future<List<Map<String, dynamic>>> call() => _repository.fetchIceServers();
}
