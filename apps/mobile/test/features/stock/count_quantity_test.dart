// T-5501: a quantity is shown as people write it — no trailing zeros, and
// the decimal separator of the language of the screen (a comma in ru and kk,
// a dot in en). The value itself never changes.
import 'package:flutter_test/flutter_test.dart';
import 'package:letflow/features/stock/count_models.dart';
import 'package:letflow/i18n/ui_locale.dart';

void main() {
  tearDown(() => setUserUiLocale(null));

  test('the trailing zeros are dropped, the value is not', () {
    setUserUiLocale('en');
    expect(countQuantityText('2.500'), '2.5');
    expect(countQuantityText('12.500'), '12.5');
    expect(countQuantityText('5.000'), '5');
    expect(countQuantityText('0.000'), '0');
    expect(countQuantityText('2.5000'), '2.5');
    // A text that is already short stays as it is.
    expect(countQuantityText('12.5'), '12.5');
    expect(countQuantityText('2'), '2');
    expect(countQuantityText('0.050'), '0.05');
  });

  test('the separator follows the language of the screen', () {
    setUserUiLocale('en');
    expect(countQuantityText('2.500'), '2.5');
    setUserUiLocale('ru');
    expect(countQuantityText('2.500'), '2,5');
    expect(countQuantityText('5.000'), '5');
    setUserUiLocale('kk');
    expect(countQuantityText('2.500'), '2,5');
  });

  test('no quantity and no decimal text', () {
    setUserUiLocale('ru');
    expect(countQuantityText(null), '');
    expect(countQuantityText(''), '');
    // A text that is no decimal is returned unchanged.
    expect(countQuantityText('abc'), 'abc');
    expect(countQuantityText('2,500'), '2,500');
  });
}
