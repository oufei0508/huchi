import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/app_info.dart';
import '../../widgets/common.dart';
import '../../widgets/fox_mascot.dart';

/// 「請我喝杯咖啡」: opens the developer's sponsor page in the browser.
/// Voluntary: it unlocks nothing, and the app never handles a payment.
class SupportCard extends StatelessWidget {
  const SupportCard({super.key, this.url = AppInfo.sponsorUrl, this.open = _openBrowser});

  final String url;
  final Future<bool> Function(Uri) open;

  static Future<bool> _openBrowser(Uri u) => launchUrl(u, mode: LaunchMode.externalApplication);

  /// The page to open, or null (card hidden) unless [url] is a full https
  /// address.
  static Uri? link(String url) {
    final u = Uri.tryParse(url);
    return u != null && u.scheme == 'https' && u.host.contains('.') ? u : null;
  }

  @override
  Widget build(BuildContext context) {
    final target = link(url);
    if (target == null) return const SizedBox.shrink();
    final t = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: SectionCard(
        title: '支持開發者',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const FoxSays(
              mood: FoxMood.happy,
              text: '用得順手的話，可以請開發者喝杯咖啡。沒請也沒關係，功能都一樣喔。',
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: () async {
                final ok = await open(target).catchError((_) => false);
                if (!ok && context.mounted) showMessage(context, '無法開啟瀏覽器，網址：$target');
              },
              icon: const Icon(Icons.local_cafe_outlined),
              label: const Text('請我喝杯咖啡'),
            ),
            const SizedBox(height: 8),
            Text(
              '會用瀏覽器開啟 ${target.host}，付款在那邊完成，App 不經手。完全自願，不會解鎖任何功能。',
              style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}
