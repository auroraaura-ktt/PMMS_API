import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pmms_flutter/holidays/holiday_dataset.dart';
import 'package:pmms_flutter/holidays/holiday_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('imports bundled bilingual Myanmar holiday data safely', () async {
    final source = await rootBundle.loadString(HolidayRepository.datasetAsset);
    final dataset = HolidayDataset.fromJson(source);

    expect(dataset.countryNameEn, 'Myanmar');
    expect(dataset.coverageYears, [2026, 2027]);
    expect(dataset.holidays, isNotEmpty);
    expect(dataset.sources, hasLength(3));

    final pending = dataset.holidays
        .where((holiday) => holiday.status == 'pending_date')
        .toList();
    expect(pending, hasLength(2));
    expect(pending.every((holiday) => holiday.startDate == null), isTrue);
    expect(pending.every((holiday) => !holiday.reminderEligible), isTrue);

    final flagged = dataset.holidays
        .where((holiday) => holiday.dataQualityNote != null)
        .toList();
    expect(flagged, hasLength(4));
    expect(flagged.every((holiday) => !holiday.reminderEligible), isTrue);
    expect(
      dataset.sources.any((source) => source.details.containsKey('basis')),
      isTrue,
    );
  });

  test('rejects an invalid holiday date rather than normalizing it', () {
    final dataset = _minimalDataset(startDate: '2026-02-30');

    expect(
      () => HolidayDataset.fromJson(jsonEncode(dataset)),
      throwsA(isA<FormatException>()),
    );
  });

  test('rejects undated non-pending holiday records', () {
    final dataset = _minimalDataset(
      startDate: null,
      endDate: null,
      status: 'published',
    );

    expect(
      () => HolidayDataset.fromJson(jsonEncode(dataset)),
      throwsA(isA<FormatException>()),
    );
  });
}

Map<String, dynamic> _minimalDataset({
  required String? startDate,
  String? endDate = '2026-01-01',
  String status = 'published',
}) => {
  'country_code': 'MM',
  'version': 1,
  'generated_on': '2026-01-01',
  'country_name_en': 'Myanmar',
  'country_name_mm': 'မြန်မာ',
  'timezone': 'Asia/Yangon',
  'coverage_years': [2026],
  'language_fields': ['name_en', 'name_mm'],
  'notes': ['Test dataset'],
  'sources': [
    {
      'year': 2026,
      'publisher': 'Test source',
      'url': 'https://example.org/holidays',
    },
  ],
  'holidays': [
    {
      'id': 'mm-2026-test',
      'year': 2026,
      'start_date': startDate,
      'end_date': endDate,
      'name_en': 'Test holiday',
      'name_mm': 'စမ်းသပ်',
      'status': status,
      'category': 'public_holiday',
      'source_year': 2026,
    },
  ],
};
