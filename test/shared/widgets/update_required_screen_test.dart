import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:Kelivo/l10n/app_localizations.dart';
import 'package:Kelivo/shared/widgets/update_required_screen.dart';

Widget wrap(Widget child) => MaterialApp(
  locale: const Locale('en'),
  supportedLocales: AppLocalizations.supportedLocales,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  home: child,
);

void useTallSurface(WidgetTester tester) {
  tester.view.physicalSize = const Size(1000, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

void main() {
  testWidgets(
    'explains that updating the app is required without external tool links',
    (tester) async {
      useTallSurface(tester);
      await tester.pumpWidget(
        wrap(
          const UpdateRequiredScreen(diagnosticCode: 'database_schema_too_new'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Update AI之家 to continue'), findsOneWidget);
      expect(find.text('If you need an older version'), findsNothing);
      expect(
        find.textContaining('export a backup from Settings'),
        findsNothing,
      );
      expect(find.textContaining('kelivo.psycheas.top'), findsNothing);
      expect(find.text('Open conversion tool'), findsNothing);
      expect(
        find.textContaining('Diagnostic code: database_schema_too_new'),
        findsOneWidget,
      );
    },
  );
}
