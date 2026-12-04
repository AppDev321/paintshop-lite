import 'package:material_ui/material_ui.dart';

import '../../../../core/widgets/admin_ui.dart';
import '../../../subscriptions/domain/subscription_summary.dart';

class RegisteredDeviceCard extends StatelessWidget {
  const RegisteredDeviceCard({
    super.key,
    required this.device,
    required this.shopActive,
    required this.onDownload,
    required this.onRevoke,
    required this.onReactivate,
  });
  final Map<String, dynamic> device;
  final bool shopActive;
  final VoidCallback? onDownload, onRevoke, onReactivate;

  @override
  Widget build(BuildContext context) => Card(
    child: ListTile(
      leading: AdminIconTile(
        device['platform'] == 'windows' ? Icons.computer : Icons.phone_android,
      ),
      title: Text(
        '${device['device_name']} · ${device['device_code']}',
        style: Theme.of(context).textTheme.titleMedium,
      ),
      subtitle: Text(
        '${device['status']} · ${device['platform']} · Last contact: ${billingDate(device['last_seen_at'])}',
      ),
      trailing: device['status'] == 'active'
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (shopActive)
                  IconButton(
                    tooltip: 'Download signed license',
                    icon: const Icon(Icons.download),
                    onPressed: onDownload,
                  ),
                TextButton(onPressed: onRevoke, child: const Text('Revoke')),
              ],
            )
          : TextButton(
              onPressed: onReactivate,
              child: const Text('Reactivate'),
            ),
    ),
  );
}
