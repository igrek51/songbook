import 'package:material_ui/material_ui.dart';

class AdminScreen extends StatelessWidget {
  const AdminScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Admin')),
      body: const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Sign in with an admin token to review song proposals, edit the catalog, and reply to feedback.',
            textAlign: TextAlign.center,
          ),
        ),
      ),
    );
  }
}
