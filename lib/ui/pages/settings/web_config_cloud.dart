// ciyue-web: buttons on the cloud sync page that copy the web dictionary
// settings by hand, in either direction, with versions to pick from.

import "dart:async";

import "package:ciyue/services/backup.dart" show onWebSettingsImported;
import "package:ciyue/services/cloud_sync/session_service.dart";
import "package:ciyue/services/cloud_sync/web_config_cloud.dart";
import "package:ciyue/services/cloud_sync/web_config_device.dart";
import "package:ciyue/services/cloud_sync/web_settings.dart";
import "package:ciyue/services/cloud_sync/web_settings_app.dart";
import "package:ciyue/src/generated/i18n/app_localizations.dart";
import "package:ciyue/ui/core/settings_group.dart";
import "package:ciyue/ui/pages/settings/backup/web_restore_dialog.dart";
import "package:material_ui/material_ui.dart";

const _namesShown = 8;

String _when(DateTime time) {
  final t = time.toLocal();
  String two(int n) => n.toString().padLeft(2, "0");
  return "${t.year}-${two(t.month)}-${two(t.day)} "
      "${two(t.hour)}:${two(t.minute)}";
}

String _versionLabel(WebConfigVersion version) => version.device.isEmpty
    ? _when(version.time)
    : "${_when(version.time)} · ${version.device}";

class WebConfigCloudCard extends StatefulWidget {
  final CloudSyncSessionService session;

  /// Builds the cloud copy for a connected folder; tests replace it.
  final WebSettingsSource Function() source;

  const WebConfigCloudCard({
    super.key,
    required this.session,
    this.source = appWebSettingsSource,
  });

  @override
  State<WebConfigCloudCard> createState() => _WebConfigCloudCardState();
}

class _WebConfigCloudCardState extends State<WebConfigCloudCard> {
  var _busy = false;
  String? _status;
  String _deviceName = "";

  @override
  void initState() {
    super.initState();
    unawaited(
      webConfigDeviceName().then((name) {
        if (mounted) setState(() => _deviceName = name);
      }),
    );
  }

  Future<T> _withCloud<T>(Future<T> Function(WebConfigCloud cloud) action) =>
      widget.session.withConfiguredStore(
        (store, configuration) => action(
          WebConfigCloud(
            fileStore: store,
            remoteRoot: configuration.remoteRoot,
            source: widget.source(),
            device: _deviceName,
          ),
        ),
      );

  Future<void> _run(
    Future<String?> Function(AppLocalizations l10n) task,
  ) async {
    final l10n = AppLocalizations.of(context)!;
    setState(() {
      _busy = true;
      _status = null;
    });
    String? status;
    try {
      status = await task(l10n);
    } catch (e) {
      status = l10n.webConfigFailed("$e");
    }
    if (mounted) {
      setState(() {
        _busy = false;
        _status = status;
      });
    }
  }

  Future<String?> _upload(AppLocalizations l10n) async {
    final local = await widget.source().read();
    if (!mounted) return null;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.webConfigUpload),
        content: Text(
          l10n.webConfigUploadConfirm(
            local.keys.where((k) => k.startsWith("dict:")).length,
            local.keys.where((k) => k.startsWith("preset:")).length,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            key: const ValueKey("webConfigUploadConfirm"),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.webConfigOverwrite),
          ),
        ],
      ),
    );
    if (ok != true) return null;
    await _withCloud((cloud) => cloud.upload());
    return l10n.webConfigUploaded;
  }

  Future<String?> _download(AppLocalizations l10n) => _withCloud((cloud) async {
    final versions = await cloud.versions();
    if (versions.isEmpty) return l10n.webConfigNoVersions;
    if (!mounted) return null;
    final version = await showDialog<WebConfigVersion>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: Text(l10n.webConfigPickVersion),
        children: [
          for (final (index, version) in versions.indexed)
            SimpleDialogOption(
              key: ValueKey("webConfigVersion$index"),
              onPressed: () => Navigator.of(dialogContext).pop(version),
              child: Text(
                index == 0
                    ? "${_versionLabel(version)} · ${l10n.webConfigLatest}"
                    : _versionLabel(version),
              ),
            ),
        ],
      ),
    );
    if (version == null) return null;
    final snapshot = await cloud.read(version);
    final local = await widget.source().read();
    final target = exactWebSettingsTarget(snapshot, local);
    if (target.isEmpty) return l10n.webConfigNothingChanges;
    final removed = [
      for (final entry in target.entries)
        if (entry.value == null) webRestoreLabel(entry.key, l10n),
    ];
    final changed = target.length - removed.length;
    if (!mounted) return null;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.webConfigDownload),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l10n.webConfigDownloadConfirm(_versionLabel(version))),
              const SizedBox(height: 8),
              if (changed > 0) Text(l10n.webConfigDownloadChanges(changed)),
              if (removed.isNotEmpty) ...[
                Text(l10n.webConfigDownloadRemoves(removed.length)),
                for (final name in removed.take(_namesShown)) Text("• $name"),
                if (removed.length > _namesShown)
                  Text(l10n.webRestoreMore(removed.length - _namesShown)),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            key: const ValueKey("webConfigDownloadConfirm"),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.webConfigOverwrite),
          ),
        ],
      ),
    );
    if (ok != true) return null;
    await widget.source().apply(target);
    onWebSettingsImported?.call();
    return l10n.webConfigDownloaded;
  });

  Future<void> _rename(AppLocalizations l10n) async {
    final controller = TextEditingController(text: _deviceName);
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.webConfigDeviceName),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(helperText: l10n.webConfigDeviceNameHint),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(controller.text),
            child: Text(l10n.save),
          ),
        ],
      ),
    );
    controller.dispose();
    if (name == null) return;
    await setWebConfigDeviceName(name);
    final saved = await webConfigDeviceName();
    if (mounted) setState(() => _deviceName = saved);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    return SettingsGroupCard(
      children: [
        ListTile(
          leading: const Icon(Icons.language_rounded),
          title: Text(l10n.webConfigCloud),
          subtitle: Text(l10n.webConfigCloudDescription),
        ),
        ListTile(
          key: const ValueKey("webConfigUpload"),
          leading: const Icon(Icons.cloud_upload_outlined),
          title: Text(l10n.webConfigUpload),
          enabled: !_busy,
          onTap: () => _run(_upload),
        ),
        ListTile(
          key: const ValueKey("webConfigDownload"),
          leading: const Icon(Icons.cloud_download_outlined),
          title: Text(l10n.webConfigDownload),
          enabled: !_busy,
          onTap: () => _run(_download),
        ),
        ListTile(
          key: const ValueKey("webConfigDeviceName"),
          leading: const Icon(Icons.devices_rounded),
          title: Text(l10n.webConfigDeviceName),
          subtitle: Text(_deviceName),
          enabled: !_busy,
          onTap: () => _rename(l10n),
        ),
        if (_busy) const LinearProgressIndicator(),
        if (_status != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Text(_status!, style: theme.textTheme.bodySmall),
          ),
      ],
    );
  }
}
