import 'dart:io';

import 'package:flutter/material.dart';

import 'app_shell.dart';
import 'app_ui.dart';
import 'auth_service.dart';
import 'connect_screen.dart';
import 'my_plant_screen.dart';
import 'notifications_screen.dart';
import 'photo_store.dart';
import 'settings_screen.dart';

// ===========================================================================
//  The slide menu from the Figma: who is signed in, then My Plant, Settings
//  and Log out. Connect device is added because the My Plant tab used to be
//  the only way back to pairing, and it now opens the plant page instead.
// ===========================================================================

class AppDrawer extends StatefulWidget {
  const AppDrawer({super.key, required this.current});

  /// The screen the menu was opened from, so tapping it just closes the menu
  /// instead of stacking a second copy.
  final AppTab current;

  @override
  State<AppDrawer> createState() => _AppDrawerState();
}

class _AppDrawerState extends State<AppDrawer> {
  String _name = '';

  @override
  void initState() {
    super.initState();
    _loadName();
    PhotoStore.instance.load();
  }

  Future<void> _editProfile() async {
    final bool saved = await showEditProfileDialog(context, currentName: _name);
    if (saved) await _loadName();
  }

  Future<void> _loadName() async {
    final String? n = await safeUsername();
    if (mounted && n != null && n.isNotEmpty) setState(() => _name = n);
  }

  /// Closes the menu, then opens [route]. The navigator is captured first
  /// because this widget's own context goes away with the menu.
  void _go(Route<void> Function() route) {
    final NavigatorState nav = Navigator.of(context);
    nav.pop();
    nav.push(route());
  }

  void _tab(AppTab tab) {
    final NavigatorState nav = Navigator.of(context);
    nav.pop();
    goToTabWith(nav, tab);
  }

  @override
  Widget build(BuildContext context) {
    final double w = MediaQuery.of(context).size.width;
    final String email = safeEmail();

    return Drawer(
      width: w * 0.62,
      backgroundColor: Colors.transparent,
      shape: const RoundedRectangleBorder(),
      child: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: <Color>[Color(0xFF213D14), Color(0xFF4E8A27), Color(0xFF6BA53A)],
            stops: <double>[0.0, 0.45, 1.0],
          ),
        ),
        child: SafeArea(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: AppMetrics.s(w, 14)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Align(
                  alignment: Alignment.centerRight,
                  child: PressableScale(
                    pressedScale: 0.88,
                    onTap: () => _go(NotificationsScreen.route),
                    child: Padding(
                      padding: EdgeInsets.all(AppMetrics.s(w, 8)),
                      child: Icon(
                        Icons.notifications_rounded,
                        color: Colors.white,
                        size: AppMetrics.s(w, 20),
                      ),
                    ),
                  ),
                ),
                Center(
                  child: PressableScale(
                    pressedScale: 0.94,
                    onTap: _editProfile,
                    child: Stack(
                      children: <Widget>[
                        ProfileAvatar(size: AppMetrics.s(w, 64)),
                        Positioned(
                          right: 0,
                          bottom: 0,
                          child: Container(
                            padding: EdgeInsets.all(AppMetrics.s(w, 3)),
                            decoration: const BoxDecoration(
                              shape: BoxShape.circle,
                              color: Colors.white,
                            ),
                            child: Icon(
                              Icons.edit_rounded,
                              size: AppMetrics.s(w, 12),
                              color: const Color(0xFF3E7A1F),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                SizedBox(height: AppMetrics.s(w, 10)),
                Text(
                  _name.isEmpty ? 'PlantGuard user' : _name,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: AppMetrics.s(w, 14),
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
                if (email.isNotEmpty)
                  Text(
                    email,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: AppMetrics.s(w, 10.5),
                      color: const Color(0xB3FFFFFF),
                    ),
                  ),
                SizedBox(height: AppMetrics.s(w, 16)),
                Container(height: 1, color: const Color(0x66FFFFFF)),
                SizedBox(height: AppMetrics.s(w, 16)),
                _item(w, Icons.person_rounded, 'Edit Profile', _editProfile),
                _item(w, Icons.eco_rounded, 'My Plant', () {
                  if (widget.current == AppTab.plant) {
                    Navigator.of(context).pop();
                  } else {
                    _tab(AppTab.plant);
                  }
                }),
                _item(w, Icons.settings_rounded, 'Settings', () {
                  if (widget.current == AppTab.settings) {
                    Navigator.of(context).pop();
                  } else {
                    _tab(AppTab.settings);
                  }
                }),
                _item(w, Icons.bluetooth_searching_rounded, 'Connect device',
                    () => _go(ConnectScreen.route)),
                _item(w, Icons.logout_rounded, 'Log out', () {
                  final NavigatorState nav = Navigator.of(context);
                  final BuildContext root = nav.context;
                  nav.pop();
                  signOutWithConfirm(root);
                }),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _item(double w, IconData icon, String label, VoidCallback onTap) {
    return Padding(
      padding: EdgeInsets.only(bottom: AppMetrics.s(w, 10)),
      child: PressableScale(
        pressedScale: 0.97,
        onTap: onTap,
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: AppMetrics.s(w, 14),
            vertical: AppMetrics.s(w, 11),
          ),
          decoration: BoxDecoration(
            color: const Color(0x1FFFFFFF),
            borderRadius: BorderRadius.circular(AppMetrics.s(w, 22)),
          ),
          child: Row(
            children: <Widget>[
              Icon(icon, color: Colors.white, size: AppMetrics.s(w, 18)),
              SizedBox(width: AppMetrics.s(w, 12)),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: AppMetrics.s(w, 12.5),
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Bottom-bar navigation. The stack is always home plus at most one tab on
/// top, so Home always means the dashboard (it used to pop to whatever tab
/// happened to be underneath) and tabs never pile up three deep.
void goToTab(BuildContext context, AppTab tab, {required AppTab current}) {
  if (tab == current) return;
  goToTabWith(Navigator.of(context), tab);
}

void goToTabWith(NavigatorState nav, AppTab tab) {
  bool isHome(Route<dynamic> r) =>
      r.settings.name == kDashboardRoute || r.isFirst;
  switch (tab) {
    case AppTab.home:
      nav.popUntil(isHome);
    case AppTab.plant:
      nav.pushAndRemoveUntil(MyPlantScreen.route(), isHome);
    case AppTab.settings:
      nav.pushAndRemoveUntil(SettingsScreen.route(), isHome);
  }
}

/// The signed-in email, or '' if there is none - or if Firebase is not up
/// at all, which should cost the menu a line of text, not the whole screen.
String safeEmail() {
  try {
    return AuthService.instance.currentUser?.email ?? '';
  } catch (e) {
    debugPrint('safeEmail: $e');
    return '';
  }
}

Future<String?> safeUsername() async {
  try {
    return await AuthService.instance.currentUsername();
  } catch (e) {
    debugPrint('safeUsername: $e');
    return null;
  }
}

/// The hamburger. A Builder, because opening the drawer needs a context
/// that sits underneath the Scaffold that owns it.
class MenuButton extends StatelessWidget {
  const MenuButton({super.key, required this.screenW, this.colour = Colors.white});

  final double screenW;
  final Color colour;

  @override
  Widget build(BuildContext context) {
    return Builder(
      builder: (BuildContext ctx) => PressableScale(
        pressedScale: 0.88,
        onTap: () {
          Scaffold.of(ctx).openDrawer();
        },
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: AppMetrics.s(screenW, 4)),
          child: Icon(
            Icons.menu_rounded,
            color: colour,
            size: AppMetrics.s(screenW, 24),
          ),
        ),
      ),
    );
  }
}

/// "Device Not Connected" from the Figma. Returns true if the user chose
/// Connect (the connect screen has already been opened by then).
Future<bool> showNotConnectedDialog(BuildContext context) async {
  final double w = MediaQuery.of(context).size.width;
  final NavigatorState nav = Navigator.of(context);

  final bool? go = await showDialog<bool>(
    context: context,
    barrierColor: const Color(0x80000000),
    builder: (BuildContext ctx) => Dialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppMetrics.s(w, 24)),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          AppMetrics.s(w, 20),
          AppMetrics.s(w, 22),
          AppMetrics.s(w, 20),
          AppMetrics.s(w, 20),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: AppMetrics.s(w, 52),
              height: AppMetrics.s(w, 52),
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: Color(0xFFD9A39C),
              ),
              child: Icon(
                Icons.close_rounded,
                color: const Color(0xFF8E1B10),
                size: AppMetrics.s(w, 34),
              ),
            ),
            SizedBox(height: AppMetrics.s(w, 12)),
            Text(
              'Device Not Connected',
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: AppMetrics.s(w, 16),
                fontWeight: FontWeight.w800,
                color: const Color(0xFF111111),
              ),
            ),
            SizedBox(height: AppMetrics.s(w, 8)),
            Text(
              'Connect to PlantGuard now to monitor your plants in real time.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: AppMetrics.s(w, 12),
                height: 1.45,
                color: const Color(0xFF8A8A8A),
              ),
            ),
            SizedBox(height: AppMetrics.s(w, 18)),
            Row(
              children: <Widget>[
                Expanded(
                  child: PressableScale(
                    onTap: () => Navigator.of(ctx).pop(false),
                    child: Container(
                      alignment: Alignment.center,
                      padding:
                          EdgeInsets.symmetric(vertical: AppMetrics.s(w, 11)),
                      decoration: BoxDecoration(
                        borderRadius:
                            BorderRadius.circular(AppMetrics.s(w, 22)),
                        border: Border.all(color: Colors.black, width: 1.4),
                      ),
                      child: Text(
                        'Cancel',
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: AppMetrics.s(w, 13),
                          fontWeight: FontWeight.w600,
                          color: Colors.black,
                        ),
                      ),
                    ),
                  ),
                ),
                SizedBox(width: AppMetrics.s(w, 12)),
                Expanded(
                  child: PressableScale(
                    onTap: () => Navigator.of(ctx).pop(true),
                    child: Container(
                      alignment: Alignment.center,
                      padding:
                          EdgeInsets.symmetric(vertical: AppMetrics.s(w, 12)),
                      decoration: BoxDecoration(
                        borderRadius:
                            BorderRadius.circular(AppMetrics.s(w, 22)),
                        color: const Color(0xFF5E8F2E),
                      ),
                      child: Text(
                        'Connect',
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: AppMetrics.s(w, 13),
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );

  if (go == true) {
    nav.push(ConnectScreen.route());
    return true;
  }
  return false;
}

/// Shown when a paired board has gone quiet on Wi-Fi: offers to reach it
/// over Bluetooth instead. Returns true when the user says yes.
Future<bool> showBluetoothFallbackDialog(BuildContext context) async {
  final double w = MediaQuery.of(context).size.width;

  final bool? go = await showDialog<bool>(
    context: context,
    barrierColor: const Color(0x80000000),
    builder: (BuildContext ctx) => Dialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppMetrics.s(w, 24)),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          AppMetrics.s(w, 20),
          AppMetrics.s(w, 22),
          AppMetrics.s(w, 20),
          AppMetrics.s(w, 20),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: AppMetrics.s(w, 52),
              height: AppMetrics.s(w, 52),
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: Color(0xFFCFE3B8),
              ),
              child: Icon(
                Icons.bluetooth_rounded,
                color: const Color(0xFF2F6B14),
                size: AppMetrics.s(w, 34),
              ),
            ),
            SizedBox(height: AppMetrics.s(w, 12)),
            Text(
              'PlantGuard is offline',
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: AppMetrics.s(w, 16),
                fontWeight: FontWeight.w800,
                color: const Color(0xFF111111),
              ),
            ),
            SizedBox(height: AppMetrics.s(w, 8)),
            Text(
              'It is not reaching the internet right now. If you are near it, '
              'connect over Bluetooth to keep seeing live readings.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: AppMetrics.s(w, 12),
                height: 1.45,
                color: const Color(0xFF8A8A8A),
              ),
            ),
            SizedBox(height: AppMetrics.s(w, 18)),
            Row(
              children: <Widget>[
                Expanded(
                  child: PressableScale(
                    onTap: () => Navigator.of(ctx).pop(false),
                    child: Container(
                      alignment: Alignment.center,
                      padding:
                          EdgeInsets.symmetric(vertical: AppMetrics.s(w, 11)),
                      decoration: BoxDecoration(
                        borderRadius:
                            BorderRadius.circular(AppMetrics.s(w, 22)),
                        border: Border.all(color: Colors.black, width: 1.4),
                      ),
                      child: Text(
                        'Not now',
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: AppMetrics.s(w, 13),
                          fontWeight: FontWeight.w600,
                          color: Colors.black,
                        ),
                      ),
                    ),
                  ),
                ),
                SizedBox(width: AppMetrics.s(w, 12)),
                Expanded(
                  child: PressableScale(
                    onTap: () => Navigator.of(ctx).pop(true),
                    child: Container(
                      alignment: Alignment.center,
                      padding:
                          EdgeInsets.symmetric(vertical: AppMetrics.s(w, 12)),
                      decoration: BoxDecoration(
                        borderRadius:
                            BorderRadius.circular(AppMetrics.s(w, 22)),
                        color: const Color(0xFF5E8F2E),
                      ),
                      child: Text(
                        'Use Bluetooth',
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: AppMetrics.s(w, 13),
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );

  return go == true;
}

/// The round profile picture: the saved photo, or a placeholder.
class ProfileAvatar extends StatelessWidget {
  const ProfileAvatar({super.key, required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    final PhotoStore store = PhotoStore.instance;
    return ValueListenableBuilder<int>(
      valueListenable: store.avatarVersion,
      builder: (BuildContext context, int version, Widget? _) {
        final File? f = store.avatar.value;
        return Container(
          width: size,
          height: size,
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            color: Color(0xFFE6E8E3),
          ),
          clipBehavior: Clip.antiAlias,
          child: f == null
              ? Icon(
                  Icons.person_rounded,
                  size: size * 0.66,
                  color: const Color(0xFF9EA39A),
                )
              : Image.file(
                  f,
                  key: ValueKey<int>(version),
                  fit: BoxFit.cover,
                  cacheWidth: (size * 3).round(),
                  errorBuilder: (BuildContext c, Object e, StackTrace? st) =>
                      Icon(
                    Icons.person_rounded,
                    size: size * 0.66,
                    color: const Color(0xFF9EA39A),
                  ),
                ),
        );
      },
    );
  }
}

/// "Edit Profile" from the Figma: picture, name and email. Returns true if
/// something was saved.
Future<bool> showEditProfileDialog(
  BuildContext context, {
  required String currentName,
}) async {
  final double w = MediaQuery.of(context).size.width;
  final TextEditingController name = TextEditingController(text: currentName);
  final String email = safeEmail();
  const Color ink = Color(0xFF15240F);
  const Color muted = Color(0xFF7A7A7A);
  const Color green = Color(0xFF5E8F2E);
  String? error;
  bool busy = false;
  bool changedPhoto = false;

  final bool? saved = await showDialog<bool>(
    context: context,
    barrierColor: const Color(0x80000000),
    builder: (BuildContext ctx) => StatefulBuilder(
      builder: (BuildContext ctx, StateSetter setLocal) {
        Future<void> changePhoto() async {
          final source = await pickImageSource(ctx);
          if (source == null) return;
          final String? err = await PhotoStore.instance.setAvatar(source);
          setLocal(() {
            error = err;
            if (err == null) changedPhoto = true;
          });
        }

        Future<void> save() async {
          if (busy) return;
          if (name.text.trim() == currentName.trim()) {
            Navigator.of(ctx).pop(changedPhoto);
            return;
          }
          setLocal(() {
            busy = true;
            error = null;
          });
          final String? err =
              await AuthService.instance.updateDisplayName(name.text);
          if (!ctx.mounted) return;
          if (err != null) {
            setLocal(() {
              busy = false;
              error = err;
            });
            return;
          }
          Navigator.of(ctx).pop(true);
        }

        InputDecoration field({Widget? suffix}) => InputDecoration(
              filled: true,
              fillColor: const Color(0xFFEFEFEF),
              isDense: true,
              contentPadding: EdgeInsets.symmetric(
                horizontal: AppMetrics.s(w, 16),
                vertical: AppMetrics.s(w, 13),
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppMetrics.s(w, 24)),
                borderSide: BorderSide.none,
              ),
              suffixIcon: suffix,
            );

        TextStyle label() => TextStyle(
              fontFamily: 'Inter',
              fontSize: AppMetrics.s(w, 12),
              color: muted,
            );

        return Dialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppMetrics.s(w, 26)),
          ),
          child: SingleChildScrollView(
            padding: EdgeInsets.all(AppMetrics.s(w, 18)),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    PressableScale(
                      pressedScale: 0.88,
                      onTap: () => Navigator.of(ctx).pop(changedPhoto),
                      child: Icon(
                        Icons.chevron_left_rounded,
                        size: AppMetrics.s(w, 26),
                        color: ink,
                      ),
                    ),
                    Expanded(
                      child: Text(
                        'Edit Profile',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: AppMetrics.s(w, 15.5),
                          fontWeight: FontWeight.w700,
                          color: ink,
                        ),
                      ),
                    ),
                    PressableScale(
                      pressedScale: 0.9,
                      onTap: save,
                      child: Text(
                        'Done',
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: AppMetrics.s(w, 13),
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF2F7DD1),
                        ),
                      ),
                    ),
                  ],
                ),
                SizedBox(height: AppMetrics.s(w, 14)),
                Center(
                  child: PressableScale(
                    pressedScale: 0.94,
                    onTap: changePhoto,
                    child: Stack(
                      children: <Widget>[
                        ProfileAvatar(size: AppMetrics.s(w, 86)),
                        Positioned(
                          right: 0,
                          bottom: 0,
                          child: Container(
                            padding: EdgeInsets.all(AppMetrics.s(w, 6)),
                            decoration: const BoxDecoration(
                              shape: BoxShape.circle,
                              color: Color(0xFFEDEDED),
                            ),
                            child: Icon(
                              Icons.photo_camera_rounded,
                              size: AppMetrics.s(w, 16),
                              color: muted,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (PhotoStore.instance.avatar.value != null)
                  Center(
                    child: TextButton(
                      onPressed: () async {
                        await PhotoStore.instance.removeAvatar();
                        setLocal(() => changedPhoto = true);
                      },
                      child: Text(
                        'Remove photo',
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: AppMetrics.s(w, 11),
                          color: muted,
                        ),
                      ),
                    ),
                  ),
                SizedBox(height: AppMetrics.s(w, 10)),
                Text('Name', style: label()),
                SizedBox(height: AppMetrics.s(w, 6)),
                TextField(
                  controller: name,
                  textCapitalization: TextCapitalization.words,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: AppMetrics.s(w, 13.5),
                    color: ink,
                  ),
                  decoration: field(
                    suffix: IconButton(
                      onPressed: () => name.clear(),
                      icon: const Icon(Icons.close_rounded, color: ink),
                    ),
                  ),
                ),
                SizedBox(height: AppMetrics.s(w, 12)),
                Text('Email', style: label()),
                SizedBox(height: AppMetrics.s(w, 6)),
                TextField(
                  controller: TextEditingController(text: email),
                  readOnly: true,
                  enabled: false,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: AppMetrics.s(w, 13.5),
                    color: muted,
                  ),
                  decoration: field(
                    suffix: const Icon(Icons.lock_outline_rounded),
                  ),
                ),
                SizedBox(height: AppMetrics.s(w, 6)),
                Text(
                  'Your email and sign-in username stay the same.',
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: AppMetrics.s(w, 10),
                    color: muted,
                  ),
                ),
                if (error != null) ...<Widget>[
                  SizedBox(height: AppMetrics.s(w, 8)),
                  Text(
                    error!,
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: AppMetrics.s(w, 11),
                      color: const Color(0xFFC0392B),
                    ),
                  ),
                ],
                SizedBox(height: AppMetrics.s(w, 18)),
                PressableScale(
                  pressedScale: 0.97,
                  onTap: busy ? null : save,
                  child: Container(
                    alignment: Alignment.center,
                    padding:
                        EdgeInsets.symmetric(vertical: AppMetrics.s(w, 13)),
                    decoration: BoxDecoration(
                      color: green,
                      borderRadius: BorderRadius.circular(AppMetrics.s(w, 24)),
                    ),
                    child: busy
                        ? SizedBox(
                            width: AppMetrics.s(w, 18),
                            height: AppMetrics.s(w, 18),
                            child: const CircularProgressIndicator(
                              strokeWidth: 2.2,
                              color: Colors.white,
                            ),
                          )
                        : Text(
                            'Save Changes',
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
      },
    ),
  );
  return saved ?? false;
}
