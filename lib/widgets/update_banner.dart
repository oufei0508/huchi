import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app/app_state.dart';
import '../core/services/update_check.dart';
import 'common.dart';

Future<void> openReleasePage(BuildContext context) async {
  final url = UpdateCheck.releasePage;
  final ok = await launchUrl(url, mode: LaunchMode.externalApplication).catchError((_) => false);
  if (!ok && context.mounted) showMessage(context, '無法開啟瀏覽器，網址：$url');
}

/// One line on the home page while a newer version is available.
class UpdateBanner extends StatelessWidget {
  const UpdateBanner({super.key});

  @override
  Widget build(BuildContext context) {
    context.watch<AppState>(); // 「略過」 is a setting.
    final update = context.watch<UpdateCheck>();
    final version = update.announce;
    if (version == null) return const SizedBox.shrink();
    final c = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: c.secondaryContainer,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          contentPadding: const EdgeInsets.only(left: 16, right: 4),
          leading: const Icon(Icons.system_update_alt),
          title: Text('有新版 $version', style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: const Text('點這裡看更新內容並下載，資料會保留'),
          textColor: c.onSecondaryContainer,
          iconColor: c.onSecondaryContainer,
          onTap: () => openReleasePage(context),
          trailing: IconButton(
            tooltip: '略過這一版',
            icon: const Icon(Icons.close),
            onPressed: update.skip,
          ),
        ),
      ),
    );
  }
}
