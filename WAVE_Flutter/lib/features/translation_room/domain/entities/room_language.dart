class RoomLanguage {
  const RoomLanguage({
    required this.code,
    required this.label,
    required this.ttsLocale,
    required this.realtimeInput,
    required this.realtimeOutput,
  });

  final String code;
  final String label;
  final String ttsLocale;
  final bool realtimeInput;
  final bool realtimeOutput;
}

/// Verified against the dedicated OpenAI Realtime Translation target list.
/// Tamil and Sinhala remain valid source/passthrough languages, but are not
/// advertised as cross-language output targets until the provider supports it.
abstract final class RoomLanguageCatalog {
  static const values = <RoomLanguage>[
    RoomLanguage(
      code: 'en',
      label: 'English',
      ttsLocale: 'en-US',
      realtimeInput: true,
      realtimeOutput: true,
    ),
    RoomLanguage(
      code: 'hi',
      label: 'Hindi',
      ttsLocale: 'hi-IN',
      realtimeInput: true,
      realtimeOutput: true,
    ),
    RoomLanguage(
      code: 'es',
      label: 'Spanish',
      ttsLocale: 'es-ES',
      realtimeInput: true,
      realtimeOutput: true,
    ),
    RoomLanguage(
      code: 'pt',
      label: 'Portuguese',
      ttsLocale: 'pt-BR',
      realtimeInput: true,
      realtimeOutput: true,
    ),
    RoomLanguage(
      code: 'fr',
      label: 'French',
      ttsLocale: 'fr-FR',
      realtimeInput: true,
      realtimeOutput: true,
    ),
    RoomLanguage(
      code: 'ja',
      label: 'Japanese',
      ttsLocale: 'ja-JP',
      realtimeInput: true,
      realtimeOutput: true,
    ),
    RoomLanguage(
      code: 'ru',
      label: 'Russian',
      ttsLocale: 'ru-RU',
      realtimeInput: true,
      realtimeOutput: true,
    ),
    RoomLanguage(
      code: 'zh',
      label: 'Chinese',
      ttsLocale: 'zh-CN',
      realtimeInput: true,
      realtimeOutput: true,
    ),
    RoomLanguage(
      code: 'de',
      label: 'German',
      ttsLocale: 'de-DE',
      realtimeInput: true,
      realtimeOutput: true,
    ),
    RoomLanguage(
      code: 'ko',
      label: 'Korean',
      ttsLocale: 'ko-KR',
      realtimeInput: true,
      realtimeOutput: true,
    ),
    RoomLanguage(
      code: 'id',
      label: 'Indonesian',
      ttsLocale: 'id-ID',
      realtimeInput: true,
      realtimeOutput: true,
    ),
    RoomLanguage(
      code: 'vi',
      label: 'Vietnamese',
      ttsLocale: 'vi-VN',
      realtimeInput: true,
      realtimeOutput: true,
    ),
    RoomLanguage(
      code: 'it',
      label: 'Italian',
      ttsLocale: 'it-IT',
      realtimeInput: true,
      realtimeOutput: true,
    ),
    RoomLanguage(
      code: 'ta',
      label: 'Tamil',
      ttsLocale: 'ta-IN',
      realtimeInput: true,
      realtimeOutput: false,
    ),
    RoomLanguage(
      code: 'si',
      label: 'Sinhala',
      ttsLocale: 'si-LK',
      realtimeInput: true,
      realtimeOutput: false,
    ),
  ];

  static RoomLanguage byCode(String code) => values.firstWhere(
    (language) => language.code == code.toLowerCase(),
    orElse: () =>
        throw ArgumentError.value(code, 'code', 'Unsupported language'),
  );

  static List<RoomLanguage> targetsFor(String sourceCode) => values
      .where(
        (language) => language.code == sourceCode || language.realtimeOutput,
      )
      .toList(growable: false);
}
