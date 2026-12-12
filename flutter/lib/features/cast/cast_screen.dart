import 'package:material_ui/material_ui.dart';

class SongCastScreen extends StatelessWidget {
  const SongCastScreen({super.key, this.roomCode});

  final String? roomCode;

  @override
  Widget build(BuildContext context) {
    final subtitle = roomCode == null
        ? 'Live raw-WebSocket SongCast and shared playlist queues arrive in Phase 7.'
        : 'Deep-linked to SongCast room #$roomCode (wired in Phase 7).';
    return Scaffold(
      appBar: AppBar(title: const Text('SongCast')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(subtitle, textAlign: TextAlign.center),
        ),
      ),
    );
  }
}
