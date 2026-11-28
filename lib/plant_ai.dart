import 'dart:convert';
import 'dart:typed_data';

import 'package:firebase_ai/firebase_ai.dart';
import 'package:flutter/foundation.dart';

/// Asks Gemini (through Firebase AI Logic, no separate server or API key in
/// the app) to recognise a plant from a photo and/or a name, and to write
/// its care guide in the same shape as the built-in plant library.
class PlantAi {
  PlantAi._();

  static const List<String> _models = <String>[
    'gemini-2.5-flash',
    'gemini-flash-latest',
  ];

  static const String _prompt = '''
You are a plant expert helping a home gardener set up a smart plant monitor.
Identify the plant in the photo (if a photo is given) or from the name the
user typed (if given). Then write a short, practical care guide.

Reply with ONLY a JSON object, no markdown, with exactly these keys:
{
  "name": common name, e.g. "Snake Plant",
  "scientific": scientific name,
  "family": botanical family,
  "type": e.g. "Evergreen perennial succulent",
  "origin": native region,
  "difficulty": "Easy" | "Moderate" | "Hard",
  "bestLocation": "Indoor" | "Outdoor" | "Indoor or outdoor",
  "description": 2-3 sentences about the plant,
  "light": short phrase,
  "water": short phrase,
  "temperature": range in °C as text, e.g. "18-30°C",
  "humidity": short phrase,
  "soil": short phrase,
  "environmentBest": one sentence,
  "environmentAvoid": one sentence,
  "appearance": one sentence,
  "important": one or two sentences of warnings (toxicity, common mistakes),
  "moistureLow": number 0-100, soil moisture % below which it needs water,
  "moistureHigh": number 0-100, soil moisture % above which it is too wet,
  "tempLow": number °C, "tempHigh": number °C,
  "humidityLow": number %, "humidityHigh": number %,
  "confidence": number 0-1, how sure you are of the identification
}
If you cannot tell what plant it is, make your best guess and set
"confidence" low. Use plain language for a beginner.
''';

  /// Returns the plant as a map (keys as in the prompt). Throws a readable
  /// message on failure.
  static Future<Map<String, Object?>> identify({
    Uint8List? photo,
    String? name,
  }) async {
    if (photo == null && (name == null || name.trim().isEmpty)) {
      throw 'Add a photo or type the plant\'s name first.';
    }

    final List<Part> parts = <Part>[
      TextPart(_prompt),
      if (name != null && name.trim().isNotEmpty)
        TextPart('The user says the plant is called: "${name.trim()}".'),
      if (photo != null) InlineDataPart('image/jpeg', photo),
    ];

    Object? lastError;
    for (final String m in _models) {
      try {
        final GenerativeModel model = FirebaseAI.googleAI().generativeModel(
          model: m,
          generationConfig: GenerationConfig(
            temperature: 0.3,
            responseMimeType: 'application/json',
          ),
        );
        final GenerateContentResponse res =
            await model.generateContent(<Content>[Content.multi(parts)]);
        final String text = (res.text ?? '').trim();
        return _parse(text);
      } catch (e) {
        debugPrint('PlantAi ($m): $e');
        lastError = e;
      }
    }
    throw 'The AI could not answer right now. Check your internet and try '
        'again. ($lastError)';
  }

  static Map<String, Object?> _parse(String text) {
    String t = text;
    // Tolerate ```json fences even though JSON mode should not add them.
    final int a = t.indexOf('{');
    final int b = t.lastIndexOf('}');
    if (a >= 0 && b > a) t = t.substring(a, b + 1);
    final Object? v = jsonDecode(t);
    if (v is! Map) throw 'The AI reply was not understood. Try again.';
    return v.cast<String, Object?>();
  }
}
