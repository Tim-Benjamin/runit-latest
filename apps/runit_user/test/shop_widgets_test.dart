import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:runit_core/runit_core.dart';
import 'package:runit_user/market/cart.dart';
import 'package:runit_user/market/delivery_ride.dart';
import 'package:runit_user/market/market_cards.dart';
import 'package:runit_user/market/market_widgets.dart';
import 'package:runit_user/market/storefront.dart';

ShopItem _item({bool open = true}) => ShopItem.fromJson({
      'id': 'a',
      'shop_id': 's',
      'shop_name': 'Stitch Corner',
      'shop_is_open': open,
      'name': 'Campus tee',
      'price': 60,
      'compare_at_price': 75,
      'images': <String>[],
    });

Shop _shop({required bool open}) => Shop.fromJson({
      'id': 's',
      'name': 'A shop with quite a long name',
      'kind': 'fashion',
      'is_open': open,
      'likes': 168,
    });

Future<ProviderContainer> _pump(WidgetTester tester, Widget child, {double textScale = 1}) async {
  final container = ProviderContainer(retry: (_, _) => null);
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        home: MediaQuery.withClampedTextScaling(
          minScaleFactor: textScale,
          child: Scaffold(body: Center(child: child)),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

void main() {
  testWidgets('+ adds the item, then − takes it out again', (tester) async {
    final c = await _pump(tester, AddStepper(item: _item()));
    await tester.tap(find.byIcon(Icons.add_rounded));
    await tester.pumpAndSettle();
    expect(c.read(cartProvider).qtyOf('a'), 1);
    expect(tester.getSize(find.byType(AddStepper)).width, 116);

    await tester.tap(find.byIcon(Icons.remove_rounded));
    await tester.pumpAndSettle();
    expect(c.read(cartProvider).isEmpty, isTrue);
    expect(tester.getSize(find.byType(AddStepper)).width, 44);
  });

  testWidgets('a closed shop’s items have no + button', (tester) async {
    await _pump(tester, AddStepper(item: _item(open: false)));
    expect(find.byIcon(Icons.add_rounded), findsNothing);
  });

  testWidgets('the quantity picker stays one row tall', (tester) async {
    // It once filled the screen and hid the item page behind the Add bar.
    await _pump(tester, QtyStepper(value: 1, onChanged: (_) {}));
    expect(tester.getSize(find.byType(QtyStepper)).height, lessThan(60));
  });

  for (final scale in [1.0, 1.6]) {
    testWidgets('storefronts fit, open and closed, at text size $scale', (tester) async {
      for (final open in [true, false]) {
        await _pump(
          tester,
          Builder(
            builder: (context) => SizedBox(
              height: StorefrontCard.heightFor(context),
              child: StorefrontCard(shop: _shop(open: open), width: 169, onOpen: (_, _) {}),
            ),
          ),
          textScale: scale,
        );
        expect(find.byType(Shutter), open ? findsNothing : findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('item cards fit at text size $scale', (tester) async {
      await _pump(
        tester,
        Builder(
          builder: (context) => SizedBox(
            width: 240,
            height: 240 + ItemCard.textHeight(context),
            child: ItemCard(item: _item(), onOpen: (_, _) {}),
          ),
        ),
        textScale: scale,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a page opened from a card shows itself while it opens and closes', (tester) async {
    late BuildContext home;
    await _pump(tester, Builder(builder: (context) {
      home = context;
      return const SizedBox();
    }));
    const page = MorphPage<void>(
      origin: MorphOrigin(rect: Rect.fromLTWH(20, 300, 160, 200), color: Colors.white, radius: 18),
      reveal: true,
      child: Material(child: Center(child: Text('the shop'))),
    );
    Navigator.of(home).push(page.createRoute(home)).ignore();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    final shown = find.ancestor(of: find.text('the shop'), matching: find.byType(Opacity));
    expect(tester.widget<Opacity>(shown.first).opacity, 1);

    await tester.pumpAndSettle();
    Navigator.of(home).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.widget<Opacity>(shown.first).opacity, 1);
    await tester.pumpAndSettle();
    expect(find.text('the shop'), findsNothing);
  });

  testWidgets('the runner leaves, then comes back with the chosen category', (tester) async {
    Future<void> show(ShopKind? kind) =>
        tester.pumpWidget(MaterialApp(home: Scaffold(body: DeliveryRide(kind: kind))));
    ShopKind? carried() => tester.widget<ShopKindArt>(find.byType(ShopKindArt)).kind;

    await show(null);
    await tester.pump(const Duration(seconds: 3));
    await show(ShopKind.fashion);
    await tester.pump(const Duration(milliseconds: 50));
    expect(carried(), isNull);
    await tester.pump(const Duration(milliseconds: 1000));
    await tester.pump();
    expect(carried(), ShopKind.fashion);
  });

  test('a shop keeps its colour', () {
    expect(shopColor('f879bc90'), shopColor('f879bc90'));
  });
}
