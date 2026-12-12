import 'package:material_ui/material_ui.dart';

class SongCastScreen extends StatelessWidget {
  const SongCastScreen({super.key, this.roomCode});

  final String? roomCode;

  @override
  Widget build(BuildContext context) {
    final subtitle = roomCode == null
        ? 'Share live songs and playlists with friends in real time.'
        : 'Ready to join SongCast room #$roomCode.';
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
