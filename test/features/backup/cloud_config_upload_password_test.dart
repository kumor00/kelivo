import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:Kelivo/features/backup/cloud_config_actions.dart';
import 'package:Kelivo/l10n/app_localizations.dart';

void main() {
  testWidgets('cloud config upload requires the fixed password', (
    tester,
  ) async {
    final l10n = lookupAppLocalizations(const Locale('zh'));
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => runCloudConfigUpload(context),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text(l10n.backupCloudUpload), findsOneWidget);

    await tester.enterText(find.byType(TextField), '000000');
    await tester.tap(find.text(l10n.backupPageOK));
    await tester.pump();
    expect(find.text(l10n.backupCloudUploadPasswordWrong), findsOneWidget);
    expect(find.text(l10n.backupCloudUpload), findsOneWidget);

    await tester.tap(find.text(l10n.backupPageCancel));
    await tester.pumpAndSettle();
    expect(find.text(l10n.backupCloudUpload), findsNothing);
  });
}
