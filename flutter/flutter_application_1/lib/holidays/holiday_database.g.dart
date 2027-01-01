// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'holiday_database.dart';

// ignore_for_file: type=lint
class $HolidayRecordsTable extends HolidayRecords
    with TableInfo<$HolidayRecordsTable, HolidayRecord> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $HolidayRecordsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _yearMeta = const VerificationMeta('year');
  @override
  late final GeneratedColumn<int> year = GeneratedColumn<int>(
    'year',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _startDateMeta = const VerificationMeta(
    'startDate',
  );
  @override
  late final GeneratedColumn<DateTime> startDate = GeneratedColumn<DateTime>(
    'start_date',
    aliasedName,
    true,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _endDateMeta = const VerificationMeta(
    'endDate',
  );
  @override
  late final GeneratedColumn<DateTime> endDate = GeneratedColumn<DateTime>(
    'end_date',
    aliasedName,
    true,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _nameEnMeta = const VerificationMeta('nameEn');
  @override
  late final GeneratedColumn<String> nameEn = GeneratedColumn<String>(
    'name_en',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _nameMmMeta = const VerificationMeta('nameMm');
  @override
  late final GeneratedColumn<String> nameMm = GeneratedColumn<String>(
    'name_mm',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _statusMeta = const VerificationMeta('status');
  @override
  late final GeneratedColumn<String> status = GeneratedColumn<String>(
    'status',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _categoryMeta = const VerificationMeta(
    'category',
  );
  @override
  late final GeneratedColumn<String> category = GeneratedColumn<String>(
    'category',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _sourceYearMeta = const VerificationMeta(
    'sourceYear',
  );
  @override
  late final GeneratedColumn<int> sourceYear = GeneratedColumn<int>(
    'source_year',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _sourceUrlMeta = const VerificationMeta(
    'sourceUrl',
  );
  @override
  late final GeneratedColumn<String> sourceUrl = GeneratedColumn<String>(
    'source_url',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _dataQualityNoteMeta = const VerificationMeta(
    'dataQualityNote',
  );
  @override
  late final GeneratedColumn<String> dataQualityNote = GeneratedColumn<String>(
    'data_quality_note',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    year,
    startDate,
    endDate,
    nameEn,
    nameMm,
    status,
    category,
    sourceYear,
    sourceUrl,
    dataQualityNote,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'holiday_records';
  @override
  VerificationContext validateIntegrity(
    Insertable<HolidayRecord> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('year')) {
      context.handle(
        _yearMeta,
        year.isAcceptableOrUnknown(data['year']!, _yearMeta),
      );
    } else if (isInserting) {
      context.missing(_yearMeta);
    }
    if (data.containsKey('start_date')) {
      context.handle(
        _startDateMeta,
        startDate.isAcceptableOrUnknown(data['start_date']!, _startDateMeta),
      );
    }
    if (data.containsKey('end_date')) {
      context.handle(
        _endDateMeta,
        endDate.isAcceptableOrUnknown(data['end_date']!, _endDateMeta),
      );
    }
    if (data.containsKey('name_en')) {
      context.handle(
        _nameEnMeta,
        nameEn.isAcceptableOrUnknown(data['name_en']!, _nameEnMeta),
      );
    } else if (isInserting) {
      context.missing(_nameEnMeta);
    }
    if (data.containsKey('name_mm')) {
      context.handle(
        _nameMmMeta,
        nameMm.isAcceptableOrUnknown(data['name_mm']!, _nameMmMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMmMeta);
    }
    if (data.containsKey('status')) {
      context.handle(
        _statusMeta,
        status.isAcceptableOrUnknown(data['status']!, _statusMeta),
      );
    } else if (isInserting) {
      context.missing(_statusMeta);
    }
    if (data.containsKey('category')) {
      context.handle(
        _categoryMeta,
        category.isAcceptableOrUnknown(data['category']!, _categoryMeta),
      );
    } else if (isInserting) {
      context.missing(_categoryMeta);
    }
    if (data.containsKey('source_year')) {
      context.handle(
        _sourceYearMeta,
        sourceYear.isAcceptableOrUnknown(data['source_year']!, _sourceYearMeta),
      );
    } else if (isInserting) {
      context.missing(_sourceYearMeta);
    }
    if (data.containsKey('source_url')) {
      context.handle(
        _sourceUrlMeta,
        sourceUrl.isAcceptableOrUnknown(data['source_url']!, _sourceUrlMeta),
      );
    } else if (isInserting) {
      context.missing(_sourceUrlMeta);
    }
    if (data.containsKey('data_quality_note')) {
      context.handle(
        _dataQualityNoteMeta,
        dataQualityNote.isAcceptableOrUnknown(
          data['data_quality_note']!,
          _dataQualityNoteMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  HolidayRecord map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return HolidayRecord(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      year: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}year'],
      )!,
      startDate: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}start_date'],
      ),
      endDate: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}end_date'],
      ),
      nameEn: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name_en'],
      )!,
      nameMm: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name_mm'],
      )!,
      status: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}status'],
      )!,
      category: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}category'],
      )!,
      sourceYear: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}source_year'],
      )!,
      sourceUrl: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}source_url'],
      )!,
      dataQualityNote: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}data_quality_note'],
      ),
    );
  }

  @override
  $HolidayRecordsTable createAlias(String alias) {
    return $HolidayRecordsTable(attachedDatabase, alias);
  }
}

class HolidayRecord extends DataClass implements Insertable<HolidayRecord> {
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
  const HolidayRecord({
    required this.id,
    required this.year,
    this.startDate,
    this.endDate,
    required this.nameEn,
    required this.nameMm,
    required this.status,
    required this.category,
    required this.sourceYear,
    required this.sourceUrl,
    this.dataQualityNote,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['year'] = Variable<int>(year);
    if (!nullToAbsent || startDate != null) {
      map['start_date'] = Variable<DateTime>(startDate);
    }
    if (!nullToAbsent || endDate != null) {
      map['end_date'] = Variable<DateTime>(endDate);
    }
    map['name_en'] = Variable<String>(nameEn);
    map['name_mm'] = Variable<String>(nameMm);
    map['status'] = Variable<String>(status);
    map['category'] = Variable<String>(category);
    map['source_year'] = Variable<int>(sourceYear);
    map['source_url'] = Variable<String>(sourceUrl);
    if (!nullToAbsent || dataQualityNote != null) {
      map['data_quality_note'] = Variable<String>(dataQualityNote);
    }
    return map;
  }

  HolidayRecordsCompanion toCompanion(bool nullToAbsent) {
    return HolidayRecordsCompanion(
      id: Value(id),
      year: Value(year),
      startDate: startDate == null && nullToAbsent
          ? const Value.absent()
          : Value(startDate),
      endDate: endDate == null && nullToAbsent
          ? const Value.absent()
          : Value(endDate),
      nameEn: Value(nameEn),
      nameMm: Value(nameMm),
      status: Value(status),
      category: Value(category),
      sourceYear: Value(sourceYear),
      sourceUrl: Value(sourceUrl),
      dataQualityNote: dataQualityNote == null && nullToAbsent
          ? const Value.absent()
          : Value(dataQualityNote),
    );
  }

  factory HolidayRecord.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return HolidayRecord(
      id: serializer.fromJson<String>(json['id']),
      year: serializer.fromJson<int>(json['year']),
      startDate: serializer.fromJson<DateTime?>(json['startDate']),
      endDate: serializer.fromJson<DateTime?>(json['endDate']),
      nameEn: serializer.fromJson<String>(json['nameEn']),
      nameMm: serializer.fromJson<String>(json['nameMm']),
      status: serializer.fromJson<String>(json['status']),
      category: serializer.fromJson<String>(json['category']),
      sourceYear: serializer.fromJson<int>(json['sourceYear']),
      sourceUrl: serializer.fromJson<String>(json['sourceUrl']),
      dataQualityNote: serializer.fromJson<String?>(json['dataQualityNote']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'year': serializer.toJson<int>(year),
      'startDate': serializer.toJson<DateTime?>(startDate),
      'endDate': serializer.toJson<DateTime?>(endDate),
      'nameEn': serializer.toJson<String>(nameEn),
      'nameMm': serializer.toJson<String>(nameMm),
      'status': serializer.toJson<String>(status),
      'category': serializer.toJson<String>(category),
      'sourceYear': serializer.toJson<int>(sourceYear),
      'sourceUrl': serializer.toJson<String>(sourceUrl),
      'dataQualityNote': serializer.toJson<String?>(dataQualityNote),
    };
  }

  HolidayRecord copyWith({
    String? id,
    int? year,
    Value<DateTime?> startDate = const Value.absent(),
    Value<DateTime?> endDate = const Value.absent(),
    String? nameEn,
    String? nameMm,
    String? status,
    String? category,
    int? sourceYear,
    String? sourceUrl,
    Value<String?> dataQualityNote = const Value.absent(),
  }) => HolidayRecord(
    id: id ?? this.id,
    year: year ?? this.year,
    startDate: startDate.present ? startDate.value : this.startDate,
    endDate: endDate.present ? endDate.value : this.endDate,
    nameEn: nameEn ?? this.nameEn,
    nameMm: nameMm ?? this.nameMm,
    status: status ?? this.status,
    category: category ?? this.category,
    sourceYear: sourceYear ?? this.sourceYear,
    sourceUrl: sourceUrl ?? this.sourceUrl,
    dataQualityNote: dataQualityNote.present
        ? dataQualityNote.value
        : this.dataQualityNote,
  );
  HolidayRecord copyWithCompanion(HolidayRecordsCompanion data) {
    return HolidayRecord(
      id: data.id.present ? data.id.value : this.id,
      year: data.year.present ? data.year.value : this.year,
      startDate: data.startDate.present ? data.startDate.value : this.startDate,
      endDate: data.endDate.present ? data.endDate.value : this.endDate,
      nameEn: data.nameEn.present ? data.nameEn.value : this.nameEn,
      nameMm: data.nameMm.present ? data.nameMm.value : this.nameMm,
      status: data.status.present ? data.status.value : this.status,
      category: data.category.present ? data.category.value : this.category,
      sourceYear: data.sourceYear.present
          ? data.sourceYear.value
          : this.sourceYear,
      sourceUrl: data.sourceUrl.present ? data.sourceUrl.value : this.sourceUrl,
      dataQualityNote: data.dataQualityNote.present
          ? data.dataQualityNote.value
          : this.dataQualityNote,
    );
  }

  @override
  String toString() {
    return (StringBuffer('HolidayRecord(')
          ..write('id: $id, ')
          ..write('year: $year, ')
          ..write('startDate: $startDate, ')
          ..write('endDate: $endDate, ')
          ..write('nameEn: $nameEn, ')
          ..write('nameMm: $nameMm, ')
          ..write('status: $status, ')
          ..write('category: $category, ')
          ..write('sourceYear: $sourceYear, ')
          ..write('sourceUrl: $sourceUrl, ')
          ..write('dataQualityNote: $dataQualityNote')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    year,
    startDate,
    endDate,
    nameEn,
    nameMm,
    status,
    category,
    sourceYear,
    sourceUrl,
    dataQualityNote,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is HolidayRecord &&
          other.id == this.id &&
          other.year == this.year &&
          other.startDate == this.startDate &&
          other.endDate == this.endDate &&
          other.nameEn == this.nameEn &&
          other.nameMm == this.nameMm &&
          other.status == this.status &&
          other.category == this.category &&
          other.sourceYear == this.sourceYear &&
          other.sourceUrl == this.sourceUrl &&
          other.dataQualityNote == this.dataQualityNote);
}

class HolidayRecordsCompanion extends UpdateCompanion<HolidayRecord> {
  final Value<String> id;
  final Value<int> year;
  final Value<DateTime?> startDate;
  final Value<DateTime?> endDate;
  final Value<String> nameEn;
  final Value<String> nameMm;
  final Value<String> status;
  final Value<String> category;
  final Value<int> sourceYear;
  final Value<String> sourceUrl;
  final Value<String?> dataQualityNote;
  final Value<int> rowid;
  const HolidayRecordsCompanion({
    this.id = const Value.absent(),
    this.year = const Value.absent(),
    this.startDate = const Value.absent(),
    this.endDate = const Value.absent(),
    this.nameEn = const Value.absent(),
    this.nameMm = const Value.absent(),
    this.status = const Value.absent(),
    this.category = const Value.absent(),
    this.sourceYear = const Value.absent(),
    this.sourceUrl = const Value.absent(),
    this.dataQualityNote = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  HolidayRecordsCompanion.insert({
    required String id,
    required int year,
    this.startDate = const Value.absent(),
    this.endDate = const Value.absent(),
    required String nameEn,
    required String nameMm,
    required String status,
    required String category,
    required int sourceYear,
    required String sourceUrl,
    this.dataQualityNote = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       year = Value(year),
       nameEn = Value(nameEn),
       nameMm = Value(nameMm),
       status = Value(status),
       category = Value(category),
       sourceYear = Value(sourceYear),
       sourceUrl = Value(sourceUrl);
  static Insertable<HolidayRecord> custom({
    Expression<String>? id,
    Expression<int>? year,
    Expression<DateTime>? startDate,
    Expression<DateTime>? endDate,
    Expression<String>? nameEn,
    Expression<String>? nameMm,
    Expression<String>? status,
    Expression<String>? category,
    Expression<int>? sourceYear,
    Expression<String>? sourceUrl,
    Expression<String>? dataQualityNote,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (year != null) 'year': year,
      if (startDate != null) 'start_date': startDate,
      if (endDate != null) 'end_date': endDate,
      if (nameEn != null) 'name_en': nameEn,
      if (nameMm != null) 'name_mm': nameMm,
      if (status != null) 'status': status,
      if (category != null) 'category': category,
      if (sourceYear != null) 'source_year': sourceYear,
      if (sourceUrl != null) 'source_url': sourceUrl,
      if (dataQualityNote != null) 'data_quality_note': dataQualityNote,
      if (rowid != null) 'rowid': rowid,
    });
  }

  HolidayRecordsCompanion copyWith({
    Value<String>? id,
    Value<int>? year,
    Value<DateTime?>? startDate,
    Value<DateTime?>? endDate,
    Value<String>? nameEn,
    Value<String>? nameMm,
    Value<String>? status,
    Value<String>? category,
    Value<int>? sourceYear,
    Value<String>? sourceUrl,
    Value<String?>? dataQualityNote,
    Value<int>? rowid,
  }) {
    return HolidayRecordsCompanion(
      id: id ?? this.id,
      year: year ?? this.year,
      startDate: startDate ?? this.startDate,
      endDate: endDate ?? this.endDate,
      nameEn: nameEn ?? this.nameEn,
      nameMm: nameMm ?? this.nameMm,
      status: status ?? this.status,
      category: category ?? this.category,
      sourceYear: sourceYear ?? this.sourceYear,
      sourceUrl: sourceUrl ?? this.sourceUrl,
      dataQualityNote: dataQualityNote ?? this.dataQualityNote,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (year.present) {
      map['year'] = Variable<int>(year.value);
    }
    if (startDate.present) {
      map['start_date'] = Variable<DateTime>(startDate.value);
    }
    if (endDate.present) {
      map['end_date'] = Variable<DateTime>(endDate.value);
    }
    if (nameEn.present) {
      map['name_en'] = Variable<String>(nameEn.value);
    }
    if (nameMm.present) {
      map['name_mm'] = Variable<String>(nameMm.value);
    }
    if (status.present) {
      map['status'] = Variable<String>(status.value);
    }
    if (category.present) {
      map['category'] = Variable<String>(category.value);
    }
    if (sourceYear.present) {
      map['source_year'] = Variable<int>(sourceYear.value);
    }
    if (sourceUrl.present) {
      map['source_url'] = Variable<String>(sourceUrl.value);
    }
    if (dataQualityNote.present) {
      map['data_quality_note'] = Variable<String>(dataQualityNote.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('HolidayRecordsCompanion(')
          ..write('id: $id, ')
          ..write('year: $year, ')
          ..write('startDate: $startDate, ')
          ..write('endDate: $endDate, ')
          ..write('nameEn: $nameEn, ')
          ..write('nameMm: $nameMm, ')
          ..write('status: $status, ')
          ..write('category: $category, ')
          ..write('sourceYear: $sourceYear, ')
          ..write('sourceUrl: $sourceUrl, ')
          ..write('dataQualityNote: $dataQualityNote, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $HolidaySettingsTable extends HolidaySettings
    with TableInfo<$HolidaySettingsTable, HolidaySetting> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $HolidaySettingsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(1),
  );
  static const VerificationMeta _remindersEnabledMeta = const VerificationMeta(
    'remindersEnabled',
  );
  @override
  late final GeneratedColumn<bool> remindersEnabled = GeneratedColumn<bool>(
    'reminders_enabled',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("reminders_enabled" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _reminderDaysBeforeMeta =
      const VerificationMeta('reminderDaysBefore');
  @override
  late final GeneratedColumn<int> reminderDaysBefore = GeneratedColumn<int>(
    'reminder_days_before',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(1),
  );
  static const VerificationMeta _reminderHourMeta = const VerificationMeta(
    'reminderHour',
  );
  @override
  late final GeneratedColumn<int> reminderHour = GeneratedColumn<int>(
    'reminder_hour',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(9),
  );
  static const VerificationMeta _reminderMinuteMeta = const VerificationMeta(
    'reminderMinute',
  );
  @override
  late final GeneratedColumn<int> reminderMinute = GeneratedColumn<int>(
    'reminder_minute',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    remindersEnabled,
    reminderDaysBefore,
    reminderHour,
    reminderMinute,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'holiday_settings';
  @override
  VerificationContext validateIntegrity(
    Insertable<HolidaySetting> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('reminders_enabled')) {
      context.handle(
        _remindersEnabledMeta,
        remindersEnabled.isAcceptableOrUnknown(
          data['reminders_enabled']!,
          _remindersEnabledMeta,
        ),
      );
    }
    if (data.containsKey('reminder_days_before')) {
      context.handle(
        _reminderDaysBeforeMeta,
        reminderDaysBefore.isAcceptableOrUnknown(
          data['reminder_days_before']!,
          _reminderDaysBeforeMeta,
        ),
      );
    }
    if (data.containsKey('reminder_hour')) {
      context.handle(
        _reminderHourMeta,
        reminderHour.isAcceptableOrUnknown(
          data['reminder_hour']!,
          _reminderHourMeta,
        ),
      );
    }
    if (data.containsKey('reminder_minute')) {
      context.handle(
        _reminderMinuteMeta,
        reminderMinute.isAcceptableOrUnknown(
          data['reminder_minute']!,
          _reminderMinuteMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  HolidaySetting map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return HolidaySetting(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      remindersEnabled: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}reminders_enabled'],
      )!,
      reminderDaysBefore: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}reminder_days_before'],
      )!,
      reminderHour: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}reminder_hour'],
      )!,
      reminderMinute: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}reminder_minute'],
      )!,
    );
  }

  @override
  $HolidaySettingsTable createAlias(String alias) {
    return $HolidaySettingsTable(attachedDatabase, alias);
  }
}

class HolidaySetting extends DataClass implements Insertable<HolidaySetting> {
  final int id;
  final bool remindersEnabled;
  final int reminderDaysBefore;
  final int reminderHour;
  final int reminderMinute;
  const HolidaySetting({
    required this.id,
    required this.remindersEnabled,
    required this.reminderDaysBefore,
    required this.reminderHour,
    required this.reminderMinute,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['reminders_enabled'] = Variable<bool>(remindersEnabled);
    map['reminder_days_before'] = Variable<int>(reminderDaysBefore);
    map['reminder_hour'] = Variable<int>(reminderHour);
    map['reminder_minute'] = Variable<int>(reminderMinute);
    return map;
  }

  HolidaySettingsCompanion toCompanion(bool nullToAbsent) {
    return HolidaySettingsCompanion(
      id: Value(id),
      remindersEnabled: Value(remindersEnabled),
      reminderDaysBefore: Value(reminderDaysBefore),
      reminderHour: Value(reminderHour),
      reminderMinute: Value(reminderMinute),
    );
  }

  factory HolidaySetting.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return HolidaySetting(
      id: serializer.fromJson<int>(json['id']),
      remindersEnabled: serializer.fromJson<bool>(json['remindersEnabled']),
      reminderDaysBefore: serializer.fromJson<int>(json['reminderDaysBefore']),
      reminderHour: serializer.fromJson<int>(json['reminderHour']),
      reminderMinute: serializer.fromJson<int>(json['reminderMinute']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'remindersEnabled': serializer.toJson<bool>(remindersEnabled),
      'reminderDaysBefore': serializer.toJson<int>(reminderDaysBefore),
      'reminderHour': serializer.toJson<int>(reminderHour),
      'reminderMinute': serializer.toJson<int>(reminderMinute),
    };
  }

  HolidaySetting copyWith({
    int? id,
    bool? remindersEnabled,
    int? reminderDaysBefore,
    int? reminderHour,
    int? reminderMinute,
  }) => HolidaySetting(
    id: id ?? this.id,
    remindersEnabled: remindersEnabled ?? this.remindersEnabled,
    reminderDaysBefore: reminderDaysBefore ?? this.reminderDaysBefore,
    reminderHour: reminderHour ?? this.reminderHour,
    reminderMinute: reminderMinute ?? this.reminderMinute,
  );
  HolidaySetting copyWithCompanion(HolidaySettingsCompanion data) {
    return HolidaySetting(
      id: data.id.present ? data.id.value : this.id,
      remindersEnabled: data.remindersEnabled.present
          ? data.remindersEnabled.value
          : this.remindersEnabled,
      reminderDaysBefore: data.reminderDaysBefore.present
          ? data.reminderDaysBefore.value
          : this.reminderDaysBefore,
      reminderHour: data.reminderHour.present
          ? data.reminderHour.value
          : this.reminderHour,
      reminderMinute: data.reminderMinute.present
          ? data.reminderMinute.value
          : this.reminderMinute,
    );
  }

  @override
  String toString() {
    return (StringBuffer('HolidaySetting(')
          ..write('id: $id, ')
          ..write('remindersEnabled: $remindersEnabled, ')
          ..write('reminderDaysBefore: $reminderDaysBefore, ')
          ..write('reminderHour: $reminderHour, ')
          ..write('reminderMinute: $reminderMinute')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    remindersEnabled,
    reminderDaysBefore,
    reminderHour,
    reminderMinute,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is HolidaySetting &&
          other.id == this.id &&
          other.remindersEnabled == this.remindersEnabled &&
          other.reminderDaysBefore == this.reminderDaysBefore &&
          other.reminderHour == this.reminderHour &&
          other.reminderMinute == this.reminderMinute);
}

class HolidaySettingsCompanion extends UpdateCompanion<HolidaySetting> {
  final Value<int> id;
  final Value<bool> remindersEnabled;
  final Value<int> reminderDaysBefore;
  final Value<int> reminderHour;
  final Value<int> reminderMinute;
  const HolidaySettingsCompanion({
    this.id = const Value.absent(),
    this.remindersEnabled = const Value.absent(),
    this.reminderDaysBefore = const Value.absent(),
    this.reminderHour = const Value.absent(),
    this.reminderMinute = const Value.absent(),
  });
  HolidaySettingsCompanion.insert({
    this.id = const Value.absent(),
    this.remindersEnabled = const Value.absent(),
    this.reminderDaysBefore = const Value.absent(),
    this.reminderHour = const Value.absent(),
    this.reminderMinute = const Value.absent(),
  });
  static Insertable<HolidaySetting> custom({
    Expression<int>? id,
    Expression<bool>? remindersEnabled,
    Expression<int>? reminderDaysBefore,
    Expression<int>? reminderHour,
    Expression<int>? reminderMinute,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (remindersEnabled != null) 'reminders_enabled': remindersEnabled,
      if (reminderDaysBefore != null)
        'reminder_days_before': reminderDaysBefore,
      if (reminderHour != null) 'reminder_hour': reminderHour,
      if (reminderMinute != null) 'reminder_minute': reminderMinute,
    });
  }

  HolidaySettingsCompanion copyWith({
    Value<int>? id,
    Value<bool>? remindersEnabled,
    Value<int>? reminderDaysBefore,
    Value<int>? reminderHour,
    Value<int>? reminderMinute,
  }) {
    return HolidaySettingsCompanion(
      id: id ?? this.id,
      remindersEnabled: remindersEnabled ?? this.remindersEnabled,
      reminderDaysBefore: reminderDaysBefore ?? this.reminderDaysBefore,
      reminderHour: reminderHour ?? this.reminderHour,
      reminderMinute: reminderMinute ?? this.reminderMinute,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (remindersEnabled.present) {
      map['reminders_enabled'] = Variable<bool>(remindersEnabled.value);
    }
    if (reminderDaysBefore.present) {
      map['reminder_days_before'] = Variable<int>(reminderDaysBefore.value);
    }
    if (reminderHour.present) {
      map['reminder_hour'] = Variable<int>(reminderHour.value);
    }
    if (reminderMinute.present) {
      map['reminder_minute'] = Variable<int>(reminderMinute.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('HolidaySettingsCompanion(')
          ..write('id: $id, ')
          ..write('remindersEnabled: $remindersEnabled, ')
          ..write('reminderDaysBefore: $reminderDaysBefore, ')
          ..write('reminderHour: $reminderHour, ')
          ..write('reminderMinute: $reminderMinute')
          ..write(')'))
        .toString();
  }
}

class $HolidayMetadataTable extends HolidayMetadata
    with TableInfo<$HolidayMetadataTable, HolidayMetadataData> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $HolidayMetadataTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _keyMeta = const VerificationMeta('key');
  @override
  late final GeneratedColumn<String> key = GeneratedColumn<String>(
    'key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _valueMeta = const VerificationMeta('value');
  @override
  late final GeneratedColumn<String> value = GeneratedColumn<String>(
    'value',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [key, value];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'holiday_metadata';
  @override
  VerificationContext validateIntegrity(
    Insertable<HolidayMetadataData> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('key')) {
      context.handle(
        _keyMeta,
        key.isAcceptableOrUnknown(data['key']!, _keyMeta),
      );
    } else if (isInserting) {
      context.missing(_keyMeta);
    }
    if (data.containsKey('value')) {
      context.handle(
        _valueMeta,
        value.isAcceptableOrUnknown(data['value']!, _valueMeta),
      );
    } else if (isInserting) {
      context.missing(_valueMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {key};
  @override
  HolidayMetadataData map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return HolidayMetadataData(
      key: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}key'],
      )!,
      value: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}value'],
      )!,
    );
  }

  @override
  $HolidayMetadataTable createAlias(String alias) {
    return $HolidayMetadataTable(attachedDatabase, alias);
  }
}

class HolidayMetadataData extends DataClass
    implements Insertable<HolidayMetadataData> {
  final String key;
  final String value;
  const HolidayMetadataData({required this.key, required this.value});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['key'] = Variable<String>(key);
    map['value'] = Variable<String>(value);
    return map;
  }

  HolidayMetadataCompanion toCompanion(bool nullToAbsent) {
    return HolidayMetadataCompanion(key: Value(key), value: Value(value));
  }

  factory HolidayMetadataData.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return HolidayMetadataData(
      key: serializer.fromJson<String>(json['key']),
      value: serializer.fromJson<String>(json['value']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'key': serializer.toJson<String>(key),
      'value': serializer.toJson<String>(value),
    };
  }

  HolidayMetadataData copyWith({String? key, String? value}) =>
      HolidayMetadataData(key: key ?? this.key, value: value ?? this.value);
  HolidayMetadataData copyWithCompanion(HolidayMetadataCompanion data) {
    return HolidayMetadataData(
      key: data.key.present ? data.key.value : this.key,
      value: data.value.present ? data.value.value : this.value,
    );
  }

  @override
  String toString() {
    return (StringBuffer('HolidayMetadataData(')
          ..write('key: $key, ')
          ..write('value: $value')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(key, value);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is HolidayMetadataData &&
          other.key == this.key &&
          other.value == this.value);
}

class HolidayMetadataCompanion extends UpdateCompanion<HolidayMetadataData> {
  final Value<String> key;
  final Value<String> value;
  final Value<int> rowid;
  const HolidayMetadataCompanion({
    this.key = const Value.absent(),
    this.value = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  HolidayMetadataCompanion.insert({
    required String key,
    required String value,
    this.rowid = const Value.absent(),
  }) : key = Value(key),
       value = Value(value);
  static Insertable<HolidayMetadataData> custom({
    Expression<String>? key,
    Expression<String>? value,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (key != null) 'key': key,
      if (value != null) 'value': value,
      if (rowid != null) 'rowid': rowid,
    });
  }

  HolidayMetadataCompanion copyWith({
    Value<String>? key,
    Value<String>? value,
    Value<int>? rowid,
  }) {
    return HolidayMetadataCompanion(
      key: key ?? this.key,
      value: value ?? this.value,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (key.present) {
      map['key'] = Variable<String>(key.value);
    }
    if (value.present) {
      map['value'] = Variable<String>(value.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('HolidayMetadataCompanion(')
          ..write('key: $key, ')
          ..write('value: $value, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

abstract class _$HolidayDatabase extends GeneratedDatabase {
  _$HolidayDatabase(QueryExecutor e) : super(e);
  $HolidayDatabaseManager get managers => $HolidayDatabaseManager(this);
  late final $HolidayRecordsTable holidayRecords = $HolidayRecordsTable(this);
  late final $HolidaySettingsTable holidaySettings = $HolidaySettingsTable(
    this,
  );
  late final $HolidayMetadataTable holidayMetadata = $HolidayMetadataTable(
    this,
  );
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    holidayRecords,
    holidaySettings,
    holidayMetadata,
  ];
}

typedef $$HolidayRecordsTableCreateCompanionBuilder =
    HolidayRecordsCompanion Function({
      required String id,
      required int year,
      Value<DateTime?> startDate,
      Value<DateTime?> endDate,
      required String nameEn,
      required String nameMm,
      required String status,
      required String category,
      required int sourceYear,
      required String sourceUrl,
      Value<String?> dataQualityNote,
      Value<int> rowid,
    });
typedef $$HolidayRecordsTableUpdateCompanionBuilder =
    HolidayRecordsCompanion Function({
      Value<String> id,
      Value<int> year,
      Value<DateTime?> startDate,
      Value<DateTime?> endDate,
      Value<String> nameEn,
      Value<String> nameMm,
      Value<String> status,
      Value<String> category,
      Value<int> sourceYear,
      Value<String> sourceUrl,
      Value<String?> dataQualityNote,
      Value<int> rowid,
    });

class $$HolidayRecordsTableFilterComposer
    extends Composer<_$HolidayDatabase, $HolidayRecordsTable> {
  $$HolidayRecordsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get year => $composableBuilder(
    column: $table.year,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get startDate => $composableBuilder(
    column: $table.startDate,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get endDate => $composableBuilder(
    column: $table.endDate,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get nameEn => $composableBuilder(
    column: $table.nameEn,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get nameMm => $composableBuilder(
    column: $table.nameMm,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get category => $composableBuilder(
    column: $table.category,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get sourceYear => $composableBuilder(
    column: $table.sourceYear,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get sourceUrl => $composableBuilder(
    column: $table.sourceUrl,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get dataQualityNote => $composableBuilder(
    column: $table.dataQualityNote,
    builder: (column) => ColumnFilters(column),
  );
}

class $$HolidayRecordsTableOrderingComposer
    extends Composer<_$HolidayDatabase, $HolidayRecordsTable> {
  $$HolidayRecordsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get year => $composableBuilder(
    column: $table.year,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get startDate => $composableBuilder(
    column: $table.startDate,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get endDate => $composableBuilder(
    column: $table.endDate,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get nameEn => $composableBuilder(
    column: $table.nameEn,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get nameMm => $composableBuilder(
    column: $table.nameMm,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get category => $composableBuilder(
    column: $table.category,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get sourceYear => $composableBuilder(
    column: $table.sourceYear,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get sourceUrl => $composableBuilder(
    column: $table.sourceUrl,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get dataQualityNote => $composableBuilder(
    column: $table.dataQualityNote,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$HolidayRecordsTableAnnotationComposer
    extends Composer<_$HolidayDatabase, $HolidayRecordsTable> {
  $$HolidayRecordsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<int> get year =>
      $composableBuilder(column: $table.year, builder: (column) => column);

  GeneratedColumn<DateTime> get startDate =>
      $composableBuilder(column: $table.startDate, builder: (column) => column);

  GeneratedColumn<DateTime> get endDate =>
      $composableBuilder(column: $table.endDate, builder: (column) => column);

  GeneratedColumn<String> get nameEn =>
      $composableBuilder(column: $table.nameEn, builder: (column) => column);

  GeneratedColumn<String> get nameMm =>
      $composableBuilder(column: $table.nameMm, builder: (column) => column);

  GeneratedColumn<String> get status =>
      $composableBuilder(column: $table.status, builder: (column) => column);

  GeneratedColumn<String> get category =>
      $composableBuilder(column: $table.category, builder: (column) => column);

  GeneratedColumn<int> get sourceYear => $composableBuilder(
    column: $table.sourceYear,
    builder: (column) => column,
  );

  GeneratedColumn<String> get sourceUrl =>
      $composableBuilder(column: $table.sourceUrl, builder: (column) => column);

  GeneratedColumn<String> get dataQualityNote => $composableBuilder(
    column: $table.dataQualityNote,
    builder: (column) => column,
  );
}

class $$HolidayRecordsTableTableManager
    extends
        RootTableManager<
          _$HolidayDatabase,
          $HolidayRecordsTable,
          HolidayRecord,
          $$HolidayRecordsTableFilterComposer,
          $$HolidayRecordsTableOrderingComposer,
          $$HolidayRecordsTableAnnotationComposer,
          $$HolidayRecordsTableCreateCompanionBuilder,
          $$HolidayRecordsTableUpdateCompanionBuilder,
          (
            HolidayRecord,
            BaseReferences<
              _$HolidayDatabase,
              $HolidayRecordsTable,
              HolidayRecord
            >,
          ),
          HolidayRecord,
          PrefetchHooks Function()
        > {
  $$HolidayRecordsTableTableManager(
    _$HolidayDatabase db,
    $HolidayRecordsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$HolidayRecordsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$HolidayRecordsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$HolidayRecordsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<int> year = const Value.absent(),
                Value<DateTime?> startDate = const Value.absent(),
                Value<DateTime?> endDate = const Value.absent(),
                Value<String> nameEn = const Value.absent(),
                Value<String> nameMm = const Value.absent(),
                Value<String> status = const Value.absent(),
                Value<String> category = const Value.absent(),
                Value<int> sourceYear = const Value.absent(),
                Value<String> sourceUrl = const Value.absent(),
                Value<String?> dataQualityNote = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => HolidayRecordsCompanion(
                id: id,
                year: year,
                startDate: startDate,
                endDate: endDate,
                nameEn: nameEn,
                nameMm: nameMm,
                status: status,
                category: category,
                sourceYear: sourceYear,
                sourceUrl: sourceUrl,
                dataQualityNote: dataQualityNote,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required int year,
                Value<DateTime?> startDate = const Value.absent(),
                Value<DateTime?> endDate = const Value.absent(),
                required String nameEn,
                required String nameMm,
                required String status,
                required String category,
                required int sourceYear,
                required String sourceUrl,
                Value<String?> dataQualityNote = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => HolidayRecordsCompanion.insert(
                id: id,
                year: year,
                startDate: startDate,
                endDate: endDate,
                nameEn: nameEn,
                nameMm: nameMm,
                status: status,
                category: category,
                sourceYear: sourceYear,
                sourceUrl: sourceUrl,
                dataQualityNote: dataQualityNote,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$HolidayRecordsTable, HolidayRecord>(table),
                  BaseReferences<
                    _$HolidayDatabase,
                    $HolidayRecordsTable,
                    HolidayRecord
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$HolidayRecordsTableProcessedTableManager =
    ProcessedTableManager<
      _$HolidayDatabase,
      $HolidayRecordsTable,
      HolidayRecord,
      $$HolidayRecordsTableFilterComposer,
      $$HolidayRecordsTableOrderingComposer,
      $$HolidayRecordsTableAnnotationComposer,
      $$HolidayRecordsTableCreateCompanionBuilder,
      $$HolidayRecordsTableUpdateCompanionBuilder,
      (
        HolidayRecord,
        BaseReferences<_$HolidayDatabase, $HolidayRecordsTable, HolidayRecord>,
      ),
      HolidayRecord,
      PrefetchHooks Function()
    >;
typedef $$HolidaySettingsTableCreateCompanionBuilder =
    HolidaySettingsCompanion Function({
      Value<int> id,
      Value<bool> remindersEnabled,
      Value<int> reminderDaysBefore,
      Value<int> reminderHour,
      Value<int> reminderMinute,
    });
typedef $$HolidaySettingsTableUpdateCompanionBuilder =
    HolidaySettingsCompanion Function({
      Value<int> id,
      Value<bool> remindersEnabled,
      Value<int> reminderDaysBefore,
      Value<int> reminderHour,
      Value<int> reminderMinute,
    });

class $$HolidaySettingsTableFilterComposer
    extends Composer<_$HolidayDatabase, $HolidaySettingsTable> {
  $$HolidaySettingsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get remindersEnabled => $composableBuilder(
    column: $table.remindersEnabled,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get reminderDaysBefore => $composableBuilder(
    column: $table.reminderDaysBefore,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get reminderHour => $composableBuilder(
    column: $table.reminderHour,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get reminderMinute => $composableBuilder(
    column: $table.reminderMinute,
    builder: (column) => ColumnFilters(column),
  );
}

class $$HolidaySettingsTableOrderingComposer
    extends Composer<_$HolidayDatabase, $HolidaySettingsTable> {
  $$HolidaySettingsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get remindersEnabled => $composableBuilder(
    column: $table.remindersEnabled,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get reminderDaysBefore => $composableBuilder(
    column: $table.reminderDaysBefore,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get reminderHour => $composableBuilder(
    column: $table.reminderHour,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get reminderMinute => $composableBuilder(
    column: $table.reminderMinute,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$HolidaySettingsTableAnnotationComposer
    extends Composer<_$HolidayDatabase, $HolidaySettingsTable> {
  $$HolidaySettingsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<bool> get remindersEnabled => $composableBuilder(
    column: $table.remindersEnabled,
    builder: (column) => column,
  );

  GeneratedColumn<int> get reminderDaysBefore => $composableBuilder(
    column: $table.reminderDaysBefore,
    builder: (column) => column,
  );

  GeneratedColumn<int> get reminderHour => $composableBuilder(
    column: $table.reminderHour,
    builder: (column) => column,
  );

  GeneratedColumn<int> get reminderMinute => $composableBuilder(
    column: $table.reminderMinute,
    builder: (column) => column,
  );
}

class $$HolidaySettingsTableTableManager
    extends
        RootTableManager<
          _$HolidayDatabase,
          $HolidaySettingsTable,
          HolidaySetting,
          $$HolidaySettingsTableFilterComposer,
          $$HolidaySettingsTableOrderingComposer,
          $$HolidaySettingsTableAnnotationComposer,
          $$HolidaySettingsTableCreateCompanionBuilder,
          $$HolidaySettingsTableUpdateCompanionBuilder,
          (
            HolidaySetting,
            BaseReferences<
              _$HolidayDatabase,
              $HolidaySettingsTable,
              HolidaySetting
            >,
          ),
          HolidaySetting,
          PrefetchHooks Function()
        > {
  $$HolidaySettingsTableTableManager(
    _$HolidayDatabase db,
    $HolidaySettingsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$HolidaySettingsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$HolidaySettingsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$HolidaySettingsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<bool> remindersEnabled = const Value.absent(),
                Value<int> reminderDaysBefore = const Value.absent(),
                Value<int> reminderHour = const Value.absent(),
                Value<int> reminderMinute = const Value.absent(),
              }) => HolidaySettingsCompanion(
                id: id,
                remindersEnabled: remindersEnabled,
                reminderDaysBefore: reminderDaysBefore,
                reminderHour: reminderHour,
                reminderMinute: reminderMinute,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<bool> remindersEnabled = const Value.absent(),
                Value<int> reminderDaysBefore = const Value.absent(),
                Value<int> reminderHour = const Value.absent(),
                Value<int> reminderMinute = const Value.absent(),
              }) => HolidaySettingsCompanion.insert(
                id: id,
                remindersEnabled: remindersEnabled,
                reminderDaysBefore: reminderDaysBefore,
                reminderHour: reminderHour,
                reminderMinute: reminderMinute,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$HolidaySettingsTable, HolidaySetting>(table),
                  BaseReferences<
                    _$HolidayDatabase,
                    $HolidaySettingsTable,
                    HolidaySetting
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$HolidaySettingsTableProcessedTableManager =
    ProcessedTableManager<
      _$HolidayDatabase,
      $HolidaySettingsTable,
      HolidaySetting,
      $$HolidaySettingsTableFilterComposer,
      $$HolidaySettingsTableOrderingComposer,
      $$HolidaySettingsTableAnnotationComposer,
      $$HolidaySettingsTableCreateCompanionBuilder,
      $$HolidaySettingsTableUpdateCompanionBuilder,
      (
        HolidaySetting,
        BaseReferences<
          _$HolidayDatabase,
          $HolidaySettingsTable,
          HolidaySetting
        >,
      ),
      HolidaySetting,
      PrefetchHooks Function()
    >;
typedef $$HolidayMetadataTableCreateCompanionBuilder =
    HolidayMetadataCompanion Function({
      required String key,
      required String value,
      Value<int> rowid,
    });
typedef $$HolidayMetadataTableUpdateCompanionBuilder =
    HolidayMetadataCompanion Function({
      Value<String> key,
      Value<String> value,
      Value<int> rowid,
    });

class $$HolidayMetadataTableFilterComposer
    extends Composer<_$HolidayDatabase, $HolidayMetadataTable> {
  $$HolidayMetadataTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get key => $composableBuilder(
    column: $table.key,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get value => $composableBuilder(
    column: $table.value,
    builder: (column) => ColumnFilters(column),
  );
}

class $$HolidayMetadataTableOrderingComposer
    extends Composer<_$HolidayDatabase, $HolidayMetadataTable> {
  $$HolidayMetadataTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get key => $composableBuilder(
    column: $table.key,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get value => $composableBuilder(
    column: $table.value,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$HolidayMetadataTableAnnotationComposer
    extends Composer<_$HolidayDatabase, $HolidayMetadataTable> {
  $$HolidayMetadataTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get key =>
      $composableBuilder(column: $table.key, builder: (column) => column);

  GeneratedColumn<String> get value =>
      $composableBuilder(column: $table.value, builder: (column) => column);
}

class $$HolidayMetadataTableTableManager
    extends
        RootTableManager<
          _$HolidayDatabase,
          $HolidayMetadataTable,
          HolidayMetadataData,
          $$HolidayMetadataTableFilterComposer,
          $$HolidayMetadataTableOrderingComposer,
          $$HolidayMetadataTableAnnotationComposer,
          $$HolidayMetadataTableCreateCompanionBuilder,
          $$HolidayMetadataTableUpdateCompanionBuilder,
          (
            HolidayMetadataData,
            BaseReferences<
              _$HolidayDatabase,
              $HolidayMetadataTable,
              HolidayMetadataData
            >,
          ),
          HolidayMetadataData,
          PrefetchHooks Function()
        > {
  $$HolidayMetadataTableTableManager(
    _$HolidayDatabase db,
    $HolidayMetadataTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$HolidayMetadataTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$HolidayMetadataTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$HolidayMetadataTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> key = const Value.absent(),
            Value<String> value = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) => HolidayMetadataCompanion(key: key, value: value, rowid: rowid),
          createCompanionCallback:
              ({
                required String key,
                required String value,
                Value<int> rowid = const Value.absent(),
              }) => HolidayMetadataCompanion.insert(
                key: key,
                value: value,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$HolidayMetadataTable, HolidayMetadataData>(
                    table,
                  ),
                  BaseReferences<
                    _$HolidayDatabase,
                    $HolidayMetadataTable,
                    HolidayMetadataData
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$HolidayMetadataTableProcessedTableManager =
    ProcessedTableManager<
      _$HolidayDatabase,
      $HolidayMetadataTable,
      HolidayMetadataData,
      $$HolidayMetadataTableFilterComposer,
      $$HolidayMetadataTableOrderingComposer,
      $$HolidayMetadataTableAnnotationComposer,
      $$HolidayMetadataTableCreateCompanionBuilder,
      $$HolidayMetadataTableUpdateCompanionBuilder,
      (
        HolidayMetadataData,
        BaseReferences<
          _$HolidayDatabase,
          $HolidayMetadataTable,
          HolidayMetadataData
        >,
      ),
      HolidayMetadataData,
      PrefetchHooks Function()
    >;

class $HolidayDatabaseManager {
  final _$HolidayDatabase _db;
  $HolidayDatabaseManager(this._db);
  $$HolidayRecordsTableTableManager get holidayRecords =>
      $$HolidayRecordsTableTableManager(_db, _db.holidayRecords);
  $$HolidaySettingsTableTableManager get holidaySettings =>
      $$HolidaySettingsTableTableManager(_db, _db.holidaySettings);
  $$HolidayMetadataTableTableManager get holidayMetadata =>
      $$HolidayMetadataTableTableManager(_db, _db.holidayMetadata);
}
