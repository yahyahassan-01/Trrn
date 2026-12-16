import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../callkit.dart';
import '../client_service.dart';
import '../protocol.dart' show isUssdCode;
import '../ui/audio_ui.dart';
import '../ui/glass.dart';
import '../ui/glass_android.dart';
import '../ui/incall_ui.dart';
import '../ui/messages_ui.dart';
import '../ui/phone_views.dart';
import '../ui/sim_ui.dart';
import '../ui/toast.dart';
import 'recordings_screen.dart';

/// The screen on the phone the user carries.
class ClientScreen extends StatefulWidget {
  const ClientScreen({super.key, required this.onChangeRole});

  final VoidCallback onChangeRole;

  @override
  State<ClientScreen> createState() => _ClientScreenState();
}

class _ClientScreenState extends State<ClientScreen>
    with WidgetsBindingObserver {
  final _client = ClientService.instance;
  late final _inCall = NativeInCall(_client);
  // Tabs, first on the right: keypad (opens first), recents, contacts, then
  // messages.
  static const _recentsTab = 0;
  static const _contactsTab = 1;
  static const _messagesTab = 2;
  static const _keypadTab = 3;
  int _tab = _keypadTab;

  List<RecentRow> _recentRows = const [];
  Object? _rowsFrom;

  /// Recents rows, rebuilt only when the call log or the contacts change.
  List<RecentRow> get _rows {
    final groups = _client.recents.groups;
    final contacts = _client.contacts.merged();
    if (!identical(_rowsFrom, groups) ||
        !identical(_rowsContacts, contacts) ||
        !identical(_rowsSims, _client.sims)) {
      _rowsFrom = groups;
      _rowsContacts = contacts;
      _rowsSims = _client.sims;
      _recentRows = [
        for (final g in groups)
          RecentRow(
            group: g,
            name: _client.nameForCall(g.latest),
            sim: _client.simBadge(g.latest.subId),
            subtitle: switch (g.latest.type) {
              'outgoing' => 'Outgoing',
              'missed' => 'Missed call',
              'rejected' => 'Declined call',
              _ => 'Incoming',
            },
          ),
      ];
    }
    return _recentRows;
  }

  Object? _rowsContacts;
  Object? _rowsSims;

  /// The home-screen widget shows the same numbers as the tab bar, so push
  /// them over to the Android side whenever they change.
  static const _widgetChannel = MethodChannel('trrn/widget');
  int _widgetUnread = -1;
  int _widgetMissed = -1;
  bool? _widgetConnected;

  void _pushWidget() {
    if (!Platform.isAndroid) return;
    final unread = _client.messages.unreadCount;
    final missed = _client.recents.unseenMissed;
    final connected = _client.state == LinkState.connected;
    if (unread == _widgetUnread &&
        missed == _widgetMissed &&
        connected == _widgetConnected) {
      return;
    }
    _widgetUnread = unread;
    _widgetMissed = missed;
    _widgetConnected = connected;
    unawaited(
      _widgetChannel
          .invokeMethod<void>('update', {
            'status': connected
                ? 'Connected · ${_client.hostName}'
                : 'Connecting…',
            'unread': unread,
            'missed': missed,
          })
          .catchError((Object _) {}),
    );
  }

  /// Lets the user choose how call audio travels (set on the SIM phone).
  Future<void> _pickAudioMethod() async {
    final picked = await pickAudioMethod(context, _client);
    if (picked != null) _client.setAudioMethod(picked);
  }

  /// Deletes swiped Recents rows, with a few seconds to undo before the SIM
  /// phone's call log is changed.
  Future<void> _deleteRecents(List<int> ids) async {
    await _client.hideRecents(ids);
    if (!mounted) return;
    final undone = await showToast(
      context,
      ids.length > 1 ? 'Deleted ${ids.length} calls' : 'Call deleted',
      action: 'Undo',
    );
    if (undone) {
      await _client.undoDeleteRecents(ids);
    } else {
      _client.confirmDeleteRecents(ids);
    }
  }

  /// Calls a number, asking which SIM first when the settings say so.
  /// A USSD code (like *100#) is run on the SIM phone instead of called.
  Future<void> _dial(String number) async {
    int? subId;
    // The line picked on this phone wins; ask only when none is picked and
    // the SIM phone is set to ask.
    if (_client.askCallSim && _client.callSim <= 0) {
      subId = await pickSim(context, _client.sims, 'Call from which line?');
      if (subId == null) return;
    }
    final ussd = isUssdCode(number);
    _client.dial(number, subId: subId);
    if (ussd && _client.ussdPending.isNotEmpty && mounted) {
      unawaited(showToast(context, 'Sending ${number.trim()}…'));
    }
  }

  /// Opens the conversation with a number, from a contact's Send message or
  /// a keypad match.
  Future<void> _message(String number) async {
    await openChat(context, _client, address: number);
  }

  /// Picks the line every call goes out on, from the keypad header.
  Future<void> _pickCallLine(int current) async {
    if (_client.sims.length < 2) return;
    final picked = await pickSim(
      context,
      _client.sims,
      'Calls go out on which line?',
    );
    if (picked == null || !mounted) return;
    await _client.setCallSim(picked);
    if (!mounted) return;
    final sim = _client.sims.where((s) => s.subId == picked).firstOrNull;
    unawaited(
      showToast(
        context,
        sim == null ? 'Line set' : 'Calls on line ${sim.badge}',
      ),
    );
  }

  /// Saves a typed number into the SIM phone's own contacts app.
  Future<void> _saveContact(String number) async {
    final field = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Save to contacts'),
        content: TextField(
          controller: field,
          autofocus: true,
          textDirection: TextDirection.rtl,
          decoration: const InputDecoration(labelText: 'Name'),
          onSubmitted: (v) => Navigator.pop(context, v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, field.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    field.dispose();
    if (name == null || !mounted) return;
    _client.saveContact(name, number);
    unawaited(showToast(context, 'Saving to the SIM phone…'));
  }

  /// Shows the network's answer to a USSD code run on the SIM phone.
  void _showUssdResult(String code, bool ok, String text) {
    if (!mounted) return;
    final message = ok
        ? (text.trim().isEmpty ? 'Code accepted' : text)
        : switch (text) {
            'offline' => 'Not connected to the SIM phone',
            'timeout' => 'The network did not answer',
            'unavailable' => 'Codes are not available on this line now',
            'network' => 'The network rejected the code',
            _ => 'Code failed ($text)',
          };
    showDialog<void>(
      context: context,
      builder: (context) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text(code, textDirection: TextDirection.ltr),
          content: SingleChildScrollView(child: Text(message)),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('OK'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _client.appInForeground = true;
    _client.addListener(_pushWidget);
    WidgetsBinding.instance.addPostFrameCallback((_) => _pushWidget());
    // Demo limitation: iOS suspends the app in the background, so keep it open.
    if (Platform.isIOS) WakelockPlus.enable();
    _client.onOpenMessages = _handleOpenMessages;
    _client.onUssdResult = _showUssdResult;
    _client.init().then((_) {
      if (Platform.isAndroid) _client.requestPermissions();
      _checkPendingOpenAddress();
    });
    _inCall;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _client.appInForeground = state == AppLifecycleState.resumed;
    if (state == AppLifecycleState.resumed) {
      _client.refreshPermissions();
      _checkPendingOpenAddress();
    }
  }

  Future<void> _checkPendingOpenAddress() async {
    final addr = await _client.consumeOpenAddress();
    if (addr != null && mounted) _handleOpenMessages(addr);
  }

  void _handleOpenMessages(String address) {
    if (!mounted) return;
    setState(() => _tab = _messagesTab);
    if (address.isNotEmpty) {
      final thread = _client.messages.threadFor(address);
      openChat(
        context,
        _client,
        threadId: thread?.threadId ?? -1,
        address: address,
      );
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _client.removeListener(_pushWidget);
    _client.onOpenMessages = null;
    _client.onUssdResult = null;
    if (Platform.isIOS) WakelockPlus.disable();
    _inCall.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _client,
      builder: (context, _) {
        if (!_client.paired || _client.state == LinkState.wrongPin) {
          return _PairingView(
            client: _client,
            onChangeRole: widget.onChangeRole,
          );
        }
        // On the iPhone, CallKit rings for incoming calls and the native
        // in-call screen (NativeInCall) covers the call itself.
        // The iPhone shows its native in-call screen (NativeInCall).
        final showCall = !CallKit.enabled && _client.call != CallState.idle;
        if (showCall) return _CallView(client: _client);
        // Calls missed while Recents is open count as seen.
        if (_tab == _recentsTab && _client.recents.unseenMissed > 0) {
          WidgetsBinding.instance.addPostFrameCallback(
            (_) => _client.markMissedSeen(),
          );
        }
        return GlassBackdrop(
          child: Scaffold(
            backgroundColor: useFlutterGlass ? Colors.transparent : null,
            extendBody: useNativeGlass,
            appBar: AppBar(
              title: _StatusTitle(client: _client),
              backgroundColor: Colors.transparent,
              surfaceTintColor: Colors.transparent,
              elevation: 0,
              scrolledUnderElevation: 0,
              flexibleSpace: useFlutterGlass ? const GlassBarBackdrop() : null,
              actions: [
                PopupMenuButton<String>(
                  onSelected: (v) async {
                    if (v == 'sims') showSimSettings(context, _client);
                    if (v == 'audio') _pickAudioMethod();
                    if (v == 'recordings') {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => RecordingsScreen(client: _client),
                        ),
                      );
                    }
                    if (v == 'bluetooth') _client.cycleSimBluetooth();
                    if (v == 'forget') _client.forget();
                    if (v == 'role') {
                      await _client.stopBackground();
                      widget.onChangeRole();
                    }
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'sims', child: Text('Lines')),
                    PopupMenuItem(value: 'audio', child: Text('Audio method')),
                    PopupMenuItem(
                      value: 'recordings',
                      child: Text('Call recordings'),
                    ),
                    PopupMenuItem(
                      value: 'bluetooth',
                      child: Text("Cycle the SIM phone's Bluetooth"),
                    ),
                    PopupMenuItem(value: 'forget', child: Text('Unpair')),
                    PopupMenuItem(
                      value: 'role',
                      child: Text("Change this phone's role"),
                    ),
                  ],
                ),
              ],
            ),
            body: Column(
              children: [
                if (Platform.isAndroid && _client.missingPermissions.isNotEmpty)
                  MaterialBanner(
                    leading: const Icon(Icons.lock_outline),
                    content: Text(
                      "Missing permissions (${_client.missingPermissions.join(', ')})",
                    ),
                    actions: [
                      TextButton(
                        onPressed: _client.requestPermissions,
                        child: const Text('Allow'),
                      ),
                    ],
                  ),
                if (Platform.isAndroid && !_client.batteryIgnored)
                  MaterialBanner(
                    leading: const Icon(Icons.battery_alert_outlined),
                    content: const Text(
                      'Android is putting Trrn to sleep, which cuts the link to '
                      'the SIM phone. Let Trrn run without battery limits.',
                    ),
                    actions: [
                      TextButton(
                        onPressed: _client.allowBatteryExemption,
                        child: const Text('Allow'),
                      ),
                    ],
                  ),
                if (_client.lastError != null &&
                    _client.state == LinkState.connected)
                  MaterialBanner(
                    content: Text(_client.lastError!),
                    actions: [
                      TextButton(
                        onPressed: () =>
                            setState(() => _client.lastError = null),
                        child: const Text('OK'),
                      ),
                    ],
                  ),
                Expanded(
                  child: switch (_tab) {
                    _recentsTab => RecentsList(
                      rows: _rows,
                      enabled: _client.state == LinkState.connected,
                      onDial: _dial,
                      onHide: _deleteRecents,
                    ),
                    _keypadTab => PhoneKeypad(
                      enabled: _client.state == LinkState.connected,
                      contacts: _client.contacts.merged(),
                      sims: _client.sims,
                      callSim: _client.callSim,
                      redial: _client.recents.lastDialed,
                      redialName: switch (_client.recents.lastDialedCall) {
                        final c? => _client.nameForCall(c),
                        null => '',
                      },
                      onDial: _dial,
                      onMessage: _message,
                      onPickSim: _pickCallLine,
                      onSaveContact: _saveContact,
                    ),
                    _contactsTab => ContactsList(
                      contacts: _client.contacts.merged(),
                      enabled: _client.state == LinkState.connected,
                      onDial: _dial,
                      onMessage: _message,
                    ),
                    _ => MessagesTab(client: _client),
                  },
                ),
              ],
            ),
            bottomNavigationBar: GlassTabBar(
              selected: _tab,
              onSelected: (i) {
                hideNativeKeyboard();
                setState(() => _tab = i);
                if (i == _recentsTab) _client.markMissedSeen();
              },
              items: [
                GlassTabItem(
                  label: 'Phone',
                  symbol: 'clock.fill',
                  icon: Icons.history,
                  badge: _tab == _recentsTab ? 0 : _client.recents.unseenMissed,
                ),
                const GlassTabItem(
                  label: 'Contacts',
                  symbol: 'person.crop.circle.fill',
                  icon: Icons.contacts_outlined,
                ),
                GlassTabItem(
                  label: 'Messages',
                  symbol: 'message.fill',
                  icon: Icons.sms_outlined,
                  badge: _client.messages.unreadCount,
                ),
                const GlassTabItem(
                  label: 'Keypad',
                  symbol: 'circle.grid.3x3.fill',
                  icon: Icons.dialpad,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _StatusTitle extends StatelessWidget {
  const _StatusTitle({required this.client});
  final ClientService client;

  @override
  Widget build(BuildContext context) {
    final connected = client.state == LinkState.connected;
    final battery = client.hostBattery >= 0 ? ' · ${client.hostBattery}%' : '';
    return Row(
      children: [
        Icon(
          Icons.circle,
          size: 12,
          color: connected ? Colors.green : Colors.orange,
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            connected ? '${client.hostName}$battery' : 'Connecting…',
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}

class _PairingView extends StatefulWidget {
  const _PairingView({required this.client, required this.onChangeRole});
  final ClientService client;
  final VoidCallback onChangeRole;

  @override
  State<_PairingView> createState() => _PairingViewState();
}

class _PairingViewState extends State<_PairingView> {
  final _address = TextEditingController();
  final _pin = TextEditingController();

  @override
  void dispose() {
    _address.dispose();
    _pin.dispose();
    super.dispose();
  }

  Future<void> _askPin(String address, String name) async {
    _pin.clear();
    final pin = await showDialog<String>(
      context: context,
      builder: (context) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text('Pair with $name'),
          content: TextField(
            controller: _pin,
            autofocus: true,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'The pairing code shown on the SIM phone',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, _pin.text),
              child: const Text('Pair'),
            ),
          ],
        ),
      ),
    );
    if (pin != null && pin.trim().length == 6) {
      await widget.client.pair(address, pin);
    }
  }

  @override
  Widget build(BuildContext context) {
    final client = widget.client;
    return GlassBackdrop(
      child: Scaffold(
        backgroundColor: useFlutterGlass ? Colors.transparent : null,
        appBar: AppBar(
          title: const Text('Trrn · Pairing'),
          backgroundColor: Colors.transparent,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          scrolledUnderElevation: 0,
          flexibleSpace: useFlutterGlass ? const GlassBarBackdrop() : null,
          actions: [
            IconButton(
              onPressed: widget.onChangeRole,
              icon: const Icon(Icons.swap_horiz),
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (client.state == LinkState.wrongPin)
              GlassSurface(
                margin: const EdgeInsets.only(bottom: 12),
                tint: Theme.of(context).colorScheme.errorContainer,
                padding: EdgeInsets.zero,
                child: const ListTile(title: Text('Wrong code. Try again.')),
              ),
            const Text(
              'Put both phones on the same Wi-Fi, or connect this phone to the SIM phone\'s hotspot, '
              'and open Trrn on the SIM phone.',
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Text(
                  'Phones found',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const Spacer(),
                IconButton(
                  onPressed: client.discover,
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            if (client.found.isEmpty)
              const ListTile(
                leading: CircularProgressIndicator(),
                title: Text('Searching…'),
              ),
            for (final h in client.found.values)
              GlassTile(
                margin: const EdgeInsets.symmetric(vertical: 4),
                leading: const Icon(Icons.sim_card),
                title: Text(h.name),
                subtitle: Text(h.address, textDirection: TextDirection.ltr),
                onTap: () => _askPin('${h.address}:${h.port}', h.name),
              ),
            const SizedBox(height: 24),
            Text(
              'Or type the address yourself',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _address,
              textDirection: TextDirection.ltr,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(
                labelText: 'Address (for example 192.168.43.1)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            GlassButton(
              label: 'Continue',
              symbol: 'arrow.left',
              icon: Icons.arrow_forward,
              onTap: () {
                if (_address.text.trim().isNotEmpty) {
                  _askPin(_address.text.trim(), _address.text.trim());
                }
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _CallView extends StatefulWidget {
  const _CallView({required this.client});
  final ClientService client;

  @override
  State<_CallView> createState() => _CallViewState();
}

class _CallViewState extends State<_CallView> {
  Timer? _tick;
  bool _showKeypad = false;
  String _dtmfSent = '';

  static const _dtmfKeys = [
    '1',
    '2',
    '3',
    '4',
    '5',
    '6',
    '7',
    '8',
    '9',
    '*',
    '0',
    '#',
  ];

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.client;
    final ringing = c.call == CallState.ringing;
    final displayName = c.callNumber.isEmpty
        ? 'Unknown'
        : c.nameFor(c.callNumber);
    final showSubNumber =
        c.callNumber.isNotEmpty && displayName != c.callNumber;
    var label = ringing
        ? 'Incoming call…'
        : c.connecting
        ? 'Connecting…'
        : c.held
        ? 'Call on hold'
        : 'Call in progress';
    if (!ringing && c.callStarted != null) {
      final d = DateTime.now().difference(c.callStarted!);
      final mmss =
          '${d.inMinutes.toString().padLeft(2, '0')}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';
      label = c.held ? '$mmss · hold' : mmss;
    }
    return GlassBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Column(
              children: [
                const SizedBox(height: 24),
                Text(
                  [
                    'via ${c.hostName}',
                    if (c.simBadge(c.callSubId).isNotEmpty)
                      'Line ${c.simBadge(c.callSubId)}',
                  ].join(' · '),
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const Spacer(),
                if (!_showKeypad) ...[
                  const CircleAvatar(
                    radius: 44,
                    child: Icon(Icons.person, size: 48),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    displayName,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  if (showSubNumber) ...[
                    const SizedBox(height: 4),
                    Text(
                      c.callNumber,
                      textDirection: TextDirection.ltr,
                      style: Theme.of(context).textTheme.bodyLarge,
                    ),
                  ],
                  const SizedBox(height: 8),
                  Text(label, style: Theme.of(context).textTheme.titleMedium),
                  if (c.recorder.recording) ...[
                    const SizedBox(height: 6),
                    const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.fiber_manual_record,
                          size: 12,
                          color: Colors.red,
                        ),
                        SizedBox(width: 6),
                        Text(
                          'Recording',
                          style: TextStyle(
                            color: Colors.red,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ],
                  if (!ringing && !c.connecting && !c.audioStreaming) ...[
                    const SizedBox(height: 6),
                    const Text('Audio on the SIM phone'),
                  ],
                  const Spacer(),
                  if (!ringing)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 32),
                      child: Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 20,
                        runSpacing: 16,
                        children: [
                          if (c.controlsAvailable)
                            _CallToggle(
                              icon: Icons.dialpad,
                              label: 'Keypad',
                              active: false,
                              onTap: () => setState(() => _showKeypad = true),
                            ),
                          if (c.controlsAvailable && c.canHold)
                            _CallToggle(
                              icon: c.held ? Icons.play_arrow : Icons.pause,
                              label: 'Hold',
                              active: c.held,
                              onTap: () => c.setHold(!c.held),
                            ),
                        ],
                      ),
                    ),
                ] else ...[
                  Text(
                    _dtmfSent.isEmpty ? 'Keypad' : _dtmfSent,
                    textDirection: TextDirection.ltr,
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 16),
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: Column(
                      children: [
                        for (var row = 0; row < 4; row++)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                for (final digit
                                    in _dtmfKeys.skip(row * 3).take(3))
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                    ),
                                    child: SizedBox.square(
                                      dimension: 68,
                                      child: FilledButton.tonal(
                                        style: FilledButton.styleFrom(
                                          shape: const CircleBorder(),
                                          padding: EdgeInsets.zero,
                                        ),
                                        onPressed: () {
                                          c.sendDtmf(digit);
                                          setState(() => _dtmfSent += digit);
                                        },
                                        child: Text(
                                          digit,
                                          style: Theme.of(context)
                                              .textTheme
                                              .headlineSmall,
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextButton(
                    onPressed: () => setState(() => _showKeypad = false),
                    child: const Text('Hide keypad'),
                  ),
                  const Spacer(),
                ],
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    _RoundButton(
                      tint: GlassTint.red,
                      icon: Icons.call_end,
                      symbol: 'phone.down.fill',
                      label: ringing ? 'Decline' : 'End',
                      onTap: c.hangUp,
                    ),
                    if (ringing)
                      _RoundButton(
                        tint: GlassTint.green,
                        icon: Icons.call,
                        symbol: 'phone.fill',
                        label: 'Answer',
                        onTap: c.answer,
                      ),
                  ],
                ),
                const SizedBox(height: 40),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CallToggle extends StatelessWidget {
  const _CallToggle({
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
    this.activeColor,
  });

  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;
  final Color? activeColor;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fg = active ? Colors.white : scheme.onSurface;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        GlassSurface(
          radius: 30,
          tint: active ? (activeColor ?? scheme.primary) : null,
          padding: EdgeInsets.zero,
          blur: 18,
          onTap: onTap,
          child: SizedBox.square(
            dimension: 60,
            child: Center(child: Icon(icon, size: 26, color: fg)),
          ),
        ),
        const SizedBox(height: 6),
        Text(label),
      ],
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.tint,
    required this.icon,
    required this.symbol,
    required this.label,
    required this.onTap,
  });
  final GlassTint tint;
  final IconData icon;
  final String symbol;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        GlassButton(
          round: true,
          tint: tint,
          icon: icon,
          symbol: symbol,
          label: label,
          onTap: onTap,
        ),
        const SizedBox(height: 8),
        Text(label),
      ],
    );
  }
}
