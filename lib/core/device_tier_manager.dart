import 'native_bridge.dart';

/// Adaptive device hardware tiers for Low-End to High-End phones.
enum DeviceTier {
  low('Low-End (≤4 GB)', false, 'Rule Router + Optional Cloud API'),
  mid('Mid-Range (6–8 GB)', true, 'Rule Router + Pluggable 1B–2B Slot / Cloud API'),
  high('High-End (≥8 GB)', true, 'Full Mode + Pluggable 3B–4B Slot (llama.cpp / LiteRT)');

  const DeviceTier(this.label, this.supportsLocalLlmSlot, this.strategySummary);
  final String label;
  final bool supportsLocalLlmSlot;
  final String strategySummary;
}

class DeviceProfile {
  const DeviceProfile({
    required this.totalRamMb,
    required this.cpuCores,
    required this.primaryAbi,
    required this.supportedAbis,
    required this.thermalStatus,
    required this.thermalLabel,
    required this.isBatterySaverOn,
    required this.androidSdkInt,
    required this.manufacturer,
    required this.model,
    required this.baseTier,
    required this.effectiveTier,
    required this.isDowngraded,
    this.downgradeReason,
  });

  final int totalRamMb;
  final int cpuCores;
  final String primaryAbi;
  final List<String> supportedAbis;
  final int thermalStatus;
  final String thermalLabel;
  final bool isBatterySaverOn;
  final int androidSdkInt;
  final String manufacturer;
  final String model;
  final DeviceTier baseTier;
  final DeviceTier effectiveTier;
  final bool isDowngraded;
  final String? downgradeReason;

  factory DeviceProfile.fallback() => const DeviceProfile(
        totalRamMb: 4096,
        cpuCores: 4,
        primaryAbi: 'arm64-v8a',
        supportedAbis: ['arm64-v8a'],
        thermalStatus: 0,
        thermalLabel: 'none',
        isBatterySaverOn: false,
        androidSdkInt: 34,
        manufacturer: '',
        model: '',
        baseTier: DeviceTier.low,
        effectiveTier: DeviceTier.low,
        isDowngraded: false,
      );
}

/// Evaluates device hardware tier on startup and dynamically downgrades when
/// the device heats up (thermalStatus >= 2/3) or enables Battery Saver.
class DeviceTierManager {
  DeviceProfile _profile = DeviceProfile.fallback();

  DeviceProfile get profile => _profile;

  Future<DeviceProfile> detect() async {
    final map = await NativeBridge.getDeviceInfo();
    if (map.isEmpty || map.containsKey('error')) {
      return _profile;
    }

    final ramMb = (map['totalRamMb'] as num?)?.toInt() ?? 4096;
    final cores = (map['cpuCores'] as num?)?.toInt() ?? 4;
    final thermal = (map['thermalStatus'] as num?)?.toInt() ?? 0;
    final thermalLabel = (map['thermalLabel'] ?? 'none').toString();
    final batterySaver = map['isBatterySaverOn'] == true;
    final abis = (map['supportedAbis'] as List?)
            ?.map((e) => e.toString())
            .toList() ??
        <String>['unknown'];

    final baseTier = _classifyBaseTier(ramMb: ramMb, cpuCores: cores);
    final (effectiveTier, downgradeReason) = _applyThermalAndBatteryDowngrade(
      baseTier: baseTier,
      thermalStatus: thermal,
      isBatterySaverOn: batterySaver,
    );

    _profile = DeviceProfile(
      totalRamMb: ramMb,
      cpuCores: cores,
      primaryAbi: (map['primaryAbi'] ?? abis.first).toString(),
      supportedAbis: abis,
      thermalStatus: thermal,
      thermalLabel: thermalLabel,
      isBatterySaverOn: batterySaver,
      androidSdkInt: (map['androidSdkInt'] as num?)?.toInt() ?? 24,
      manufacturer: (map['manufacturer'] ?? '').toString(),
      model: (map['model'] ?? '').toString(),
      baseTier: baseTier,
      effectiveTier: effectiveTier,
      isDowngraded: effectiveTier != baseTier,
      downgradeReason: downgradeReason,
    );
    return _profile;
  }

  void updateThermalState({required int thermalStatus, required String label}) {
    final (effectiveTier, reason) = _applyThermalAndBatteryDowngrade(
      baseTier: _profile.baseTier,
      thermalStatus: thermalStatus,
      isBatterySaverOn: _profile.isBatterySaverOn,
    );
    _profile = DeviceProfile(
      totalRamMb: _profile.totalRamMb,
      cpuCores: _profile.cpuCores,
      primaryAbi: _profile.primaryAbi,
      supportedAbis: _profile.supportedAbis,
      thermalStatus: thermalStatus,
      thermalLabel: label,
      isBatterySaverOn: _profile.isBatterySaverOn,
      androidSdkInt: _profile.androidSdkInt,
      manufacturer: _profile.manufacturer,
      model: _profile.model,
      baseTier: _profile.baseTier,
      effectiveTier: effectiveTier,
      isDowngraded: effectiveTier != _profile.baseTier,
      downgradeReason: reason,
    );
  }

  DeviceTier _classifyBaseTier({required int ramMb, required int cpuCores}) {
    // Low-end: <= 4.5 GB RAM (4 GB phones often report ~3600-4100 MB usable/total)
    if (ramMb <= 4608 || cpuCores <= 4) {
      return DeviceTier.low;
    }
    // High-end: >= ~7.5 GB RAM (8 GB+ phones often report ~7400-11800 MB) and 8+ cores
    if (ramMb >= 7500 && cpuCores >= 8) {
      return DeviceTier.high;
    }
    return DeviceTier.mid;
  }

  (DeviceTier, String?) _applyThermalAndBatteryDowngrade({
    required DeviceTier baseTier,
    required int thermalStatus,
    required bool isBatterySaverOn,
  }) {
    if (thermalStatus >= 3) {
      return (DeviceTier.low, 'Severe overheating detected (thermal=$thermalStatus)');
    }
    if (isBatterySaverOn) {
      return (DeviceTier.low, 'Battery Saver mode enabled');
    }
    if (thermalStatus == 2 && baseTier == DeviceTier.high) {
      return (DeviceTier.mid, 'Moderate heat downgrade (thermal=2)');
    }
    return (baseTier, null);
  }
}
