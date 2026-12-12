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
            'Scoped X-Auth-Token admin panel (proposals diff, catalog CRUD, feedback replies) arrives in Phase 8.',
            textAlign: TextAlign.center,
          ),
        ),
      ),
    );
  }
}
