import 'package:material_ui/material_ui.dart';

class FeedbackInboxScreen extends StatelessWidget {
  const FeedbackInboxScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Feedback')),
      body: const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Send feedback and read replies right inside Songbook.',
            textAlign: TextAlign.center,
          ),
        ),
      ),
    );
  }
}
