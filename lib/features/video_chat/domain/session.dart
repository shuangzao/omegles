/// Domain layer: model sesi video chat murni (Freezed), tanpa UI/platform.
/// Protokol signaling sama persis dengan server (signaling/match.mjs).
library;

import 'package:freezed_annotation/freezed_annotation.dart';

part 'session.freezed.dart';

enum SessionStatus { idle, searching, connected, error }

enum SelfGender {
  male('Laki-laki'),
  female('Perempuan'),
  couple('Couple');

  const SelfGender(this.label);
  final String label;
}

enum WantGender {
  any('Semua'),
  male('Laki-laki'),
  female('Perempuan');

  const WantGender(this.label);
  final String label;
}

class CountryOption {
  const CountryOption(this.code, this.name);
  final String code;
  final String name;
}

const anyCountry = CountryOption('ANY', 'Semua negara');

const countries = <CountryOption>[
  CountryOption('ID', 'Indonesia'),
  CountryOption('MY', 'Malaysia'),
  CountryOption('SG', 'Singapura'),
  CountryOption('TH', 'Thailand'),
  CountryOption('VN', 'Vietnam'),
  CountryOption('PH', 'Filipina'),
  CountryOption('IN', 'India'),
  CountryOption('JP', 'Jepang'),
  CountryOption('KR', 'Korea Selatan'),
  CountryOption('AU', 'Australia'),
  CountryOption('GB', 'Inggris'),
  CountryOption('US', 'Amerika Serikat'),
];

String countryName(String? code) {
  if (code == null || code.isEmpty) return 'Tidak diketahui';
  final normalized = code.trim().toUpperCase();
  if (normalized == anyCountry.code) return anyCountry.name;
  for (final country in countries) {
    if (country.code == normalized) return country.name;
  }
  return normalized;
}

@freezed
abstract class Filters with _$Filters {
  const factory Filters({
    @Default('ID') String country,
    @Default(SelfGender.male) SelfGender gender,
    @Default('ANY') String wantCountry,
    @Default(WantGender.any) WantGender wantGender,
  }) = _Filters;

  const Filters._();

  /// Payload `join` sesuai protokol server.
  Map<String, dynamic> toJoinMessage() => {
        'type': 'join',
        'country': country,
        'gender': gender.name,
        'wantCountry': wantCountry == 'ANY' ? 'any' : wantCountry,
        'wantGender': wantGender.name,
      };

  String get summary => '${countryName(wantCountry)} · Cari ${wantGender.label}';
}

@freezed
abstract class Peer with _$Peer {
  const factory Peer({
    required String countryCode,
    SelfGender? gender,
  }) = _Peer;

  const Peer._();

  String get label {
    final name = countryName(countryCode);
    return gender == null ? name : '$name · ${gender!.label}';
  }
}

@freezed
abstract class ChatMessage with _$ChatMessage {
  const factory ChatMessage({
    required String text,
    required bool fromMe,
    required DateTime at,
  }) = _ChatMessage;
}

/// State UI sesi, dipegang Riverpod Notifier.
@freezed
abstract class VideoChatState with _$VideoChatState {
  const factory VideoChatState({
    @Default(SessionStatus.idle) SessionStatus status,
    @Default(Filters()) Filters filters,
    Peer? peer,
    int? online,
    String? errorMessage,
    String? notice,
    @Default(true) bool micOn,
    @Default(true) bool cameraOn,
    @Default(false) bool chatOpen,
    @Default(0) int unreadChat,
    @Default(<ChatMessage>[]) List<ChatMessage> messages,
    @Default(false) bool hasLocalPreview,
  }) = _VideoChatState;

  const VideoChatState._();

  bool get isBusy =>
      status == SessionStatus.searching || status == SessionStatus.connected;
}

const reportReasons = <String>[
  'Konten tidak pantas',
  'Pelecehan / kata kasar',
  'Spam atau promosi',
  'Diduga di bawah umur',
  'Lainnya',
];
