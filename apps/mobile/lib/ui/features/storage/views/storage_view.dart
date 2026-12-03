import 'package:material_ui/material_ui.dart';
import 'package:noklyr/ui/core/widgets/noklyr_empty_state.dart';

/// S3 / R2 / MinIO Object Storage tab.
class StorageView extends StatelessWidget {
  const StorageView({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Storage'),
      ),
      body: const NoklyrEmptyState(
        icon: Icons.dns_outlined,
        badge: 'S3 SigV4 · v0.1',
        title: 'No storage buckets configured',
        subtitle:
            'Browse AWS S3, Cloudflare R2, MinIO, OVH, or Scaleway buckets, preview files, share presigned URLs, and edit text/YAML configs inline.',
      ),
    );
  }
}
