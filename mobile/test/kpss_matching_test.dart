import 'package:flutter_test/flutter_test.dart';
import 'package:kamuradar/screens/home_feed_screen.dart';
import 'package:kamuradar/data/announcements_catalog.dart';

void main() {
  test('KPSS Score Matching and Eligibility Logic Test', () {
    final catalog = AnnouncementsCatalog.staticCatalog;
    expect(catalog.isNotEmpty, isTrue);

    final sample = catalog.first;
    expect(sample.minKpssScore, isNonNegative);
    expect(sample.isEligibleForKpss(95.0), isTrue);

    // Higher score should qualify for at least as many or more positions
    final eligible70 = catalog.where((c) => c.isEligibleForKpss(70.0)).length;
    final eligible85 = catalog.where((c) => c.isEligibleForKpss(85.0)).length;
    expect(eligible85 >= eligible70, isTrue);
    expect(eligible70 > 0, isTrue);

    // Honesty check: expired archive listings must never be falsely shown as "Açık"
    expect(
      ChannelAlarm.calculateStatus(
        startDateStr: '01.09.2026',
        deadlineDateStr: '15.09.2026',
        referenceDate: DateTime(2026, 12, 28),
      ),
      'Kapalı',
    );
    expect(
      ChannelAlarm.calculateStatus(
        startDateStr: '28.12.2026',
        deadlineDateStr: '11.01.2027',
        referenceDate: DateTime(2026, 12, 28),
      ),
      'Açık',
    );
    expect(
      ChannelAlarm.calculateStatus(
        startDateStr: '13.01.2027',
        deadlineDateStr: '20.01.2027',
        referenceDate: DateTime(2026, 12, 28),
      ),
      'Yakında',
    );

    // Verified guide-controlled items do not falsely fail score match
    final sbbGuide = ChannelAlarm(
      id: 'sbb-test',
      organization: 'Strateji ve Bütçe Başkanlığı',
      title: '38 Uzman Yardımcısı Alımı',
      description: 'Test',
      officialUrl: 'https://kamuilan.sbb.gov.tr',
      kpssStatus: 'İlan Kılavuzunda Belirtilir',
      isVerified: true,
      source: 'kamuilan_sbb',
    );
    expect(sbbGuide.isEligibleForKpss(65.0), isTrue);
  });
}
