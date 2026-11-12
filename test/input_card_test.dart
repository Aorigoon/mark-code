import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:termoox/core/widgets/input_card.dart';
import 'package:termoox/features/agent/widgets/plan_card.dart';

void main() {
  testWidgets('input card lays out a login form', (tester) async {
    final email = TextEditingController(), pass = TextEditingController();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: Column(children: [
            InputCard(
              leading: const SiteIcon(name: 'Login', size: 34),
              title: 'Login',
              description: 'Enter your Google credentials and Mark will save them to your encrypted vault.',
              onClose: () {},
              secured: true,
              children: [
                PillField(controller: email, hint: 'Email'),
                const SizedBox(height: 14),
                PillField(controller: pass, hint: 'Password', secret: true),
              ],
              actions: [CardButton(label: 'Login', primary: true, onTap: () {})],
            ),
            const DoneChip(text: 'Google login saved'),
          ]),
        ),
      ),
    ));
    expect(find.text('Login'), findsNWidgets(2));
    expect(find.text('Mark'), findsOneWidget);
    expect(find.byIcon(Icons.visibility_outlined), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('site icon guesses domains from names', () {
    expect(SiteIcon.guess(null, 'Google login'), 'google.com');
    expect(SiteIcon.guess('https://www.github.com/login', 'x'), 'github.com');
    expect(SiteIcon.guess(null, 'Something odd'), isNull);
  });

  test('card label comes from the marker', () {
    const t = '<!-- card: Research -->\n# Market scan\n\nText';
    expect(cardLabelOf(t), 'Research');
    expect(cardKind(t), 'Research');
    expect(splitPlan(t).$1, 'Market scan');
    expect(isRealPlan(t, planMode: false), isFalse);
    expect(cardKind('<!-- card -->\n# Launch plan\n1. a'), 'Plan');
  });
}
