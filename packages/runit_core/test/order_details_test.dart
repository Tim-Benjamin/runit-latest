import 'package:flutter_test/flutter_test.dart';
import 'package:runit_core/runit_core.dart';

void main() {
  test('every category has a form with at least one required question', () {
    for (final c in OrderCategory.requestable) {
      expect(c.form.fields.any((f) => f.required), isTrue, reason: c.name);
    }
  });

  test('the four RunIt categories, plus Marketplace orders', () {
    expect(OrderCategory.requestable.map((c) => c.name), ['food', 'groceries', 'gas', 'parcel']);
    expect(OrderCategory.parse('shop'), OrderCategory.shop);
    expect(OrderCategory.parse('prints'), OrderCategory.groceries); // retired value
  });

  test('gas summary reads naturally', () {
    final form = OrderCategory.gas.form;
    final s = form.summary(form.clean({...form.initialValues(), 'size': '12.5kg'}), 'Total, Kwaprow');
    expect(s, startsWith('Refill 12.5 kg gas cylinder'));
    expect(s, contains('at Total, Kwaprow'));
  });

  test('parcel needs a pickup and buys nothing', () {
    expect(OrderCategory.parcel.form.pickupRequired, isTrue);
    expect(OrderCategory.parcel.buysItems, isFalse);
  });

  test('clean drops empty answers and unknown keys', () {
    final form = OrderCategory.food.form;
    final cleaned = form.clean({'items': '  2 jollof  ', 'extras': ' ', 'hack': 'x'});
    expect(cleaned, {'items': '2 jollof'});
  });

  test('phone validation accepts Ghana numbers', () {
    const f = DetailField(key: 'p', label: 'Phone', kind: DetailKind.phone);
    expect(f.validate('024 123 4567'), isNull);
    expect(f.validate('233241234567'), isNull);
    expect(f.validate('12345'), isNotNull);
    expect(f.validate(''), isNull); // optional
  });

  test('summary always fits the database limits', () {
    final form = OrderCategory.food.form;
    expect(form.summary({'items': 'x' * 900}, null).length, lessThanOrEqualTo(600));
    expect(form.summary({}, null).length, greaterThanOrEqualTo(3));
  });

  test('runner sees readable rows', () {
    final order = RunitOrder.fromJson({
      'id': 'o1',
      'campus_id': 'c',
      'customer_id': 'u',
      'category': 'gas',
      'description': 'Refill',
      'details': {'size': '12.5kg', 'fill': 'full'},
      'dropoff_label': 'Valco',
      'dropoff_lat': 5.1,
      'dropoff_lng': -1.2,
      'suggested_fee': 6,
      'status': 'pending',
    });
    expect(order.detailRows, contains(('Cylinder size', '12.5 kg')));
  });

  test('shop orders list their cart lines for the runner', () {
    final order = RunitOrder.fromJson({
      'id': 'o', 'number': 1, 'campus_id': 'c', 'customer_id': 'u', 'category': 'shop',
      'description': 'x', 'dropoff_label': 'Valco', 'dropoff_lat': 5.1, 'dropoff_lng': -1.3,
      'item_budget': 75, 'suggested_fee': 7.5, 'status': 'pending', 'dispatch_wave': 1,
      'created_at': DateTime.now().toIso8601String(),
      'details': {
        'shop_phone': '0241234567',
        'items': [
          {'name': 'Jollof', 'qty': 2, 'price': 30, 'note': 'extra shito'},
          {'name': 'Sobolo', 'qty': 3, 'price': 5},
        ],
      },
    });
    expect(order.shopLines.length, 2);
    expect(order.detailRows.first, ('2× Jollof', 'GH₵ 60.00 · “extra shito”'));
    expect(order.detailRows.last, ('Shop phone', '0241234567'));
  });

  test('customers can cancel until the runner starts buying', () {
    RunitOrder order(String status, {String? buyingAt}) => RunitOrder.fromJson({
          'id': 'o', 'campus_id': 'c', 'customer_id': 'u', 'category': 'food', 'status': status,
          'buying_at': buyingAt,
        });
    expect(order('pending').canCustomerCancel, isTrue);
    expect(order('accepted').canCustomerCancel, isTrue);
    expect(order('accepted', buyingAt: '2026-12-28T10:00:00Z').canCustomerCancel, isFalse);
    expect(order('on_the_way').canCustomerCancel, isFalse);
  });

  test('rating label', () {
    expect(ratingLabel(null, 0), 'New runner');
    expect(ratingLabel(4.75, 12), '★ 4.8 (12)');
  });
}
