import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

import 'app_shell.dart';
import 'app_sound.dart';
import 'app_ui.dart';
import 'photo_store.dart' show pickImageSource;
import 'plant_ai.dart';
import 'plant_profile.dart';

/// "Add your own plant": a photo, a name, and an AI-written care guide the
/// user can check and edit. Returns the saved [PlantSpecies].
class CustomPlantScreen extends StatefulWidget {
  const CustomPlantScreen({super.key, this.editing});

  /// An existing custom plant to edit, or null for a new one.
  final PlantSpecies? editing;

  static Route<PlantSpecies?> route({PlantSpecies? editing}) =>
      slideSideRoute<PlantSpecies?>(CustomPlantScreen(editing: editing));

  @override
  State<CustomPlantScreen> createState() => _CustomPlantScreenState();
}

class _CustomPlantScreenState extends State<CustomPlantScreen> {
  final ImagePicker _picker = ImagePicker();

  File? _photo;
  bool _thinking = false;
  String? _aiNote;

  // Fields the user sees and can edit.
  final Map<String, TextEditingController> _text = <String, TextEditingController>{
    for (final String k in <String>[
      'name', 'scientific', 'description', 'origin', 'light', 'water',
      'temperature', 'humidity', 'soil', 'important',
    ])
      k: TextEditingController(),
  };
  final Map<String, TextEditingController> _num = <String, TextEditingController>{
    'moistureLow': TextEditingController(text: '35'),
    'moistureHigh': TextEditingController(text: '75'),
    'tempLow': TextEditingController(text: '18'),
    'tempHigh': TextEditingController(text: '30'),
    'humidityLow': TextEditingController(text: '40'),
    'humidityHigh': TextEditingController(text: '80'),
  };

  // Filled by the AI, kept without cluttering the form.
  final Map<String, Object?> _extra = <String, Object?>{};

  @override
  void initState() {
    super.initState();
    final PlantSpecies? e = widget.editing;
    if (e != null) _fill(e.toJson());
    if (e?.photoPath != null && File(e!.photoPath!).existsSync()) {
      _photo = File(e.photoPath!);
    }
  }

  @override
  void dispose() {
    for (final TextEditingController c in <TextEditingController>[
      ..._text.values,
      ..._num.values,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  void _fill(Map<String, Object?> j) {
    for (final MapEntry<String, TextEditingController> e in _text.entries) {
      final Object? v = j[e.key];
      if (v is String && v.trim().isNotEmpty) e.value.text = v.trim();
    }
    for (final MapEntry<String, TextEditingController> e in _num.entries) {
      final Object? v = j[e.key];
      if (v is num) e.value.text = v.round().toString();
    }
    for (final String k in <String>[
      'family', 'type', 'difficulty', 'bestLocation',
      'environmentBest', 'environmentAvoid', 'appearance',
    ]) {
      if (j[k] is String) _extra[k] = j[k];
    }
  }

  Future<void> _pickPhoto() async {
    final ImageSource? src = await pickImageSource(context);
    if (src == null) return;
    try {
      final XFile? x = await _picker.pickImage(
        source: src,
        maxWidth: 1024,
        maxHeight: 1024,
        imageQuality: 85,
      );
      if (x == null || !mounted) return;
      setState(() => _photo = File(x.path));
      // A new photo is the best moment to ask - the user expects it.
      await _askAi();
    } catch (e) {
      debugPrint('CustomPlant photo: $e');
    }
  }

  Future<void> _askAi() async {
    if (_thinking) return;
    setState(() {
      _thinking = true;
      _aiNote = null;
    });
    try {
      final Uint8List? bytes = _photo == null ? null : await _photo!.readAsBytes();
      final Map<String, Object?> j = await PlantAi.identify(
        photo: bytes,
        name: _text['name']!.text,
      );
      if (!mounted) return;
      setState(() {
        _fill(j);
        final double c = (j['confidence'] as num?)?.toDouble() ?? 1;
        _aiNote = c < 0.5
            ? 'Not fully sure this is ${_text['name']!.text}. Check the name, '
                'fix it if needed, then tap "Ask AI" again.'
            : 'Filled in by AI - check it and edit anything that looks off.';
      });
      await AppSound.instance.success();
    } catch (e) {
      if (!mounted) return;
      setState(() => _aiNote = e.toString());
      await AppSound.instance.error();
    } finally {
      if (mounted) setState(() => _thinking = false);
    }
  }

  Future<void> _save() async {
    final String name = _text['name']!.text.trim();
    if (name.isEmpty) {
      setState(() => _aiNote = 'Give your plant a name first.');
      return;
    }
    final String id = widget.editing?.id ??
        'custom_${DateTime.now().millisecondsSinceEpoch}';

    // Keep the photo in the app's own folder so it survives the gallery
    // being cleaned up.
    String? photoPath = widget.editing?.photoPath;
    if (_photo != null && _photo!.path != photoPath) {
      try {
        final Directory base = await getApplicationDocumentsDirectory();
        final Directory d = Directory('${base.path}${Platform.pathSeparator}plants');
        if (!d.existsSync()) await d.create(recursive: true);
        final File f = await _photo!
            .copy('${d.path}${Platform.pathSeparator}$id.jpg');
        await FileImage(f).evict();
        photoPath = f.path;
      } catch (e) {
        debugPrint('CustomPlant save photo: $e');
      }
    }

    double n(String k, double d) => double.tryParse(_num[k]!.text.trim()) ?? d;
    final PlantSpecies s = PlantSpecies.fromJson(<String, Object?>{
      ..._extra,
      for (final MapEntry<String, TextEditingController> e in _text.entries)
        e.key: e.value.text.trim(),
      'id': id,
      'tint': 0xFF66BB6A,
      'moistureLow': n('moistureLow', 35),
      'moistureHigh': n('moistureHigh', 75),
      'tempLow': n('tempLow', 18),
      'tempHigh': n('tempHigh', 30),
      'humidityLow': n('humidityLow', 40),
      'humidityHigh': n('humidityHigh', 80),
      'photoPath': photoPath,
    });
    await PlantProfileStore.instance.putCustom(s);
    if (mounted) Navigator.of(context).pop(s);
  }

  // ---------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final double w = MediaQuery.of(context).size.width;
    final double side = AppMetrics.s(w, 20);

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: ListView(
          padding: EdgeInsets.fromLTRB(side, AppMetrics.s(w, 12), side, 32),
          children: <Widget>[
            Row(
              children: <Widget>[
                PressableScale(
                  pressedScale: 0.88,
                  onTap: () => Navigator.of(context).maybePop(),
                  child: Icon(Icons.arrow_back_rounded,
                      size: AppMetrics.s(w, 22), color: DashColours.ink),
                ),
                SizedBox(width: AppMetrics.s(w, 12)),
                Text(
                  widget.editing == null ? 'Add your own plant' : 'Edit plant',
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: AppMetrics.s(w, 19),
                    fontWeight: FontWeight.w800,
                    color: DashColours.ink,
                  ),
                ),
              ],
            ),
            SizedBox(height: AppMetrics.s(w, 14)),

            // Photo + AI, side by side so the form starts higher up.
            _card(
              w,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  PressableScale(
                    pressedScale: 0.96,
                    onTap: _pickPhoto,
                    child: Container(
                      width: AppMetrics.s(w, 112),
                      height: AppMetrics.s(w, 132),
                      decoration: BoxDecoration(
                        color: DashColours.cardSoft,
                        borderRadius: BorderRadius.circular(AppMetrics.s(w, 18)),
                        border: Border.all(color: DashColours.stroke),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: _photo == null
                          ? Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: <Widget>[
                                Icon(Icons.add_a_photo_rounded,
                                    size: AppMetrics.s(w, 28),
                                    color: DashColours.accent),
                                SizedBox(height: AppMetrics.s(w, 6)),
                                Text(
                                  'Add photo',
                                  style: TextStyle(
                                    fontFamily: 'Inter',
                                    fontSize: AppMetrics.s(w, 11),
                                    fontWeight: FontWeight.w600,
                                    color: DashColours.ink,
                                  ),
                                ),
                              ],
                            )
                          : Stack(
                              fit: StackFit.expand,
                              children: <Widget>[
                                Image.file(_photo!, fit: BoxFit.cover),
                                Positioned(
                                  right: AppMetrics.s(w, 6),
                                  bottom: AppMetrics.s(w, 6),
                                  child: Container(
                                    padding: EdgeInsets.all(AppMetrics.s(w, 5)),
                                    decoration: const BoxDecoration(
                                      color: Color(0x99000000),
                                      shape: BoxShape.circle,
                                    ),
                                    child: Icon(Icons.edit_rounded,
                                        size: AppMetrics.s(w, 13),
                                        color: Colors.white),
                                  ),
                                ),
                              ],
                            ),
                    ),
                  ),
                  SizedBox(width: AppMetrics.s(w, 14)),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          'Snap it, AI fills the rest',
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: AppMetrics.s(w, 14),
                            fontWeight: FontWeight.w800,
                            color: DashColours.ink,
                          ),
                        ),
                        SizedBox(height: AppMetrics.s(w, 4)),
                        Text(
                          'Take a photo or type the name, and the AI writes '
                          'its care guide. You can edit everything.',
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: AppMetrics.s(w, 11),
                            height: 1.35,
                            color: DashColours.inkMuted,
                          ),
                        ),
                        SizedBox(height: AppMetrics.s(w, 10)),
                        PressableScale(
                          pressedScale: 0.97,
                          onTap: _thinking ? null : _askAi,
                          child: Container(
                            alignment: Alignment.center,
                            padding: EdgeInsets.symmetric(
                                vertical: AppMetrics.s(w, 10)),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius:
                                  BorderRadius.circular(AppMetrics.s(w, 20)),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                if (_thinking)
                                  SizedBox(
                                    width: AppMetrics.s(w, 14),
                                    height: AppMetrics.s(w, 14),
                                    child: const CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Color(0xFF2F6B14),
                                    ),
                                  )
                                else
                                  Icon(Icons.auto_awesome_rounded,
                                      size: AppMetrics.s(w, 16),
                                      color: const Color(0xFF2F6B14)),
                                SizedBox(width: AppMetrics.s(w, 6)),
                                Text(
                                  _thinking ? 'Asking the AI…' : 'Ask AI',
                                  style: TextStyle(
                                    fontFamily: 'Inter',
                                    fontSize: AppMetrics.s(w, 12.5),
                                    fontWeight: FontWeight.w700,
                                    color: const Color(0xFF2F6B14),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (_aiNote != null) ...<Widget>[
              SizedBox(height: AppMetrics.s(w, 8)),
              Container(
                padding: EdgeInsets.symmetric(
                  horizontal: AppMetrics.s(w, 12),
                  vertical: AppMetrics.s(w, 9),
                ),
                decoration: BoxDecoration(
                  color: DashColours.cardSoft,
                  borderRadius: BorderRadius.circular(AppMetrics.s(w, 12)),
                  border: Border.all(color: DashColours.stroke),
                ),
                child: Text(
                  _aiNote!,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: AppMetrics.s(w, 11),
                    height: 1.35,
                    color: DashColours.inkSoft,
                  ),
                ),
              ),
            ],
            SizedBox(height: AppMetrics.s(w, 12)),

            // About
            _card(
              w,
              title: 'About',
              child: Column(
                children: <Widget>[
                  _field(w, 'Plant name', _text['name']!),
                  _field(w, 'Scientific name', _text['scientific']!),
                  _field(w, 'Description', _text['description']!, lines: 3),
                  _field(w, 'Origin', _text['origin']!, last: true),
                ],
              ),
            ),
            SizedBox(height: AppMetrics.s(w, 12)),

            // Care: short answers two per row
            _card(
              w,
              title: 'Care guide',
              child: Column(
                children: <Widget>[
                  _pair(w, _field(w, 'Light', _text['light']!),
                      _field(w, 'Water', _text['water']!)),
                  _pair(w, _field(w, 'Temperature', _text['temperature']!),
                      _field(w, 'Humidity', _text['humidity']!)),
                  _field(w, 'Soil', _text['soil']!),
                  _field(w, 'Good to know', _text['important']!,
                      lines: 2, last: true),
                ],
              ),
            ),
            SizedBox(height: AppMetrics.s(w, 12)),

            // Ranges
            _card(
              w,
              title: 'Healthy ranges',
              subtitle: 'PlantGuard checks the readings against these.',
              child: Column(
                children: <Widget>[
                  _range(w, 'Soil moisture', '%', 'moistureLow', 'moistureHigh'),
                  _range(w, 'Temperature', '°C', 'tempLow', 'tempHigh'),
                  _range(w, 'Humidity', '%', 'humidityLow', 'humidityHigh',
                      last: true),
                ],
              ),
            ),
            SizedBox(height: AppMetrics.s(w, 16)),

            PressableScale(
              pressedScale: 0.97,
              onTap: _save,
              child: Container(
                alignment: Alignment.center,
                padding: EdgeInsets.symmetric(vertical: AppMetrics.s(w, 14)),
                decoration: BoxDecoration(
                  color: const Color(0xFF5E8F2E),
                  borderRadius: BorderRadius.circular(AppMetrics.s(w, 24)),
                ),
                child: Text(
                  'Save plant',
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: AppMetrics.s(w, 14),
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  InputDecoration _deco(double w, String label) => InputDecoration(
        labelText: label,
        labelStyle: TextStyle(
          fontFamily: 'Inter',
          fontSize: AppMetrics.s(w, 12),
          color: DashColours.ink.withValues(alpha: 0.7),
        ),
        filled: true,
        fillColor: DashColours.cardSoft,
        isDense: true,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppMetrics.s(w, 14)),
          borderSide: BorderSide(color: DashColours.stroke),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppMetrics.s(w, 14)),
          borderSide: BorderSide(color: DashColours.stroke),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppMetrics.s(w, 14)),
          borderSide: const BorderSide(color: Colors.white),
        ),
      );

  /// A frosted card grouping part of the form, like the cards on the dashboard.
  Widget _card(double w,
      {String? title, String? subtitle, required Widget child}) {
    return Container(
      padding: EdgeInsets.all(AppMetrics.s(w, 14)),
      decoration: BoxDecoration(
        color: DashColours.card,
        borderRadius: BorderRadius.circular(AppMetrics.s(w, 20)),
        border: Border.all(color: DashColours.stroke),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (title != null) ...<Widget>[
            Text(
              title,
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: AppMetrics.s(w, 13.5),
                fontWeight: FontWeight.w800,
                color: DashColours.ink,
              ),
            ),
            if (subtitle != null)
              Padding(
                padding: EdgeInsets.only(top: AppMetrics.s(w, 2)),
                child: Text(
                  subtitle,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: AppMetrics.s(w, 11),
                    color: DashColours.inkMuted,
                  ),
                ),
              ),
            SizedBox(height: AppMetrics.s(w, 10)),
          ],
          child,
        ],
      ),
    );
  }

  Widget _pair(double w, Widget a, Widget b) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(child: a),
          SizedBox(width: AppMetrics.s(w, 8)),
          Expanded(child: b),
        ],
      );

  Widget _field(double w, String label, TextEditingController c,
      {int lines = 1, bool last = false}) {
    return Padding(
      padding: EdgeInsets.only(bottom: last ? 0 : AppMetrics.s(w, 8)),
      child: TextField(
        controller: c,
        minLines: lines,
        maxLines: lines == 1 ? 1 : 6,
        style: TextStyle(
          fontFamily: 'Inter',
          fontSize: AppMetrics.s(w, 13),
          color: DashColours.ink,
        ),
        cursorColor: Colors.white,
        decoration: _deco(w, label),
      ),
    );
  }

  Widget _range(double w, String label, String unit, String lo, String hi,
      {bool last = false}) {
    Widget box(String k, String hint) => SizedBox(
          width: AppMetrics.s(w, 70),
          child: TextField(
            controller: _num[k],
            keyboardType: TextInputType.number,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: AppMetrics.s(w, 13),
              fontWeight: FontWeight.w700,
              color: DashColours.ink,
            ),
            cursorColor: Colors.white,
            decoration: _deco(w, hint),
          ),
        );
    return Padding(
      padding: EdgeInsets.only(bottom: last ? 0 : AppMetrics.s(w, 8)),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              '$label ($unit)',
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: AppMetrics.s(w, 12),
                fontWeight: FontWeight.w600,
                color: DashColours.inkSoft,
              ),
            ),
          ),
          box(lo, 'Min'),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: AppMetrics.s(w, 6)),
            child: Text('–',
                style: TextStyle(color: DashColours.inkMuted, fontSize: AppMetrics.s(w, 14))),
          ),
          box(hi, 'Max'),
        ],
      ),
    );
  }
}
