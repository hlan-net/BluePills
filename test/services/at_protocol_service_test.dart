import 'dart:convert';

import 'package:bluepills/models/frequency.dart';
import 'package:bluepills/models/frequency_pattern.dart';
import 'package:bluepills/models/medication.dart';
import 'package:bluepills/services/at_protocol_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final service = ATProtocolService();

  Map<String, dynamic> remoteRecord(Map<String, dynamic> value) {
    return {
      'uri': 'at://did:plc:abc/app.bluepills.medication/rkey123',
      'value': value,
    };
  }

  test('record survives a JSON round trip', () {
    final medication = Medication(
      name: 'Ibuprofen',
      dosage: '400mg',
      quantity: 12,
      frequency: Frequency.twiceDaily,
      reminderTime: DateTime(2025, 1, 1, 8),
      createdAt: DateTime(2025, 1, 1),
      updatedAt: DateTime(2025, 1, 2),
    );

    // jsonEncode throws on values that are not JSON-encodable.
    final encoded = jsonEncode(service.buildATProtoRecord(medication));
    final parsed = service.parseATProtoRecord(
      remoteRecord(jsonDecode(encoded) as Map<String, dynamic>),
    );

    expect(parsed.remoteId, 'rkey123');
    expect(parsed.name, 'Ibuprofen');
    expect(parsed.dosage, '400mg');
    expect(parsed.quantity, 12);
    expect(parsed.frequency, Frequency.twiceDaily);
    expect(parsed.reminderTime, DateTime(2025, 1, 1, 8));
    expect(parsed.createdAt, DateTime(2025, 1, 1));
    expect(parsed.updatedAt, DateTime(2025, 1, 2));
    expect(parsed.needsSync, isFalse);
  });

  test('schedule and storage details survive a JSON round trip', () {
    final medication = Medication(
      name: 'Ibuprofen',
      dosage: '400mg',
      quantity: 12,
      frequency: Frequency.onceDaily,
      frequencyPattern: FrequencyPattern(
        type: FrequencyType.specificDays,
        daysOfWeek: [1, 3, 5],
        intervalDays: 2,
        timesPerDay: 2,
        specificTimes: [DateTime(2025, 1, 1, 8), DateTime(2025, 1, 1, 20)],
      ),
      reminderTime: DateTime(2025, 1, 1, 8),
      expirationDate: DateTime(2026, 6, 30),
      storageLocation: 'Bathroom cabinet',
      isAsNeeded: true,
    );

    final encoded = jsonEncode(service.buildATProtoRecord(medication));
    final parsed = service.parseATProtoRecord(
      remoteRecord(jsonDecode(encoded) as Map<String, dynamic>),
    );

    final pattern = parsed.frequencyPattern!;
    expect(pattern.type, FrequencyType.specificDays);
    expect(pattern.daysOfWeek, [1, 3, 5]);
    expect(pattern.intervalDays, 2);
    expect(pattern.timesPerDay, 2);
    expect(pattern.specificTimes, [
      DateTime(2025, 1, 1, 8),
      DateTime(2025, 1, 1, 20),
    ]);
    expect(parsed.expirationDate, DateTime(2026, 6, 30));
    expect(parsed.storageLocation, 'Bathroom cabinet');
    expect(parsed.isAsNeeded, isTrue);
  });

  test('parsing tolerates index, unknown and missing values', () {
    Medication parse(Map<String, dynamic> overrides) {
      return service.parseATProtoRecord(
        remoteRecord({
          'name': 'Med',
          'dosage': '1mg',
          'reminderTime': '2025-01-01T08:00:00.000',
          'createdAt': '2025-01-01T00:00:00.000',
          'updatedAt': '2025-01-01T00:00:00.000',
          ...overrides,
        }),
      );
    }

    expect(parse({'frequency': 2}).frequency, Frequency.threeTimesDaily);
    expect(parse({'frequency': 'weekly'}).frequency, Frequency.onceDaily);
    expect(parse({}).frequency, Frequency.onceDaily);
    expect(parse({}).quantity, 0);
    expect(parse({}).frequencyPattern, isNull);
    expect(parse({}).expirationDate, isNull);
    expect(parse({}).storageLocation, isNull);
    expect(parse({}).isAsNeeded, isFalse);
    expect(
      parse({
        'frequencyPattern': {'type': 'lunar'},
      }).frequencyPattern,
      isNull,
    );
  });
}
