import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../board_updater.dart';
import '../host_service.dart';

/// "إعداد البوردة": finds the ESP32 board, sets its Wi-Fi, restarts it and
/// guides pairing it with this phone over Bluetooth.
///
/// Commands go through [HostService.board] (UDP). A USB serial transport can
/// implement the same BoardTransport later for setup over a cable.
class BoardSetupScreen extends StatefulWidget {
  const BoardSetupScreen({super.key, required this.host});
  final HostService host;

  @override
  State<BoardSetupScreen> createState() => _BoardSetupScreenState();
}

class _BoardSetupScreenState extends State<BoardSetupScreen> {
  static const _methods = MethodChannel('trrn/telephony');
  String? _result;

  HostService get host => widget.host;

  @override
  void initState() {
    super.initState();
    host.board.refreshBluetooth().then((_) => host.board.command('STATUS'));
    BoardUpdater.instance.loadVersion();
  }

  void _reboot() {
    host.board.lastReply = '';
    host.board.command('REBOOT');
    setState(() => _result = 'reboot');
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([host.board, BoardUpdater.instance]),
      builder: (context, _) {
        final board = host.board;
        final theme = Theme.of(context);
        final scheme = theme.colorScheme;
        return Scaffold(
          appBar: AppBar(title: const Text('Board setup')),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              Card.filled(
                color: board.found
                    ? scheme.primaryContainer
                    : scheme.surfaceContainerHighest,
                child: ListTile(
                  leading: Icon(
                    board.found ? Icons.memory : Icons.search,
                    color: board.found ? scheme.onPrimaryContainer : null,
                  ),
                  title: Text(
                    board.cableUp
                        ? 'Board connected by cable'
                        : board.found
                        ? 'Found the board on Wi-Fi'
                        : board.btPaired
                        ? 'Talking to the board over Bluetooth'
                        : 'Looking for the board…',
                  ),
                  subtitle: Text(
                    board.found
                        ? [
                            if (board.wifi.isNotEmpty) 'Wi-Fi: ${board.wifi}',
                            if (board.ip.isNotEmpty) board.ip,
                            if (board.firmware.isNotEmpty)
                              'Version ${board.firmware}',
                          ].join(' · ')
                        : board.btPaired
                        ? "The board is not on this phone's network right now, so I am talking to it over Bluetooth: "
                              'You can pick a network for it below.'
                              '${board.firmware.isEmpty ? '' : ' · نسخة ${board.firmware}'}'
                        : 'Pair the board over Bluetooth first (step 1), or turn on the hotspot on '
                              'this phone named Trrn with password trrn12345.',
                  ),
                ),
              ),
              const SizedBox(height: 24),
              _Header('1. Bluetooth'),
              Card.outlined(
                child: Column(
                  children: [
                    ListTile(
                      leading: Icon(
                        board.bluetooth == 'connected' || board.btPaired
                            ? Icons.bluetooth_connected
                            : Icons.bluetooth,
                        color: board.bluetooth == 'connected'
                            ? scheme.primary
                            : null,
                      ),
                      title: Text(switch (board.bluetooth) {
                        'connected' => 'Paired with this phone',
                        'known' => 'Saved but not connected now',
                        _ => 'Not paired yet',
                      }),
                      subtitle: const Text(
                        'In Bluetooth settings pick "Trrn Bridge" and pair, and if it asks about '
                        'calls or contacts, allow it.',
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                      child: Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: FilledButton.tonalIcon(
                          onPressed: () =>
                              _methods.invokeMethod('openBluetoothSettings'),
                          icon: const Icon(Icons.settings_bluetooth),
                          label: const Text('Open Bluetooth settings'),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              _Header('2. Restart'),
              Card.outlined(
                child: ListTile(
                  leading: const Icon(Icons.restart_alt),
                  title: const Text('Restart the board'),
                  trailing: OutlinedButton(
                    onPressed: board.reachable ? _reboot : null,
                    child: const Text('Restart'),
                  ),
                ),
              ),
              const SizedBox(height: 24),
              _Header('3. Update the board'),
              _UpdateCard(host: host),
              if (_result != null) ...[
                const SizedBox(height: 16),
                _ResultCard(kind: _result!, reply: board.lastReply),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _UpdateCard extends StatelessWidget {
  const _UpdateCard({required this.host});
  final HostService host;

  @override
  Widget build(BuildContext context) {
    final board = host.board;
    final up = BoardUpdater.instance;
    final scheme = Theme.of(context).colorScheme;
    final current = board.firmware;
    final latest = up.bundledVersion;
    final upToDate = current.isNotEmpty && current == latest;
    final inCall = board.audioRate != 0;
    return Card.outlined(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.system_update_alt),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    "On the board: ${current.isEmpty ? '—' : current}"
                    "   ·   In the app: ${latest.isEmpty ? '—' : latest}",
                  ),
                ),
              ],
            ),
            if (up.state == 'sending' || up.state == 'restarting') ...[
              const SizedBox(height: 16),
              LinearProgressIndicator(
                value: up.state == 'sending' ? up.progress : null,
              ),
              const SizedBox(height: 8),
              Text(
                up.state == 'sending'
                    ? '${up.message} ${(up.progress * 100).round()}%'
                    : up.message,
              ),
            ] else if (up.state == 'done' || up.state == 'failed') ...[
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    up.state == 'done'
                        ? Icons.check_circle
                        : Icons.error_outline,
                    color: up.state == 'done' ? scheme.primary : scheme.error,
                  ),
                  const SizedBox(width: 8),
                  Expanded(child: Text(up.message)),
                ],
              ),
            ] else if (inCall) ...[
              const SizedBox(height: 8),
              const Text(
                'A call is running on the board; update after it ends.',
              ),
            ],
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed:
                  board.found &&
                      !upToDate &&
                      !up.busy &&
                      !inCall &&
                      latest.isNotEmpty
                  ? () => up.update(board)
                  : null,
              icon: const Icon(Icons.download),
              label: Text(
                upToDate ? 'The board is up to date' : 'Update the board',
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(4, 0, 4, 8),
      child: Text(
        text,
        style: theme.textTheme.titleSmall?.copyWith(
          color: theme.colorScheme.primary,
        ),
      ),
    );
  }
}

class _ResultCard extends StatelessWidget {
  const _ResultCard({required this.kind, required this.reply});
  final String kind;
  final String reply;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final waiting = reply.isEmpty;
    final ok = reply == 'OK';
    final text = waiting
        ? 'Sent to the board, waiting for its reply…'
        : ok
        ? (kind == 'wifi'
              ? 'The board saved the network and will restart onto it. If this is not the '
                    'network this phone is on, the board will disappear from here until they match.'
              : 'The board is restarting; it will show up again in seconds.')
        : 'The board refused: $reply';
    return Card.filled(
      color: waiting
          ? scheme.surfaceContainerHighest
          : ok
          ? scheme.primaryContainer
          : scheme.errorContainer,
      child: ListTile(
        leading: Icon(
          waiting
              ? Icons.hourglass_top
              : ok
              ? Icons.check_circle
              : Icons.error_outline,
        ),
        title: Text(text),
      ),
    );
  }
}
