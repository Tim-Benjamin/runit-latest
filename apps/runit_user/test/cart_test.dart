import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:runit_core/runit_core.dart';
import 'package:runit_user/market/cart.dart';

ShopItem _item(String id, String shop, double price) => ShopItem.fromJson({
      'id': id,
      'shop_id': shop,
      'shop_name': 'Shop $shop',
      'name': 'Item $id',
      'price': price,
      'images': <String>[],
    });

void main() {
  test('cart keeps one shop, merges lines and totals', () {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final cart = c.read(cartProvider.notifier);

    expect(cart.add(_item('a', '1', 30), qty: 2), CartAdd.added);
    expect(cart.add(_item('b', '1', 5), qty: 3), CartAdd.added);
    expect(cart.add(_item('a', '1', 30)), CartAdd.added);
    expect(c.read(cartProvider).count, 6);
    expect(c.read(cartProvider).total, 3 * 30 + 3 * 5);

    // Another shop asks first and changes nothing…
    expect(cart.add(_item('x', '2', 10)), CartAdd.otherShop);
    expect(c.read(cartProvider).shopId, '1');
    // …unless replacing.
    expect(cart.add(_item('x', '2', 10), replace: true), CartAdd.added);
    expect(c.read(cartProvider).shopId, '2');
    expect(c.read(cartProvider).count, 1);

    cart.setQty('x', 0);
    expect(c.read(cartProvider).isEmpty, isTrue);
  });

  test('quantities stay between 1 and 20', () {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final cart = c.read(cartProvider.notifier);
    cart.add(_item('a', '1', 1), qty: 50);
    expect(c.read(cartProvider).qtyOf('a'), CartNotifier.maxQty);
  });

  test('items show a discount only when the old price is higher', () {
    final i = ShopItem.fromJson({'id': 'a', 'shop_id': 's', 'name': 'x', 'price': 30, 'compare_at_price': 35});
    expect(i.percentOff, 14);
    expect(_item('b', 's', 10).percentOff, isNull);
  });
}
