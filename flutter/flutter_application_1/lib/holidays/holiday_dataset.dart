import 'dart:convert';

class HolidayDataset {
  HolidayDataset({
    required this.version,
    required this.generatedOn,
    required this.countryNameEn,
    required this.countryNameMm,
    required this.timezone,
    required this.coverageYears,
    required this.languageFields,
    required this.notes,
    required this.sources,
    required this.holidays,
  });

  final String version;
  final String generatedOn;
  final String countryNameEn;
  final String countryNameMm;
  final String timezone;
  final List<int> coverageYears;
  final List<String> languageFields;
  final List<String> notes;
  final List<HolidaySource> sources;
  final List<HolidayData> holidays;

  factory HolidayDataset.fromJson(String source) {
    final decoded = jsonDecode(source);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Holiday dataset must be a JSON object.');
    }
    if (decoded['country_code'] != 'MM') {
      throw const FormatException('Holiday dataset must be for Myanmar (MM).');
    }

    final rawVersion = decoded['version'];
    final generatedOn = decoded['generated_on'];
    final years = decoded['coverage_years'];
    final countryNameEn = decoded['country_name_en'];
    final countryNameMm = decoded['country_name_mm'];
    final timezone = decoded['timezone'];
    final languageFields = decoded['language_fields'];
    final notes = decoded['notes'];
    final rawSources = decoded['sources'];
    final rawHolidays = decoded['holidays'];
    if ((rawVersion is! int && rawVersion is! String) ||
        generatedOn is! String ||
        years is! List ||
        countryNameEn is! String ||
        countryNameMm is! String ||
        timezone is! String ||
        languageFields is! List ||
        notes is! List ||
        rawSources is! List ||
        rawHolidays is! List) {
      throw const FormatException('Holiday dataset metadata is incomplete.');
    }
    final version = rawVersion.toString();
    if (!RegExp(r'^\d+(?:\.\d+)*$').hasMatch(version)) {
      throw const FormatException('Holiday dataset version is invalid.');
    }

    final coverageYears = years.map((year) {
      if (year is! int) {
        throw const FormatException('Coverage years must be integers.');
      }
      return year;
    }).toSet();
    final parsedLanguageFields = languageFields
        .map((field) {
          if (field is! String || field.trim().isEmpty) {
            throw const FormatException('Language fields must be non-empty.');
          }
          return field;
        })
        .toList(growable: false);
    final parsedNotes = notes
        .map((note) {
          if (note is! String || note.trim().isEmpty) {
            throw const FormatException('Dataset notes must be non-empty.');
          }
          return note;
        })
        .toList(growable: false);
    final sources = rawSources
        .map((source) {
          if (source is! Map<String, dynamic>) {
            throw const FormatException(
              'Holiday source must be a JSON object.',
            );
          }
          final year = source['year'];
          final publisher = source['publisher'];
          final url = source['url'];
          if (year is! int ||
              publisher is! String ||
              publisher.trim().isEmpty ||
              url is! String ||
              Uri.tryParse(url)?.scheme != 'https' ||
              Uri.tryParse(url)?.hasAuthority != true) {
            throw const FormatException('Holiday source is invalid.');
          }
          return HolidaySource(
            year: year,
            publisher: publisher,
            url: url,
            details: source,
          );
        })
        .toList(growable: false);

    if (countryNameEn.trim().isEmpty ||
        countryNameMm.trim().isEmpty ||
        timezone.trim().isEmpty ||
        parsedLanguageFields.isEmpty ||
        sources.isEmpty ||
        coverageYears.isEmpty ||
        version == '0') {
      throw const FormatException('Holiday dataset has no sources or years.');
    }

    final sourceByYear = <int, HolidaySource>{};
    for (final item in sources) {
      sourceByYear.putIfAbsent(item.year, () => item);
    }

    final ids = <String>{};
    final holidays = rawHolidays
        .map((holiday) {
          if (holiday is! Map<String, dynamic>) {
            throw const FormatException(
              'Holiday record must be a JSON object.',
            );
          }
          final id = holiday['id'];
          final year = holiday['year'];
          final sourceYear = holiday['source_year'];
          final nameEn = holiday['name_en'];
          final nameMm = holiday['name_mm'];
          final status = holiday['status'];
          final category = holiday['category'];
          final note = holiday['data_quality_note'];
          if (id is! String ||
              id.trim().isEmpty ||
              !ids.add(id) ||
              year is! int ||
              !coverageYears.contains(year) ||
              sourceYear is! int ||
              nameEn is! String ||
              nameEn.trim().isEmpty ||
              nameMm is! String ||
              nameMm.trim().isEmpty ||
              status is! String ||
              status.trim().isEmpty ||
              category is! String ||
              category.trim().isEmpty ||
              (note != null && note is! String)) {
            throw const FormatException(
              'Holiday record is invalid or duplicated.',
            );
          }
          final sourceForYear = sourceByYear[sourceYear];
          if (sourceForYear == null) {
            throw FormatException(
              'Holiday source is missing for year $sourceYear.',
            );
          }

          final startDate = _parseDate(
            holiday['start_date'],
            year,
            'start_date',
          );
          final endDate = _parseDate(holiday['end_date'], year, 'end_date');
          if ((startDate == null) != (endDate == null) ||
              (startDate == null && status != 'pending_date') ||
              (startDate != null && status == 'pending_date') ||
              (startDate != null && endDate!.isBefore(startDate))) {
            throw FormatException('Holiday "$id" has an invalid date range.');
          }

          return HolidayData(
            id: id,
            year: year,
            startDate: startDate,
            endDate: endDate,
            nameEn: nameEn,
            nameMm: nameMm,
            status: status,
            category: category,
            sourceYear: sourceYear,
            sourceUrl: sourceForYear.url,
            dataQualityNote: note is String ? note : null,
          );
        })
        .toList(growable: false);

    if (holidays.isEmpty) {
      throw const FormatException('Holiday dataset has no holiday records.');
    }

    return HolidayDataset(
      version: version,
      generatedOn: generatedOn,
      countryNameEn: countryNameEn,
      countryNameMm: countryNameMm,
      timezone: timezone,
      coverageYears: coverageYears.toList()..sort(),
      languageFields: parsedLanguageFields,
      notes: parsedNotes,
      sources: sources,
      holidays: holidays,
    );
  }

  static DateTime? _parseDate(Object? value, int year, String field) {
    if (value == null) return null;
    if (value is! String || !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) {
      throw FormatException('$field must use YYYY-MM-DD.');
    }
    final parsed = DateTime.tryParse(value);
    if (parsed == null ||
        parsed.year != year ||
        parsed.toIso8601String().substring(0, 10) != value) {
      throw FormatException('$field is not a valid date for $year.');
    }
    return DateTime.utc(parsed.year, parsed.month, parsed.day);
  }
}

class HolidaySource {
  const HolidaySource({
    required this.year,
    required this.publisher,
    required this.url,
    required this.details,
  });

  final int year;
  final String publisher;
  final String url;
  final Map<String, dynamic> details;
}

class HolidayData {
  const HolidayData({
    required this.id,
    required this.year,
    required this.startDate,
    required this.endDate,
    required this.nameEn,
    required this.nameMm,
    required this.status,
    required this.category,
    required this.sourceYear,
    required this.sourceUrl,
    required this.dataQualityNote,
  });

  final String id;
  final int year;
  final DateTime? startDate;
  final DateTime? endDate;
  final String nameEn;
  final String nameMm;
  final String status;
  final String category;
  final int sourceYear;
  final String sourceUrl;
  final String? dataQualityNote;

  bool get reminderEligible =>
      startDate != null &&
      status != 'pending_date' &&
      (dataQualityNote == null || dataQualityNote!.trim().isEmpty);
}
