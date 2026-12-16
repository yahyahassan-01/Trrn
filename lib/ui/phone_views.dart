import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../protocol.dart';
import '../recents.dart';
import '../sims.dart';
import 'glass.dart';
import 'glass_android.dart';

/// Closes the keyboard of a native text field (the contacts search), which
/// Flutter's own focus handling does not reach.
Future<void> hideNativeKeyboard() async {
  if (!useNativeGlass) return;
  try {
    await const MethodChannel('trrn/contacts').invokeMethod('hideKeyboard');
  } on PlatformException {
    // Nothing to hide.
  }
}

/// The keys a name is typed on: "ali" is 254, so typing 254 finds Ali. Only
/// a-z count; Arabic names and spaces are skipped.
const _t9 = '22233344455566677778889999';

String keypadDigits(String name) {
  final out = StringBuffer();
  for (final unit in name.toLowerCase().codeUnits) {
    if (unit >= 97 && unit <= 122) out.write(_t9[unit - 97]);
  }
  return out.toString();
}

String plainDigits(String number) => number.replaceAll(RegExp(r'\D'), '');

/// The contacts a typed number points at, number matches first: those whose
/// number holds the typed digits, then those whose name is typed with them.
/// Two digits are needed before anything is listed, so one digit does not
/// list half the phone book.
List<Contact> contactsFor(List<Contact> contacts, String typed) {
  final digits = plainDigits(typed);
  if (digits.length < 2) return const [];
  final byNumber = <Contact>[];
  final byName = <Contact>[];
  for (final c in contacts) {
    if (c.numbers.isEmpty) continue;
    if (c.numbers.any((n) => plainDigits(n).contains(digits))) {
      byNumber.add(c);
    } else if (keypadDigits(c.name).contains(digits)) {
      byName.add(c);
    }
  }
  return [...byNumber, ...byName];
}

/// The contact's number the typed digits point at, or its first number.
String numberFor(Contact c, String typed) {
  final digits = plainDigits(typed);
  for (final n in c.numbers) {
    if (digits.isNotEmpty && plainDigits(n).contains(digits)) return n;
  }
  return c.numbers.isEmpty ? '' : c.numbers.first;
}

/// The dial pad. On iOS it is the native SwiftUI keypad with Liquid Glass
/// keys (KeypadView in ios/Runner/AppDelegate.swift); on Android a Material
/// keypad. Like the iPhone, the call button with no number typed fills in
/// [redial], the last number called, with its name ([redialName]) under it;
/// a second press calls it. On Android the contacts the typed digits match
/// are listed under the number, so a call is one tap away.
class PhoneKeypad extends StatefulWidget {
  const PhoneKeypad({
    super.key,
    required this.enabled,
    required this.contacts,
    required this.sims,
    required this.callSim,
    required this.onDial,
    required this.onMessage,
    required this.onPickSim,
    required this.onSaveContact,
    this.redial = '',
    this.redialName = '',
  });

  final bool enabled;

  /// Every contact from both phones, searched as the number is typed.
  final List<Contact> contacts;

  /// The SIM phone's lines.
  final List<Sim> sims;

  /// The line every call goes out on, or [SimChoice.system] to let the SIM
  /// phone decide.
  final int callSim;

  final ValueChanged<String> onDial;

  /// Opens a message to a number, from a matching contact's row.
  final ValueChanged<String> onMessage;

  /// Picks the line new calls go out on.
  final ValueChanged<int> onPickSim;

  /// Saves the typed number to the SIM phone's contacts app.
  final ValueChanged<String> onSaveContact;

  final String redial;

  /// The name for [redial] per the caller-name rule; the number itself when
  /// no contact has it.
  final String redialName;

  @override
  State<PhoneKeypad> createState() => _PhoneKeypadState();
}

class _PhoneKeypadState extends State<PhoneKeypad> {
  MethodChannel? _channel;
  String _number = '';
  double _inset = 0;

  /// Whether the keys themselves are on screen; the number, the line and the
  /// contacts the digits match stay either way.
  bool _keysOpen = true;

  Map<String, Object?> get _params => {
    'enabled': widget.enabled,
    'redial': widget.redial,
    'redialName': widget.redialName,
    'bottomInset': _inset,
  };

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _inset = MediaQuery.paddingOf(context).bottom;
    _channel?.invokeMethod('update', _params);
  }

  @override
  void didUpdateWidget(PhoneKeypad old) {
    super.didUpdateWidget(old);
    if (old.enabled != widget.enabled ||
        old.redial != widget.redial ||
        old.redialName != widget.redialName) {
      _channel?.invokeMethod('update', _params);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (useNativeGlass) {
      return UiKitView(
        viewType: 'trrn/keypad',
        creationParams: _params,
        creationParamsCodec: const StandardMessageCodec(),
        onPlatformViewCreated: (id) {
          _channel = MethodChannel('trrn/glass_$id')
            ..setMethodCallHandler((call) async {
              if (call.method == 'dial') widget.onDial('${call.arguments}');
            });
        },
      );
    }
    return _materialKeypad(context);
  }

  static const _keys = [
    ('1', ''),
    ('2', 'ABC'),
    ('3', 'DEF'),
    ('4', 'GHI'),
    ('5', 'JKL'),
    ('6', 'MNO'),
    ('7', 'PQRS'),
    ('8', 'TUV'),
    ('9', 'WXYZ'),
    ('*', ''),
    ('0', '+'),
    ('#', ''),
  ];

  /// The name to show under the number: only while it is the redialed one
  /// and a contact (or the call log) named it.
  String get _redialName =>
      _number.isNotEmpty &&
          _number == widget.redial &&
          widget.redialName != widget.redial
      ? widget.redialName
      : '';

  /// The contacts the typed number matches, under it: tap one to call it,
  /// or its message button to write to it.
  Widget _matchList(BuildContext context, List<Contact> matches) {
    final text = Theme.of(context).textTheme;
    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
      itemCount: matches.length,
      itemBuilder: (context, i) {
        final c = matches[i];
        final number = numberFor(c, _number);
        final name = c.name.isEmpty ? number : c.name;
        final initial = name.isEmpty ? '#' : name.substring(0, 1).toUpperCase();
        return GlassTile(
          margin: const EdgeInsets.symmetric(vertical: 2),
          radius: 18,
          enabled: widget.enabled,
          leading: CircleAvatar(child: Text(initial)),
          title: Text(
            name,
            textDirection: TextDirection.rtl,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: text.titleSmall,
          ),
          subtitle: name == number
              ? null
              : Text(number, textDirection: TextDirection.ltr),
          trailing: IconButton(
            tooltip: 'Send message',
            icon: const Icon(Icons.sms_outlined, size: 20),
            onPressed: widget.enabled ? () => widget.onMessage(number) : null,
          ),
          onTap: () => widget.onDial(number),
        );
      },
    );
  }

  /// The line every call goes out on, for the keypad header: tap to pick
  /// another one.
  Widget _lineChip(BuildContext context) {
    final sim = widget.sims.where((s) => s.subId == widget.callSim).firstOrNull;
    return Padding(
      padding: const EdgeInsets.only(right: 4),
      child: TextButton.icon(
        onPressed: () => widget.onPickSim(widget.callSim),
        icon: const Icon(Icons.sim_card_outlined, size: 18),
        label: Text(sim == null ? 'Line' : 'Line ${sim.badge}'),
      ),
    );
  }

  Widget _materialKeypad(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final matches = contactsFor(widget.contacts, _number);
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: bigTitle(context, 'Phone')),
              if (widget.sims.length > 1) _lineChip(context),
              IconButton(
                tooltip: _keysOpen ? 'Hide keypad' : 'Show keypad',
                icon: Icon(_keysOpen ? Icons.keyboard_hide : Icons.dialpad),
                onPressed: () => setState(() => _keysOpen = !_keysOpen),
              ),
              const SizedBox(width: 8),
            ],
          ),
          Expanded(
            child: GlassSurface(
              margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              radius: 34,
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(
                children: [
                  const Spacer(),
                  SizedBox(
                    height: 56,
                    child: FittedBox(
                      child: Text(
                        _number.isEmpty ? ' ' : _number,
                        style: text.displaySmall,
                      ),
                    ),
                  ),
                  // The redialed number's name, like the iPhone keypad.
                  SizedBox(
                    height: 24,
                    child: Text(
                      _redialName,
                      style: text.titleMedium,
                      textDirection: TextDirection.rtl,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (matches.isEmpty)
                    const Spacer()
                  else
                    Expanded(flex: 3, child: _matchList(context, matches)),
                  if (_keysOpen)
                    for (var row = 0; row < 4; row++)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            for (final (digit, letters)
                                in _keys.skip(row * 3).take(3))
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                ),
                                child: GlassSurface(
                                  radius: 38,
                                  padding: EdgeInsets.zero,
                                  blur: 18,
                                  onTap: () => setState(() => _number += digit),
                                  onLongPress: digit == '0'
                                      ? () => setState(() => _number += '+')
                                      : null,
                                  child: SizedBox.square(
                                    dimension: 76,
                                    child: Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Text(digit, style: text.headlineMedium),
                                        if (letters.isNotEmpty)
                                          Text(letters, style: text.labelSmall),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        SizedBox(
                          width: 100,
                          child: _number.isEmpty
                              ? null
                              : IconButton(
                                  tooltip: 'Save to contacts',
                                  icon: const Icon(Icons.person_add_alt_1),
                                  onPressed: () =>
                                      widget.onSaveContact(_number),
                                ),
                        ),
                        SizedBox.square(
                          dimension: 76,
                          child: GlassSurface(
                            radius: 38,
                            tint: Colors.green,
                            padding: EdgeInsets.zero,
                            blur: 18,
                            onTap: !widget.enabled
                                ? null
                                : _number.isNotEmpty
                                ? () => widget.onDial(_number)
                                : widget.redial.isNotEmpty
                                ? () => setState(() => _number = widget.redial)
                                : null,
                            child: const SizedBox.square(
                              dimension: 76,
                              child: Center(
                                child: Icon(
                                  Icons.call,
                                  size: 32,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 100,
                          child: _number.isEmpty
                              ? null
                              : IconButton(
                                  icon: const Icon(Icons.backspace_outlined),
                                  onPressed: () => setState(
                                    () => _number = _number.substring(
                                      0,
                                      _number.length - 1,
                                    ),
                                  ),
                                  onLongPress: () =>
                                      setState(() => _number = ''),
                                ),
                        ),
                      ],
                    ),
                  ),
                  const Spacer(),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The contacts list from both phones. Native SwiftUI on iOS
/// (ContactsListView in ios/Runner/AppDelegate.swift), Material on Android.
class ContactsList extends StatefulWidget {
  const ContactsList({
    super.key,
    required this.contacts,
    required this.enabled,
    required this.onDial,
    required this.onMessage,
  });

  final List<Contact> contacts;
  final bool enabled;
  final ValueChanged<String> onDial;

  /// Opens a message to a number (the tapped contact's Send message).
  final ValueChanged<String> onMessage;

  @override
  State<ContactsList> createState() => _ContactsListState();
}

class _ContactsListState extends State<ContactsList> {
  MethodChannel? _channel;
  double _inset = 0;
  String _query = '';

  Map<String, Object?> get _params => {
    'contacts': [for (final c in widget.contacts) c.toJson()],
    'enabled': widget.enabled,
    'bottomInset': _inset,
  };

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _inset = MediaQuery.paddingOf(context).bottom;
    _channel?.invokeMethod('update', _params);
  }

  @override
  void dispose() {
    hideNativeKeyboard();
    super.dispose();
  }

  @override
  void didUpdateWidget(ContactsList old) {
    super.didUpdateWidget(old);
    if (!identical(old.contacts, widget.contacts) ||
        old.enabled != widget.enabled) {
      _channel?.invokeMethod('update', _params);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (useNativeGlass) {
      return UiKitView(
        viewType: 'trrn/contacts-list',
        creationParams: _params,
        creationParamsCodec: const StandardMessageCodec(),
        // Let the native list scroll.
        gestureRecognizers: <Factory<OneSequenceGestureRecognizer>>{
          Factory<OneSequenceGestureRecognizer>(EagerGestureRecognizer.new),
        },
        onPlatformViewCreated: (id) {
          _channel = MethodChannel('trrn/glass_$id')
            ..setMethodCallHandler((call) async {
              if (call.method == 'dial') widget.onDial('${call.arguments}');
            });
        },
      );
    }
    return _materialList(context);
  }

  Widget _materialList(BuildContext context) {
    final q = _query.trim().toLowerCase();
    final digits = q.replaceAll(RegExp(r'\D'), '');
    final shown = q.isEmpty
        ? widget.contacts
        : widget.contacts
              .where(
                (c) =>
                    c.name.toLowerCase().contains(q) ||
                    (digits.isNotEmpty &&
                        c.numbers.any(
                          (n) =>
                              n.replaceAll(RegExp(r'\D'), '').contains(digits),
                        )),
              )
              .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        bigTitle(context, 'Contacts'),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: SearchBar(
            hintText: 'Search',
            leading: const Icon(Icons.search),
            onChanged: (v) => setState(() => _query = v),
          ),
        ),
        Expanded(
          child: shown.isEmpty
              ? const Center(child: Text('No contacts yet'))
              : ListView.builder(
                  padding: EdgeInsets.only(bottom: _inset + 16),
                  itemCount: shown.length,
                  itemBuilder: (context, i) {
                    final c = shown[i];
                    final letter = c.name.isEmpty ? '#' : c.name[0];
                    final header =
                        i == 0 ||
                        shown[i - 1].name.isEmpty ||
                        shown[i - 1].name[0] != letter;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (header)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                            child: Text(
                              letter.toUpperCase(),
                              style: Theme.of(context).textTheme.titleSmall,
                            ),
                          ),
                        Builder(
                          builder: (tile) => GlassTile(
                            margin: const EdgeInsets.symmetric(vertical: 3),
                            leading: CircleAvatar(child: Text(letter)),
                            title: Text(c.name),
                            onTap: () => _pick(tile, c),
                          ),
                        ),
                      ],
                    );
                  },
                ),
        ),
      ],
    );
  }

  /// Offers what to do with the tapped contact ([tile] is its context): a
  /// sheet with Call and Send message on each of its numbers.
  Future<void> _pick(BuildContext tile, Contact c) async {
    final picked = await showModalBottomSheet<(String, String)>(
      context: tile,
      backgroundColor: Colors.transparent,
      elevation: 0,
      builder: (sheet) => Directionality(
        textDirection: TextDirection.ltr,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: GlassSurface(
            radius: 28,
            padding: EdgeInsets.zero,
            child: SafeArea(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ListTile(
                    title: Text(
                      c.name.isEmpty ? 'Contact' : c.name,
                      textDirection: TextDirection.rtl,
                      style: Theme.of(sheet).textTheme.titleMedium,
                    ),
                  ),
                  for (final n in c.numbers)
                    ListTile(
                      title: Text(n, textDirection: TextDirection.ltr),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: 'Call',
                            icon: const Icon(Icons.call),
                            onPressed: widget.enabled
                                ? () => Navigator.pop(sheet, ('call', n))
                                : null,
                          ),
                          IconButton(
                            tooltip: 'Send message',
                            icon: const Icon(Icons.sms_outlined),
                            onPressed: widget.enabled
                                ? () => Navigator.pop(sheet, ('message', n))
                                : null,
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    if (picked == null) return;
    switch (picked.$1) {
      case 'call':
        widget.onDial(picked.$2);
      case 'message':
        widget.onMessage(picked.$2);
    }
  }
}

/// One Recents row as shown: name per the caller-name rule and a subtitle.
class RecentRow {
  const RecentRow({
    required this.group,
    required this.name,
    required this.subtitle,
    this.sim = '',
  });

  final RecentGroup group;
  final String name;
  final String subtitle;

  /// The SIM badge ("1", "2"), empty with one SIM.
  final String sim;

  Map<String, Object?> toJson() => {
    'ids': group.ids,
    'name': name,
    'number': group.number,
    'subtitle': subtitle,
    'sim': sim,
    'missed': group.missed,
    'type': group.latest.type,
    'calls': [
      for (final c in group.calls)
        {
          'type': c.type,
          'ts': c.time.millisecondsSinceEpoch,
          'duration': c.duration,
        },
    ],
  };
}

/// The SIM phone's call log like the Phone app's Recents. Native SwiftUI on
/// iOS (RecentsView in ios/Runner/AppDelegate.swift), Material on Android.
class RecentsList extends StatefulWidget {
  const RecentsList({
    super.key,
    required this.rows,
    required this.enabled,
    required this.onDial,
    required this.onHide,
  });

  final List<RecentRow> rows;
  final bool enabled;
  final ValueChanged<String> onDial;
  final ValueChanged<List<int>> onHide;

  @override
  State<RecentsList> createState() => _RecentsListState();
}

class _RecentsListState extends State<RecentsList> {
  MethodChannel? _channel;
  double _inset = 0;
  bool _missedOnly = false;

  Map<String, Object?> get _params => {
    'groups': [for (final r in widget.rows) r.toJson()],
    'enabled': widget.enabled,
    'bottomInset': _inset,
  };

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _inset = MediaQuery.paddingOf(context).bottom;
    _channel?.invokeMethod('update', _params);
  }

  @override
  void didUpdateWidget(RecentsList old) {
    super.didUpdateWidget(old);
    if (!identical(old.rows, widget.rows) || old.enabled != widget.enabled) {
      _channel?.invokeMethod('update', _params);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (useNativeGlass) {
      return UiKitView(
        viewType: 'trrn/recents',
        creationParams: _params,
        creationParamsCodec: const StandardMessageCodec(),
        gestureRecognizers: <Factory<OneSequenceGestureRecognizer>>{
          Factory<OneSequenceGestureRecognizer>(EagerGestureRecognizer.new),
        },
        onPlatformViewCreated: (id) {
          _channel = MethodChannel('trrn/glass_$id')
            ..setMethodCallHandler((call) async {
              switch (call.method) {
                case 'dial':
                  widget.onDial('${call.arguments}');
                case 'hide':
                  widget.onHide([
                    for (final id in call.arguments as List)
                      (id as num).toInt(),
                  ]);
              }
            });
        },
      );
    }
    return _materialList(context);
  }

  static IconData _icon(String type) => switch (type) {
    'outgoing' => Icons.call_made,
    'missed' => Icons.call_missed,
    'rejected' => Icons.call_end,
    _ => Icons.call_received,
  };

  static String _relative(DateTime t) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(t.year, t.month, t.day);
    final days = today.difference(day).inDays;
    String two(int n) => n.toString().padLeft(2, '0');
    if (days == 0) return '${two(t.hour)}:${two(t.minute)}';
    if (days == 1) return 'Yesterday';
    return '${t.day}/${t.month}/${t.year}';
  }

  /// Every missed call on its own row: the missed list is one list, not one
  /// row per number.
  List<RecentRow> _missedRows() {
    final out = <RecentRow>[];
    for (final r in widget.rows) {
      for (final c in r.group.calls) {
        if (!c.missed) continue;
        out.add(
          RecentRow(
            group: RecentGroup([c]),
            name: r.name,
            subtitle: 'Missed call',
            sim: r.sim,
          ),
        );
      }
    }
    out.sort((a, b) => b.group.latest.time.compareTo(a.group.latest.time));
    return out;
  }

  Widget _materialList(BuildContext context) {
    final rows = _missedOnly ? _missedRows() : widget.rows;
    final error = Theme.of(context).colorScheme.error;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        bigTitle(context, 'Phone'),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          child: SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: false, label: Text('All')),
              ButtonSegment(value: true, label: Text('Missed')),
            ],
            selected: {_missedOnly},
            onSelectionChanged: (v) => setState(() => _missedOnly = v.first),
          ),
        ),
        Expanded(
          child: rows.isEmpty
              ? Center(
                  child: Text(_missedOnly ? 'No missed calls' : 'No calls yet'),
                )
              : ListView.builder(
                  padding: EdgeInsets.only(bottom: _inset + 16),
                  itemCount: rows.length,
                  itemBuilder: (context, i) {
                    final r = rows[i];
                    final g = r.group;
                    return Dismissible(
                      key: ValueKey(g.ids.first),
                      direction: DismissDirection.endToStart,
                      background: Container(
                        color: error,
                        alignment: AlignmentDirectional.centerEnd,
                        padding: const EdgeInsets.symmetric(horizontal: 24),
                        child: const Icon(Icons.delete, color: Colors.white),
                      ),
                      onDismissed: (_) => widget.onHide(g.ids),
                      child: GlassTile(
                        margin: const EdgeInsets.symmetric(vertical: 3),
                        leading: Icon(_icon(g.latest.type)),
                        title: Text(
                          g.count > 1 ? '${r.name} (${g.count})' : r.name,
                          style: g.missed ? TextStyle(color: error) : null,
                        ),
                        subtitle: Text(
                          r.sim.isEmpty
                              ? r.subtitle
                              : 'Line ${r.sim} · ${r.subtitle}',
                        ),
                        trailing: Text(_relative(g.latest.time)),
                        onTap: widget.enabled
                            ? () => widget.onDial(g.number)
                            : null,
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
