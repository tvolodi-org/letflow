// T-5456: the one error view of the app — the text centred, 16 px at the
// sides, "Try again" as an outlined button. Every error shows through it.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:letflow/bootstrap/error_screens.dart';
import 'package:letflow/i18n/ui_locale.dart';
import 'package:letflow/shared/error_view.dart';

import '../support/load_test_catalogue.dart';

void main() {
  setUpAll(loadTestMessageCatalogue);
  tearDown(() => setUserUiLocale(null));

  testWidgets('the error text is centred and "Try again" is an outlined button', (
    t,
  ) async {
    setUserUiLocale('ru');
    var retried = 0;
    await t.pumpWidget(
      MaterialApp(home: NetworkUnavailableScreen(onRetry: () => retried++)),
    );
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);

    expect(find.byKey(errorViewKey), findsOneWidget);
    expect(find.byType(OutlinedButton), findsOneWidget);
    expect(find.byKey(errorViewRetryKey), findsOneWidget);
    expect(find.text('Повторить'), findsOneWidget);

    // The text is centred.
    expect(
      t.widget<Text>(find.text('Нет подключения к сети')).textAlign,
      TextAlign.center,
    );
    // 16 px at the sides.
    final padding = t.widget<Padding>(
      find.byKey(errorViewPaddingKey),
    );
    expect(
      padding.padding,
      const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
    );

    await t.tap(find.byKey(errorViewRetryKey));
    expect(retried, 1);
  });

  testWidgets('every error of the app shows the same view', (t) async {
    setUserUiLocale('ru');
    for (final screen in <Widget>[
      const TenantNotFoundScreen(),
      const NetworkUnavailableScreen(),
      const OidcFailureScreen(),
      const SecureStorageUnavailableScreen(),
    ]) {
      await t.pumpWidget(MaterialApp(home: screen));
      await t.pumpAndSettle();
      expect(find.byKey(errorViewKey), findsOneWidget);
      final title = t.widget<Text>(find.byType(Text).first);
      expect(title.textAlign, TextAlign.center);
    }
  });
}
