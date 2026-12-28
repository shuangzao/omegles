import 'package:flutter_test/flutter_test.dart';
import 'package:omegles/features/video_chat/domain/entities/session.dart';

void main() {
  group('Filters', () {
    test('join payload sesuai protokol server', () {
      const filters = Filters();
      expect(filters.toJoinMessage(), {
        'type': 'join',
        'country': 'ID',
        'gender': 'male',
        'wantCountry': 'any',
        'wantGender': 'any',
      });
    });

    test('wantCountry spesifik diteruskan apa adanya', () {
      const filters = Filters(
        gender: SelfGender.female,
        wantCountry: 'MY',
        wantGender: WantGender.male,
      );
      final message = filters.toJoinMessage();
      expect(message['gender'], 'female');
      expect(message['wantCountry'], 'MY');
      expect(message['wantGender'], 'male');
    });

    test('copyWith hanya mengubah field yang diminta', () {
      const filters = Filters();
      final changed = filters.copyWith(wantCountry: 'SG');
      expect(changed.wantCountry, 'SG');
      expect(changed.country, filters.country);
      expect(changed.gender, filters.gender);
    });
  });

  group('countryName', () {
    test('kode dikenal jadi nama Indonesia', () {
      expect(countryName('ID'), 'Indonesia');
      expect(countryName('my'), 'Malaysia');
    });

    test('ANY dan kosong ditangani', () {
      expect(countryName('ANY'), 'Semua negara');
      expect(countryName(null), 'Tidak diketahui');
      expect(countryName('ZZ'), 'ZZ');
    });
  });

  test('label peer gabung negara dan gender', () {
    const peer = Peer(countryCode: 'ID', gender: SelfGender.female);
    expect(peer.label, 'Indonesia · Perempuan');
  });
}
