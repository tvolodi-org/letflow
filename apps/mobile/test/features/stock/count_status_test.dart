// T-5429: the count status is a word in en, ru and kk, never its code.
import 'package:flutter_test/flutter_test.dart';
import 'package:letflow/features/stock/count_models.dart';
import 'package:letflow/i18n/i18n.dart';

import '../../support/load_test_catalogue.dart';

void main() {
  setUpAll(loadTestMessageCatalogue);
  tearDown(() => setUserUiLocale(null));

  for (final locale in ['en', 'ru', 'kk']) {
    test('every status has a word in $locale', () {
      setUserUiLocale(locale);
      for (final status in [...kCountOrderStatuses, 'something_new']) {
        final word = countStatusLabel(status);
        expect(word, isNot(status));
        expect(word, isNot(startsWith('stock.count.status.')));
      }
      for (final status in ['active', 'completed', 'cancelled', 'error']) {
        final id = 'process.instance.status.$status';
        expect(tr(id), isNot(id));
      }
    });
  }

  test('ru and kk words differ from English', () {
    setUserUiLocale('ru');
    expect(countStatusLabel('counting'), 'Идёт подсчёт');
    setUserUiLocale('kk');
    expect(countStatusLabel('counting'), 'Санау жүріп жатыр');
    expect(countStatusLabel('something_new'), 'Белгісіз мәртебе');
  });
}
