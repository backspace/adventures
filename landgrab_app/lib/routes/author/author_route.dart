import 'package:material_ui/material_ui.dart';
import 'package:landgrab/api/landgrab_api.dart';
import 'package:landgrab/routes/author/authoring_map_route.dart';
import 'package:landgrab/routes/author/capture_bathroom_route.dart';
import 'package:landgrab/routes/author/capture_pole_route.dart';
import 'package:landgrab/routes/author/capture_puzzlet_route.dart';
import 'package:landgrab/routes/author/my_drafts_route.dart';
import 'package:landgrab/widgets/landgrab_app_bar.dart';

class AuthorRoute extends StatelessWidget {
  final LandgrabApi api;
  const AuthorRoute({super.key, required this.api});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: LandgrabAppBar(title: 'Author'),
      body: ListView(
        children: [
          _Tile(
            icon: Icons.map_outlined,
            title: 'Browse the map',
            subtitle: 'See nearby puzzlets by difficulty and existing poles.',
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => AuthoringMapRoute(api: api)),
            ),
          ),
          _Tile(
            icon: Icons.qr_code_2,
            title: 'Capture a pole',
            subtitle: 'Scan the barcode and record where it is.',
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => CapturePoleRoute(api: api)),
            ),
          ),
          _Tile(
            icon: Icons.edit_note,
            title: 'Submit a puzzlet',
            subtitle: 'Write a question and answer for any pole.',
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => CapturePuzzletRoute(api: api)),
            ),
          ),
          _Tile(
            icon: Icons.wash,
            title: 'Add a bathroom',
            subtitle: 'Mark a bathroom so players can find one.',
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => CaptureBathroomRoute(api: api)),
            ),
          ),
          _Tile(
            icon: Icons.list_alt,
            title: 'My drafts',
            subtitle: 'Review what you\'ve submitted.',
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => MyDraftsRoute(api: api)),
            ),
          ),
        ],
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _Tile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: Icon(icon, size: 32),
      title: Text(title),
      subtitle: Text(subtitle),
      trailing: const Icon(Icons.chevron_right),
      onTap: onTap,
    );
  }
}
