import 'package:flutter/widgets.dart';
import 'package:pixelbelt/ui/adaptive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pixelbelt/screens/text_tab.dart';
import 'package:pixelbelt/theme.dart';

void main() {
  testWidgets('el efecto elegido viaja en el comando de texto', (tester) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    Map<String, dynamic>? sent;
    await tester.pumpWidget(
      AdaptiveApp(
        mode: AppMode.dark,
        home: AScaffold(
          body: TextTab(
            canSend: true,
            onSend: (cmd) async {
              sent = cmd;
              return true;
            },
            onSendImage: (_, _) async => true,
          ),
        ),
      ),
    );

    await tester.tap(find.text('Marquesina'));
    await tester.pump();
    await tester.tap(find.text('Enviar al display'));
    await tester.pump();

    expect(sent?['c'], 'text');
    expect(sent?['e'], 'scroll');
    expect(sent?['t'], 'Hola');
  });
}
