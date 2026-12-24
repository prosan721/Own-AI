/// Dart-side pluggable WakeWordEngine contract mirroring the Kotlin
/// `WakeWordEngine` interface in `WakeWordService.kt`.
abstract class WakeWordEngineConfig {
  String get engineId;
  String get displayName;
  String get wakePhrase;
  bool get requiresApiKey;
  bool get requiresExternalModelAsset;
}

class DefaultBuildSafeWakeConfig implements WakeWordEngineConfig {
  const DefaultBuildSafeWakeConfig({this.wakePhrase = 'Own AI'});

  @override
  String get engineId => 'build_safe_default';

  @override
  String get displayName => 'Build-Safe Standby Engine (Default)';

  @override
  final String wakePhrase;

  @override
  bool get requiresApiKey => false;

  @override
  bool get requiresExternalModelAsset => false;
}

class VoskHookWakeConfig implements WakeWordEngineConfig {
  const VoskHookWakeConfig({this.wakePhrase = 'Own AI'});

  @override
  String get engineId => 'vosk_offline';

  @override
  String get displayName => 'Vosk Offline Hook (attach model)';

  @override
  final String wakePhrase;

  @override
  bool get requiresApiKey => false;

  @override
  bool get requiresExternalModelAsset => true;
}

class OpenWakeWordHookConfig implements WakeWordEngineConfig {
  const OpenWakeWordHookConfig({this.wakePhrase = 'Own AI'});

  @override
  String get engineId => 'open_wake_word';

  @override
  String get displayName => 'openWakeWord Hook (attach ONNX/TFLite)';

  @override
  final String wakePhrase;

  @override
  bool get requiresApiKey => false;

  @override
  bool get requiresExternalModelAsset => true;
}

class PorcupineHookWakeConfig implements WakeWordEngineConfig {
  const PorcupineHookWakeConfig({this.wakePhrase = 'Own AI'});

  @override
  String get engineId => 'porcupine';

  @override
  String get displayName => 'Porcupine Hook (user key required)';

  @override
  final String wakePhrase;

  @override
  bool get requiresApiKey => true;

  @override
  bool get requiresExternalModelAsset => true;
}
