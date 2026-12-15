import 'dart:convert';
import 'dart:io';

import 'package:aurawake/protocol.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('every single-field C3 command fits the minimum BLE write payload', () {
    final commands = [
      syncCommand(DateTime(2026, 12, 13)),
      'H:1800001200',
      'H:0',
      'M:off',
      'M:eye',
      'M:mood',
      'M:wake',
      'B:100',
      'E:5000',
      'P:3',
      'S:100',
      'A:breath',
      'A:steady',
    ];
    for (final command in commands) {
      expect(
        ascii.encode(command).length,
        lessThanOrEqualTo(20),
        reason: command,
      );
    }
  });

  test('Android GATT UUIDs and response writes match local C3 firmware', () {
    final configFile = File('../../AuraWake_Smart_Mask/AuraConfig.h');
    if (!configFile.existsSync()) {
      markTestSkipped('只在Aura_Wake完整專題資料夾核對實際韌體');
      return;
    }
    final config = configFile.readAsStringSync();
    final firmware = File('../../AuraWake_Smart_Mask/AuraWake_Smart_Mask.ino')
        .readAsStringSync();
    final native = File(
      'android/app/src/main/kotlin/tw/aurawake/aurawake/MaskBluetooth.kt',
    ).readAsStringSync();
    for (final match in RegExp(
      r'7b8f000[123]-6f7a-4a20-9c4a-a7d231fa0001',
    ).allMatches(config)) {
      expect(native, contains(match.group(0)!));
    }
    expect(
      RegExp(r'7b8f000[123]-6f7a-4a20-9c4a-a7d231fa0001').allMatches(config),
      hasLength(3),
    );
    expect(
      firmware,
      contains(
        'BLECharacteristic::PROPERTY_WRITE | BLECharacteristic::PROPERTY_WRITE_NR',
      ),
    );
    expect(
      firmware,
      contains(
        'BLECharacteristic::PROPERTY_READ | BLECharacteristic::PROPERTY_NOTIFY',
      ),
    );
    expect(native, contains('WRITE_TYPE_DEFAULT'));
    expect(native, contains('mtu >= 247'));
    expect(native, contains('raw.startsWith("{") && raw.endsWith("}")'));
    expect(native, contains('return@dispatch'));
    expect(
      config,
      contains('EYE_COMFORT_MAX_PERCENT = ${C3Contract.eyeMaxBrightness}'),
    );
    expect(
      config,
      contains('MOOD_MAX_PERCENT = ${C3Contract.moodMaxBrightness}'),
    );
    expect(
      firmware,
      contains('MIN_BRIGHTNESS_PERCENT = ${C3Contract.minBrightness}'),
    );
    for (final command in [
      'M:eye',
      'M:mood',
      'M:wake',
      'M:off',
      'A:breath',
      'A:steady',
    ]) {
      expect(firmware, contains('"$command"'));
    }
  });
}
