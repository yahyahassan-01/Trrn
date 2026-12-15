import 'package:material_ui/material_ui.dart';

/// What the SIM phone knows about the ESP32 board.
class BoardState {
  const BoardState({
    this.found = false,
    this.bluetooth = '',
    this.wifi = '',
    this.firmware = '',
  });

  factory BoardState.fromJson(Object? json) {
    final m = json is Map ? json : const {};
    return BoardState(
      found: m['found'] == true,
      bluetooth: '${m['bluetooth'] ?? ''}',
      wifi: '${m['wifi'] ?? ''}',
      firmware: '${m['firmware'] ?? ''}',
    );
  }

  final bool found;

  /// connected, known or unpaired.
  final String bluetooth;
  final String wifi;
  final String firmware;
}

/// One of the supported call-audio modes on the SIM phone:
///  - `root`: direct two-way audio using root privileges on the SIM phone.
///  - `shizuku`: the same audio helper, run as the shell user through
///    Shizuku (no root).
///  - `board`: ESP32 Classic Bluetooth HFP bridge (USB OTG or Wi-Fi).
class AudioChoice {
  const AudioChoice(this.value, this.title, this.icon, this.info);
  final String value;
  final String title;
  final IconData icon;

  /// What the choice does and its limits, shown from the (i) button.
  final String info;

  static const all = [
    AudioChoice(
      'root',
      'Root mode',
      Icons.admin_panel_settings_outlined,
      'Two-way call audio straight from the SIM phone with root '
          '(you hear the caller on your other phone, and if the device supports Telephony TX your voice reaches the call too), '
          'with keypad, mute and hold and no extra hardware.\n\n'
          'Needs a rooted phone (Magisk or KernelSU).',
    ),
    AudioChoice(
      'shizuku',
      'Shizuku mode',
      Icons.shield_outlined,
      'Call audio from the SIM phone with no root and no hardware, '
          'through Shizuku (or Shizuku Next), which gives Trrn adb rights.\n\n'
          'Install Shizuku and start it (wireless debugging or cable), then allow Trrn in it. '
          'On Samsung turn off "Block USB while locked" so Shizuku does not stop when the screen locks.\n\n'
          'Whether your voice reaches the call depends on the phone itself, and we are still testing it.',
    ),
    AudioChoice(
      'board',
      'ESP mode',
      Icons.memory_outlined,
      'An ESP32 board connects to the SIM phone as a Bluetooth headset (HFP), '
          'so call audio passes through it both ways and the SIM phone stays silent.\n\n'
          'You can connect it over OTG or Wi-Fi, and set it up and update it from "ESP board setup".',
    ),
  ];

  /// A one-line state under the choice, given the SIM phone's state.
  static String status(
    String value,
    bool root, [
    BoardState board = const BoardState(),
    bool rootGranted = false,
    bool rootTelephonyTx = false,
    String shizuku = 'not_installed',
  ]) => switch (value) {
    'root' =>
      !root
          ? 'No root, or Trrn has no root permission (Magisk / KernelSU)'
          : rootGranted && rootTelephonyTx
          ? 'Ready · two-way audio'
          : rootGranted
          ? 'Root works · listen only (try during a call to test Telephony TX)'
          : 'Available · tap to set up and test root',
    'shizuku' => switch (shizuku) {
      'ready' => 'Ready · Shizuku is running and allows Trrn',
      'no_permission' => 'Shizuku is running · allow Trrn in it',
      'not_running' =>
        'Shizuku is installed but not running · start it from its app',
      'too_old' => 'Shizuku is out of date · update it',
      _ => 'Shizuku is not installed',
    },
    'board' =>
      !board.found
          ? 'Waiting for the board (open ESP board setup)'
          : board.bluetooth == 'connected'
          ? 'Ready · two-way audio'
          : 'Board connected · pair it over Bluetooth from ESP setup',
    _ => '',
  };

  static bool usable(
    String value,
    bool root, [
    BoardState board = const BoardState(),
    String shizuku = 'not_installed',
  ]) => switch (value) {
    'root' => root,
    'shizuku' => shizuku == 'ready' || shizuku == 'no_permission',
    'board' => true,
    _ => false,
  };
}
