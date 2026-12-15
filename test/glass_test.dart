import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:trrn/ui/glass.dart';
import 'package:trrn/ui/glass_android.dart';

void main() {
  testWidgets('the Android glass widgets build, lay out and respond', (
    tester,
  ) async {
    var tapped = -1;
    var pressed = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: GlassBackdrop(
          child: Builder(
            builder: (context) => Scaffold(
              backgroundColor: Colors.transparent,
              appBar: glassAppBar(context, title: const Text('Trrn')),
              body: ListView(
                children: [
                  const GlassSurface(child: Text('pane')),
                  GlassTile(title: const Text('row'), onTap: () => pressed++),
                  GlassButtonView(
                    label: 'رد',
                    icon: Icons.call,
                    tint: GlassTint.green,
                    onTap: () => pressed++,
                  ),
                  GlassButtonView(
                    label: 'قفل',
                    icon: Icons.call_end,
                    tint: GlassTint.red,
                    round: true,
                    onTap: () => pressed++,
                  ),
                ],
              ),
              bottomNavigationBar: GlassTabBarView(
                items: const [
                  GlassTabItem(
                    label: 'الأرقام',
                    symbol: 'circle.grid.3x3.fill',
                    icon: Icons.dialpad,
                  ),
                  GlassTabItem(
                    label: 'المكالمات الأخيرة',
                    symbol: 'clock.fill',
                    icon: Icons.history,
                    badge: 2,
                  ),
                  GlassTabItem(
                    label: 'جهات الاتصال',
                    symbol: 'person.crop.circle.fill',
                    icon: Icons.contacts_outlined,
                  ),
                  GlassTabItem(
                    label: 'الرسايل',
                    symbol: 'message.fill',
                    icon: Icons.sms_outlined,
                    badge: 1,
                  ),
                ],
                selected: 1,
                onSelected: (i) => tapped = i,
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.text('pane'), findsOneWidget);
    expect(find.text('row'), findsOneWidget);

    // The last tab is its own round glass button.
    await tester.tap(find.byIcon(Icons.sms_outlined).last);
    await tester.pumpAndSettle();
    expect(tapped, 3);

    await tester.tap(find.byType(GlassTile));
    await tester.pumpAndSettle();
    expect(pressed, 1);
  });
}
