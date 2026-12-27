import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';

import '../../core/models/backup.dart';
import '../../core/providers/backup_provider.dart';
import '../../core/providers/settings_provider.dart';
import '../../core/services/backup/backup_cancel_token.dart';
import '../../core/services/backup/cloud_config_service.dart';
import '../../core/services/backup/cloud_config_token_store.dart';
import '../../core/services/backup/data_sync.dart';
import '../../l10n/app_localizations.dart';
import '../../shared/widgets/snackbar.dart';
import '../../theme/app_semantic_colors.dart';
import 'backup_restart_dialog.dart';
import 'backup_restore_error_message.dart';
import 'backup_task_runner.dart';
import 'forward_compat_consent_dialog.dart';
import 'widgets/backup_encryption_tile.dart';

class _CloudConfigSchemaTooNew implements Exception {
  const _CloudConfigSchemaTooNew();
}

String _cloudConfigErrorMessage(AppLocalizations l10n, Object error) {
  if (error is _CloudConfigSchemaTooNew) {
    return l10n.backupPageSchemaTooNewMessage;
  }
  if (error is CloudConfigException) {
    return switch (error.code) {
      'unauthorized' => l10n.backupCloudUnauthorized,
      'not_found' => l10n.backupCloudNotFound,
      'config_too_large' => l10n.backupCloudTooLarge,
      _ => l10n.backupCloudFailed(error.code),
    };
  }
  return l10n.backupCloudFailed(backupRestoreErrorMessage(l10n, error));
}

Future<bool> editCloudConfigToken(BuildContext context) async {
  final l10n = AppLocalizations.of(context)!;
  const store = CloudConfigTokenStore();
  final existing = await store.read();
  if (!context.mounted) return false;
  final idController = TextEditingController(text: existing?.clientId ?? '');
  final secretController = TextEditingController(
    text: existing?.clientSecret ?? '',
  );
  final credentials = await showDialog<CloudConfigCredentials>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      backgroundColor: dialogContext.overlaySurface,
      title: Text(l10n.backupCloudToken),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: idController,
            autofocus: true,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(labelText: l10n.backupCloudClientId),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: secretController,
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              labelText: l10n.backupCloudClientSecret,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            l10n.backupCloudTokenHint,
            style: TextStyle(
              fontSize: 12,
              color: Theme.of(dialogContext).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: Text(l10n.backupPageCancel),
        ),
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(
            CloudConfigCredentials(
              clientId: idController.text.trim(),
              clientSecret: secretController.text.trim(),
            ),
          ),
          child: Text(l10n.multiKeyPageSave),
        ),
      ],
    ),
  );
  idController.dispose();
  secretController.dispose();
  if (credentials == null ||
      credentials.clientId.isEmpty ||
      credentials.clientSecret.isEmpty) {
    if (credentials != null && context.mounted) {
      showAppSnackBar(
        context,
        message: l10n.backupCloudTokenRequired,
        type: NotificationType.info,
      );
    }
    return false;
  }
  try {
    await store.save(credentials);
  } catch (error) {
    if (context.mounted) {
      showAppSnackBar(
        context,
        message: _cloudConfigErrorMessage(l10n, error),
        type: NotificationType.error,
      );
    }
    return false;
  }
  if (context.mounted) {
    showAppSnackBar(
      context,
      message: l10n.backupCloudTokenSaved,
      type: NotificationType.success,
    );
  }
  return true;
}

Future<void> runCloudConfigUpload(BuildContext context) async {
  final l10n = AppLocalizations.of(context)!;
  const store = CloudConfigTokenStore();
  final credentials = await store.read();
  if (!context.mounted) return;
  if (credentials == null) {
    showAppSnackBar(
      context,
      message: l10n.backupCloudTokenRequired,
      type: NotificationType.info,
    );
    return;
  }
  final backup = context.read<BackupProvider>();
  final config = context.read<SettingsProvider>().webDavConfig;
  await runBackupTask(
    context,
    title: l10n.backupCloudUpload,
    errorMessage: (error) => _cloudConfigErrorMessage(l10n, error),
    task: (handle) async {
      final file = await backup.exportToFile(
        config.copyWith(scope: BackupScope.allConfiguration),
        password: await backupPasswordForExport(context),
        onProgress: handle.report,
        cancelToken: handle.cancelToken,
      );
      await DataSync.completeLocalFileExport(
        exported: file,
        persist: (exported) async {
          handle.cancelToken.throwIfCancelled();
          await CloudConfigService().upload(
            clientId: credentials.clientId,
            clientSecret: credentials.clientSecret,
            file: exported,
            onProgress: handle.report,
            cancelToken: handle.cancelToken,
          );
        },
      );
    },
    onSuccess: () async {
      if (!context.mounted) return;
      showAppSnackBar(
        context,
        message: l10n.backupCloudUploaded,
        type: NotificationType.success,
      );
    },
  );
}

Future<bool?> _confirmCloudDownload(
  BuildContext context,
  AppLocalizations l10n,
) {
  return showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      backgroundColor: dialogContext.overlaySurface,
      title: Text(l10n.backupCloudDownloadConfirmTitle),
      content: Text(l10n.backupCloudDownloadConfirmBody),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: Text(l10n.backupPageCancel),
        ),
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: Text(l10n.backupCloudDownloadConfirmAction),
        ),
      ],
    ),
  );
}

Future<void> runCloudConfigDownload(BuildContext context) async {
  final l10n = AppLocalizations.of(context)!;
  const store = CloudConfigTokenStore();
  final credentials = await store.read();
  if (!context.mounted) return;
  if (credentials == null) {
    showAppSnackBar(
      context,
      message: l10n.backupCloudTokenRequired,
      type: NotificationType.info,
    );
    return;
  }
  final confirmed = await _confirmCloudDownload(context, l10n);
  if (confirmed != true || !context.mounted) return;
  final backup = context.read<BackupProvider>();
  final config = context.read<SettingsProvider>().webDavConfig;
  var restored = false;
  final ok = await runBackupTask(
    context,
    title: l10n.backupCloudDownload,
    errorMessage: (error) => _cloudConfigErrorMessage(l10n, error),
    task: (handle) async {
      final tempDirectory = Directory(
        p.join((await getTemporaryDirectory()).path, 'kelivo_cloud_config'),
      );
      await tempDirectory.create(recursive: true);
      final file = File(
        p.join(
          tempDirectory.path,
          'cloud_config_${DateTime.now().microsecondsSinceEpoch}.zip',
        ),
      );
      try {
        await CloudConfigService().download(
          clientId: credentials.clientId,
          clientSecret: credentials.clientSecret,
          destination: file,
          onProgress: handle.report,
          cancelToken: handle.cancelToken,
        );
        if (!context.mounted) {
          throw const BackupCancelledException();
        }
        final decision = await resolveForwardCompatibility(context, file);
        if (decision == ForwardCompatDecision.cancelled) {
          throw const BackupCancelledException();
        }
        if (decision == ForwardCompatDecision.unreadable) {
          throw const _CloudConfigSchemaTooNew();
        }
        if (!context.mounted) {
          throw const BackupCancelledException();
        }
        await backup.restoreFromLocalFile(
          file,
          config.copyWith(scope: BackupScope.allConfiguration),
          mode: RestoreMode.overwrite,
          onProgress: handle.report,
          cancelToken: handle.cancelToken,
          onPassword: backupPasswordPrompt(context),
          onForwardCompatibility: forwardCompatibilityPrompt(context),
          allowUnverifiedForwardCompatible:
              decision == ForwardCompatDecision.proceedUnverified,
        );
        restored = true;
      } finally {
        try {
          if (await file.exists()) await file.delete();
        } catch (_) {}
      }
    },
  );
  if (!ok || !restored || !context.mounted) return;
  await showBackupRestartRequiredDialog(
    context,
    skippedConversations: backup.skippedConversations,
  );
}
