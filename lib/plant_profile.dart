import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'telemetry_service.dart';

// ===========================================================================
//  Which plant this is, and the few facts about it the board cannot measure.
//
//  The board knows the soil, the air and the tank. It has no idea whether it
//  is watching a cactus or a calathea, and those two want opposite things -
//  25% soil moisture is perfect for one and an emergency for the other. So
//  the species is chosen here, once, and the My Plant page judges readings
//  against that species' ranges instead of one range for every plant.
//
//  Everything is stored on the phone (SharedPreferences). Nothing here needs
//  the cloud, so it works the same in Wi-Fi mode and Bluetooth mode.
// ===========================================================================

/// One entry in the built-in plant library.
@immutable
class PlantSpecies {
  const PlantSpecies({
    required this.id,
    required this.name,
    required this.scientific,
    required this.family,
    required this.type,
    required this.origin,
    required this.difficulty,
    required this.bestLocation,
    required this.description,
    required this.light,
    required this.water,
    required this.temperature,
    required this.humidity,
    required this.soil,
    required this.environmentBest,
    required this.environmentAvoid,
    required this.appearance,
    required this.important,
    required this.icon,
    required this.tint,
    required this.moistureLow,
    required this.moistureHigh,
    required this.tempLow,
    required this.tempHigh,
    required this.humidityLow,
    required this.humidityHigh,
    this.photoPath,
  });

  /// A plant the user added themselves (photo + AI-written guide), as
  /// opposed to one from the built-in library.
  bool get isCustom => id.startsWith('custom_');

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id, 'name': name, 'scientific': scientific, 'family': family,
        'type': type, 'origin': origin, 'difficulty': difficulty,
        'bestLocation': bestLocation, 'description': description,
        'light': light, 'water': water, 'temperature': temperature,
        'humidity': humidity, 'soil': soil,
        'environmentBest': environmentBest,
        'environmentAvoid': environmentAvoid,
        'appearance': appearance, 'important': important,
        'tint': tint.toARGB32(),
        'moistureLow': moistureLow, 'moistureHigh': moistureHigh,
        'tempLow': tempLow, 'tempHigh': tempHigh,
        'humidityLow': humidityLow, 'humidityHigh': humidityHigh,
        'photoPath': photoPath,
      };

  static PlantSpecies fromJson(Map<String, Object?> j) {
    String str(String k, [String d = '']) => (j[k] as String?)?.trim() ?? d;
    double dbl(String k, double d) => (j[k] as num?)?.toDouble() ?? d;
    return PlantSpecies(
      id: str('id', 'custom_${DateTime.now().millisecondsSinceEpoch}'),
      name: str('name', 'My plant'),
      scientific: str('scientific'),
      family: str('family'),
      type: str('type'),
      origin: str('origin'),
      difficulty: str('difficulty', 'Moderate'),
      bestLocation: str('bestLocation', 'Indoor'),
      description: str('description'),
      light: str('light'),
      water: str('water'),
      temperature: str('temperature'),
      humidity: str('humidity'),
      soil: str('soil'),
      environmentBest: str('environmentBest'),
      environmentAvoid: str('environmentAvoid'),
      appearance: str('appearance'),
      important: str('important'),
      icon: Icons.local_florist_rounded,
      tint: Color((j['tint'] as num?)?.toInt() ?? 0xFF66BB6A),
      moistureLow: dbl('moistureLow', 35),
      moistureHigh: dbl('moistureHigh', 75),
      tempLow: dbl('tempLow', 18),
      tempHigh: dbl('tempHigh', 30),
      humidityLow: dbl('humidityLow', 40),
      humidityHigh: dbl('humidityHigh', 80),
      photoPath: j['photoPath'] as String?,
    );
  }

  final String id;
  final String name;
  final String scientific;
  final String family;
  final String type;
  final String origin;
  final String difficulty;
  final String bestLocation;
  final String description;

  // Care guide, as words.
  final String light;
  final String water;
  final String temperature;
  final String humidity;
  final String soil;

  final String environmentBest;
  final String environmentAvoid;
  final String appearance;
  final String important;

  /// Stands in for a photo until the app has one to show.
  final IconData icon;
  final Color tint;

  /// The same care guide as numbers, so readings can be judged. Soil
  /// moisture is the board's 0-100% scale, which is a rough guide rather
  /// than a lab value - hence "suggested" wherever it is shown.
  final double moistureLow;
  final double moistureHigh;
  final double tempLow;
  final double tempHigh;
  final double humidityLow;
  final double humidityHigh;

  /// The user's own photo of it (custom plants only).
  final String? photoPath;
}

/// The library. Lucky Bamboo first because it is the Figma's plant and the
/// default for a new profile.
const List<PlantSpecies> kPlantLibrary = <PlantSpecies>[
  PlantSpecies(
    id: 'lucky_bamboo',
    name: 'Lucky Bamboo',
    scientific: 'Dracaena sanderiana',
    family: 'Asparagaceae',
    type: 'Tropical evergreen perennial',
    origin: 'West/Central Africa',
    difficulty: 'Easy',
    bestLocation: 'Indoor',
    description: 'A low-maintenance tropical plant that grows well indoors in '
        'bright, indirect light. It can grow in soil or in water and prefers '
        'warm, humid conditions.',
    light: 'Bright, indirect',
    water: 'Moderate; keep the soil lightly moist',
    temperature: '18-30\u00B0C',
    humidity: 'Moderate to high',
    soil: 'Well-draining',
    environmentBest: 'Indoors, in a warm, humid spot near a bright window',
    environmentAvoid: 'Direct sun, cold drafts and waterlogged soil',
    appearance: 'Long, narrow leaves on upright, bamboo-like green stems.',
    important: 'Sensitive to chlorine and fluoride, so rested or filtered '
        'water is kinder than straight tap water. Toxic to cats and dogs if '
        'eaten.',
    icon: Icons.grass_rounded,
    tint: Color(0xFF7CB342),
    moistureLow: 40,
    moistureHigh: 80,
    tempLow: 18,
    tempHigh: 30,
    humidityLow: 40,
    humidityHigh: 80,
  ),
  PlantSpecies(
    id: 'pothos',
    name: 'Golden Pothos',
    scientific: 'Epipremnum aureum',
    family: 'Araceae',
    type: 'Evergreen climbing vine',
    origin: 'French Polynesia',
    difficulty: 'Easy',
    bestLocation: 'Indoor',
    description: 'A fast-growing trailing vine that copes with lower light '
        'and the odd missed watering, which is why it is one of the most '
        'common houseplants.',
    light: 'Bright to medium indirect; tolerates low light',
    water: 'When the top 2-3 cm of soil is dry',
    temperature: '18-29\u00B0C',
    humidity: 'Average; likes some extra',
    soil: 'Well-draining potting mix',
    environmentBest: 'Shelves or hanging pots away from direct sun',
    environmentAvoid: 'Soggy soil and temperatures below 10\u00B0C',
    appearance: 'Heart-shaped green leaves streaked with gold on long vines.',
    important: 'Toxic to cats, dogs and people if chewed or eaten.',
    icon: Icons.eco_rounded,
    tint: Color(0xFF9CCC65),
    moistureLow: 30,
    moistureHigh: 60,
    tempLow: 18,
    tempHigh: 29,
    humidityLow: 40,
    humidityHigh: 70,
  ),
  PlantSpecies(
    id: 'cactus',
    name: 'Golden Barrel Cactus',
    scientific: 'Echinocactus grusonii',
    family: 'Cactaceae',
    type: 'Desert succulent',
    origin: 'Central Mexico',
    difficulty: 'Easy',
    bestLocation: 'Sunny window or outdoors',
    description: 'A slow-growing, round cactus that stores water in its body. '
        'It needs far less water than most houseplants, and overwatering is '
        'the usual way it dies.',
    light: 'Full sun to very bright light',
    water: 'Sparingly; let the soil dry out completely',
    temperature: '18-35\u00B0C',
    humidity: 'Low',
    soil: 'Gritty cactus mix',
    environmentBest: 'The sunniest spot available, with good airflow',
    environmentAvoid: 'Wet soil, shade and frost',
    appearance: 'A ribbed green globe covered in stiff golden spines.',
    important: 'Rot from too much water is the main risk. Handle with '
        'gloves - the spines are sharp.',
    icon: Icons.spa_rounded,
    tint: Color(0xFFC0CA33),
    moistureLow: 10,
    moistureHigh: 30,
    tempLow: 18,
    tempHigh: 35,
    humidityLow: 10,
    humidityHigh: 50,
  ),
  PlantSpecies(
    id: 'rubber_plant',
    name: 'Rubber Plant',
    scientific: 'Ficus elastica',
    family: 'Moraceae',
    type: 'Evergreen tree, kept as a houseplant',
    origin: 'South and Southeast Asia',
    difficulty: 'Easy',
    bestLocation: 'Indoor',
    description: 'A sturdy indoor tree with large, glossy leaves. It grows '
        'tall over time and likes to stay in one place once settled.',
    light: 'Bright, indirect',
    water: 'When the top 2-3 cm of soil is dry',
    temperature: '16-29\u00B0C',
    humidity: 'Average',
    soil: 'Well-draining potting mix',
    environmentBest: 'A bright room, out of afternoon sun',
    environmentAvoid: 'Cold drafts, sudden moves and soggy soil',
    appearance: 'Thick, glossy, oval leaves; some kinds are pink or cream.',
    important: 'The milky sap can irritate skin and is toxic to pets if '
        'eaten.',
    icon: Icons.park_rounded,
    tint: Color(0xFFD81B60),
    moistureLow: 30,
    moistureHigh: 60,
    tempLow: 16,
    tempHigh: 29,
    humidityLow: 40,
    humidityHigh: 70,
  ),
  PlantSpecies(
    id: 'calathea',
    name: 'Calathea',
    scientific: 'Goeppertia (formerly Calathea)',
    family: 'Marantaceae',
    type: 'Tropical perennial',
    origin: 'Tropical Americas',
    difficulty: 'Moderate',
    bestLocation: 'Indoor',
    description: 'Grown for its patterned leaves, which fold up at night. It '
        'is fussier than most - it wants steady moisture and humid air.',
    light: 'Medium, indirect',
    water: 'Keep the soil evenly moist, never soggy',
    temperature: '18-29\u00B0C',
    humidity: 'High',
    soil: 'Airy, peat-based mix',
    environmentBest: 'A humid room such as a bathroom with a window',
    environmentAvoid: 'Direct sun, dry air and hard tap water',
    appearance: 'Wide leaves with painted stripes, often purple underneath.',
    important: 'Leaf edges go brown in dry air or with hard water. Non-toxic '
        'to cats and dogs.',
    icon: Icons.energy_savings_leaf_rounded,
    tint: Color(0xFF26A69A),
    moistureLow: 50,
    moistureHigh: 80,
    tempLow: 18,
    tempHigh: 29,
    humidityLow: 50,
    humidityHigh: 85,
  ),
  PlantSpecies(
    id: 'spider_plant',
    name: 'Spider Plant',
    scientific: 'Chlorophytum comosum',
    family: 'Asparagaceae',
    type: 'Herbaceous perennial',
    origin: 'Southern and tropical Africa',
    difficulty: 'Easy',
    bestLocation: 'Indoor',
    description: 'A forgiving plant that sends out small "babies" on long '
        'stems, each of which can be potted up as a new plant.',
    light: 'Bright, indirect',
    water: 'Moderate; let the top of the soil dry slightly',
    temperature: '13-27\u00B0C',
    humidity: 'Average',
    soil: 'Well-draining potting mix',
    environmentBest: 'Hanging baskets or high shelves in a bright room',
    environmentAvoid: 'Hot direct sun and soggy soil',
    appearance: 'Arching, striped green-and-white leaves.',
    important: 'Brown tips usually mean dry air or salty water. Non-toxic to '
        'cats and dogs.',
    icon: Icons.filter_vintage_rounded,
    tint: Color(0xFF66BB6A),
    moistureLow: 30,
    moistureHigh: 65,
    tempLow: 13,
    tempHigh: 27,
    humidityLow: 35,
    humidityHigh: 70,
  ),
  PlantSpecies(
    id: 'snake_plant',
    name: 'Snake Plant',
    scientific: 'Dracaena trifasciata',
    family: 'Asparagaceae',
    type: 'Evergreen succulent perennial',
    origin: 'West Africa',
    difficulty: 'Very easy',
    bestLocation: 'Indoor',
    description: 'One of the toughest houseplants. It handles low light and '
        'long gaps between watering, and too much water is the main way to '
        'lose it.',
    light: 'Low to bright, indirect',
    water: 'Sparingly; let the soil dry out between waterings',
    temperature: '15-30\u00B0C',
    humidity: 'Low to average',
    soil: 'Sandy or cactus mix',
    environmentBest: 'Almost anywhere indoors',
    environmentAvoid: 'Wet soil and cold below 10\u00B0C',
    appearance: 'Stiff, upright, sword-shaped leaves banded in dark green.',
    important: 'Toxic to cats and dogs if eaten.',
    icon: Icons.local_florist_rounded,
    tint: Color(0xFF8BC34A),
    moistureLow: 10,
    moistureHigh: 35,
    tempLow: 15,
    tempHigh: 30,
    humidityLow: 20,
    humidityHigh: 60,
  ),
];

PlantSpecies speciesById(String? id) {
  for (final PlantSpecies s in PlantProfileStore.instance.customSpecies.value) {
    if (s.id == id) return s;
  }
  for (final PlantSpecies s in kPlantLibrary) {
    if (s.id == id) return s;
  }
  return kPlantLibrary.first;
}

/// What is saved about this phone's plant.
@immutable
class PlantProfile {
  const PlantProfile({
    required this.species,
    required this.plantedOn,
    this.lastWatered,
    this.loaded = false,
  });

  final PlantSpecies species;
  final DateTime plantedOn;
  final DateTime? lastWatered;

  /// False until prefs have been read, so screens do not flash defaults.
  final bool loaded;

  int get ageDays {
    final DateTime now = DateTime.now();
    final DateTime a = DateTime(plantedOn.year, plantedOn.month, plantedOn.day);
    final DateTime b = DateTime(now.year, now.month, now.day);
    final int d = b.difference(a).inDays;
    return d < 0 ? 0 : d;
  }

  PlantProfile copyWith({
    PlantSpecies? species,
    DateTime? plantedOn,
    DateTime? lastWatered,
    bool? loaded,
  }) {
    return PlantProfile(
      species: species ?? this.species,
      plantedOn: plantedOn ?? this.plantedOn,
      lastWatered: lastWatered ?? this.lastWatered,
      loaded: loaded ?? this.loaded,
    );
  }
}

class PlantProfileStore {
  PlantProfileStore._();
  static final PlantProfileStore instance = PlantProfileStore._();

  static const String _kSpecies = 'pg_plant_species';
  static const String _kPlanted = 'pg_plant_planted_on';
  static const String _kWatered = 'pg_plant_last_watered';
  static const String _kCustom = 'pg_custom_plants';

  /// Plants the user added themselves, newest first.
  final ValueNotifier<List<PlantSpecies>> customSpecies =
      ValueNotifier<List<PlantSpecies>>(const <PlantSpecies>[]);

  /// Called after the plant or its photo changes, so other places (the web
  /// dashboard sync) can follow. Set by profile_sync.dart.
  void Function()? onChanged;

  Future<void> _loadCustom(SharedPreferences p) async {
    try {
      final String? raw = p.getString(_kCustom);
      if (raw == null) return;
      final List<dynamic> list = jsonDecode(raw) as List<dynamic>;
      customSpecies.value = <PlantSpecies>[
        for (final dynamic e in list)
          PlantSpecies.fromJson((e as Map<dynamic, dynamic>).cast<String, Object?>()),
      ];
    } catch (e) {
      debugPrint('PlantProfileStore custom plants: $e');
    }
  }

  Future<void> _saveCustom() async {
    try {
      final SharedPreferences p = await SharedPreferences.getInstance();
      await p.setString(_kCustom,
          jsonEncode(customSpecies.value.map((PlantSpecies s) => s.toJson()).toList()));
    } catch (e) {
      debugPrint('PlantProfileStore save custom: $e');
    }
  }

  /// Adds (or replaces, same id) a custom plant.
  Future<void> putCustom(PlantSpecies s) async {
    customSpecies.value = <PlantSpecies>[
      s,
      ...customSpecies.value.where((PlantSpecies o) => o.id != s.id),
    ];
    await _saveCustom();
    if (profile.value.species.id == s.id) {
      profile.value = profile.value.copyWith(species: s);
      onChanged?.call();
    }
  }

  Future<void> deleteCustom(PlantSpecies s) async {
    customSpecies.value =
        customSpecies.value.where((PlantSpecies o) => o.id != s.id).toList();
    await _saveCustom();
  }

  final ValueNotifier<PlantProfile> profile = ValueNotifier<PlantProfile>(
    PlantProfile(species: kPlantLibrary.first, plantedOn: DateTime.now()),
  );

  bool _loaded = false;
  bool _watching = false;
  bool? _lastPump;

  Future<void> load() async {
    if (_loaded) return;
    try {
      final SharedPreferences p = await SharedPreferences.getInstance();
      await _loadCustom(p);
      final PlantSpecies species = speciesById(p.getString(_kSpecies));

      // First run: the plant's age starts counting today, and that start is
      // saved so it does not reset every launch.
      final int? plantedMs = p.getInt(_kPlanted);
      final DateTime planted = plantedMs == null
          ? DateTime.now()
          : DateTime.fromMillisecondsSinceEpoch(plantedMs);
      if (plantedMs == null) {
        await p.setInt(_kPlanted, planted.millisecondsSinceEpoch);
      }

      final int? wateredMs = p.getInt(_kWatered);
      profile.value = PlantProfile(
        species: species,
        plantedOn: planted,
        lastWatered: wateredMs == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(wateredMs),
        loaded: true,
      );
      _loaded = true;
    } catch (e) {
      debugPrint('PlantProfileStore.load: $e');
      profile.value = profile.value.copyWith(loaded: true);
    }
  }

  /// Records a watering whenever the pump goes from off to on - whether the
  /// app switched it or the board did it by itself - so "Last watered" is
  /// true for automatic watering too, not just button presses.
  void watchPump() {
    if (_watching) return;
    _watching = true;
    final ValueNotifier<DeviceTelemetry> t = TelemetryService.instance.telemetry;
    t.addListener(() {
      final DeviceTelemetry now = t.value;
      if (!now.loaded) return;
      final bool pump = now.controls.pump;
      if (_lastPump == false && pump) unawaited(markWatered());
      _lastPump = pump;
    });
  }

  Future<void> markWatered([DateTime? at]) async {
    final DateTime when = at ?? DateTime.now();
    profile.value = profile.value.copyWith(lastWatered: when);
    try {
      final SharedPreferences p = await SharedPreferences.getInstance();
      await p.setInt(_kWatered, when.millisecondsSinceEpoch);
    } catch (e) {
      debugPrint('PlantProfileStore.markWatered: $e');
    }
  }

  Future<void> save({
    required PlantSpecies species,
    required DateTime plantedOn,
  }) async {
    profile.value = profile.value.copyWith(
      species: species,
      plantedOn: plantedOn,
      loaded: true,
    );
    try {
      final SharedPreferences p = await SharedPreferences.getInstance();
      await p.setString(_kSpecies, species.id);
      await p.setInt(_kPlanted, plantedOn.millisecondsSinceEpoch);
    } catch (e) {
      debugPrint('PlantProfileStore.save: $e');
    }
    onChanged?.call();
  }
}

/// "Yesterday, 10:30 am" / "Today, 8:05 pm" / "12 Sep, 7:00 am".
String friendlyWhen(DateTime? t) {
  if (t == null) return 'Not yet';
  final DateTime now = DateTime.now();
  final DateTime today = DateTime(now.year, now.month, now.day);
  final DateTime day = DateTime(t.year, t.month, t.day);
  final int diff = today.difference(day).inDays;

  final int h12 = t.hour % 12 == 0 ? 12 : t.hour % 12;
  final String mm = t.minute.toString().padLeft(2, '0');
  final String clock = '$h12:$mm ${t.hour < 12 ? 'am' : 'pm'}';

  if (diff == 0) return 'Today, $clock';
  if (diff == 1) return 'Yesterday, $clock';
  const List<String> months = <String>[
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  return '${t.day} ${months[t.month - 1]}, $clock';
}
