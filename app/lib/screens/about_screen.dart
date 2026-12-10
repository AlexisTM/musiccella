import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/feedback_mail.dart';
import '../views/app_logo.dart';

/// Opens a link outside the app; tests put their own here.
Future<bool> Function(Uri) openLink = launchUrl;

/// The app's version, feedback by mail, and the licenses of what it is built with.
class AboutScreen extends StatefulWidget {
  const AboutScreen({super.key});

  @override
  State<AboutScreen> createState() => _AboutScreenState();
}

class _AboutScreenState extends State<AboutScreen> {
  var _version = '';

  @override
  void initState() {
    super.initState();
    PackageInfo.fromPlatform().then((p) {
      if (mounted) setState(() => _version = p.version);
    }, onError: (_) {});
  }

  Future<void> _feedback() async {
    final mail = feedbackMail(version: _version, platform: kIsWeb ? 'web' : defaultTargetPlatform.name);
    var sent = false;
    try {
      sent = await openLink(mail);
    } on Object {
      sent = false;
    }
    if (sent || !mounted) return;
    // No mail app (most TVs): the address is shown instead, to write from anywhere.
    await showDialog<void>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Send feedback'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('No mail app was found. Write to us from any device:'),
            const SizedBox(height: 12),
            SelectableText(feedbackAddress, style: Theme.of(d).textTheme.titleMedium),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('Close')),
          FilledButton(
            autofocus: true,
            onPressed: () {
              Clipboard.setData(const ClipboardData(text: feedbackAddress));
              Navigator.pop(d);
            },
            child: const Text('Copy'),
          ),
        ],
      ),
    );
  }

  void _licenses() => showLicensePage(
    context: context,
    applicationName: 'Musiccella',
    applicationVersion: _version,
    applicationIcon: const Padding(padding: EdgeInsets.all(12), child: AppLogo(size: 64)),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    Widget row(Key key, IconData icon, String title, String subtitle, VoidCallback onTap) => Card(
      elevation: 0,
      color: scheme.surfaceContainerHigh,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ListTile(
        key: key,
        contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
        leading: Icon(icon, color: scheme.primary),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text(subtitle),
        trailing: const Icon(Icons.chevron_right),
        onTap: onTap,
      ),
    );
    final identity = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const AppLogo(size: 96),
        const SizedBox(height: 16),
        Text('Musiccella', style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        Text(
          _version.isEmpty ? 'Learn piano, one small step at a time' : 'Version $_version',
          key: const Key('appVersion'),
          style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
        ),
      ],
    );
    final actions = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        row(
          const Key('feedback'),
          Icons.mail_outline,
          'Send feedback',
          'A problem, an idea or a song you miss: write to the team',
          _feedback,
        ),
        const SizedBox(height: 12),
        row(
          const Key('licenses'),
          Icons.article_outlined,
          'Open source licenses',
          'The piano sound, fonts and libraries Musiccella is built with',
          _licenses,
        ),
      ],
    );
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          autofocus: true,
          icon: const BackButtonIcon(),
          tooltip: MaterialLocalizations.of(context).backButtonTooltip,
          onPressed: () => Navigator.maybePop(context),
        ),
        title: const Text('About'),
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, box) => SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: box.maxWidth >= 640
                ? Row(
                    children: [
                      Expanded(flex: 2, child: identity),
                      const SizedBox(width: 24),
                      Expanded(flex: 3, child: actions),
                    ],
                  )
                : Column(children: [identity, const SizedBox(height: 24), actions]),
          ),
        ),
      ),
    );
  }
}
