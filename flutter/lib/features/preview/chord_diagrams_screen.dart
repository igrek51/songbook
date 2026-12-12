import 'package:material_ui/material_ui.dart';

class ChordDiagramsScreen extends StatelessWidget {
  const ChordDiagramsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Chord Diagrams')),
      body: const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Browse guitar, ukulele, mandolin, and piano chord diagrams.',
            textAlign: TextAlign.center,
          ),
        ),
      ),
    );
  }
}
