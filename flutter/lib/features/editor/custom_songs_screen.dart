import 'package:material_ui/material_ui.dart';

class CustomSongsScreen extends StatelessWidget {
  const CustomSongsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('My Songs')),
      body: const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Custom songs, folders, chord editor, and CrossTrack sync arrive in Phase 6.',
            textAlign: TextAlign.center,
          ),
        ),
      ),
    );
  }
}
