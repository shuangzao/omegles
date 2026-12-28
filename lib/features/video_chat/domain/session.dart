/// Domain layer: model sesi video chat murni, tanpa UI/platform.
/// Protokol signaling sama persis dengan server lama (match.mjs).
library;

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

class Filters {
  const Filters({
    this.country = 'ID',
    this.gender = SelfGender.male,
    this.wantCountry = 'ANY',
    this.wantGender = WantGender.any,
  });

  final String country;
  final SelfGender gender;
  final String wantCountry;
  final WantGender wantGender;

  Filters copyWith({
    String? country,
    SelfGender? gender,
    String? wantCountry,
    WantGender? wantGender,
  }) {
    return Filters(
      country: country ?? this.country,
      gender: gender ?? this.gender,
      wantCountry: wantCountry ?? this.wantCountry,
      wantGender: wantGender ?? this.wantGender,
    );
  }

  /// Payload `join` sesuai protokol server.
  Map<String, dynamic> toJoinMessage() => {
        'type': 'join',
        'country': country,
        'gender': gender.name,
        'wantCountry': wantCountry == 'ANY' ? 'any' : wantCountry,
        'wantGender': wantGender.name,
      };

  String get summary =>
      '${countryName(wantCountry)} · Cari ${wantGender.label}';
}

class Peer {
  const Peer({required this.countryCode, this.gender});
  final String countryCode;
  final SelfGender? gender;

  String get label {
    final name = countryName(countryCode);
    return gender == null ? name : '$name · ${gender!.label}';
  }
}

class ChatMessage {
  const ChatMessage({
    required this.text,
    required this.fromMe,
    required this.at,
  });
  final String text;
  final bool fromMe;
  final DateTime at;
}

const reportReasons = <String>[
  'Konten tidak pantas',
  'Pelecehan / kata kasar',
  'Spam atau promosi',
  'Diduga di bawah umur',
  'Lainnya',
];
