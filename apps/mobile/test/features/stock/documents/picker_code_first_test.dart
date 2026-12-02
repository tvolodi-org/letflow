import 'package:flutter_test/flutter_test.dart';
import 'package:letflow/features/stock/documents/document_pickers.dart';

PickerOption _o(String id, String code, String name) =>
    PickerOption(id, '$code  $name', {'code': code, 'name': name});

void main() {
  final all = [
    _o('1', 'B7', 'RA12 shelf'),
    _o('2', 'RA12', 'Rack'),
    _o('3', 'C1', 'Cold'),
  ];

  test('label shows the code first', () {
    expect(all[1].label, 'RA12  Rack');
  });

  test('search by code finds the code match before a name match', () {
    expect(filterOptions(all, 'ra12').map((o) => o.id), ['2', '1']);
  });

  test('search by name still works', () {
    expect(filterOptions(all, 'cold').map((o) => o.id), ['3']);
    expect(filterOptions(all, '').length, 3);
  });
}
