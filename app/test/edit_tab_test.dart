import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:pixelbelt/ui/adaptive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pixelbelt/screens/edit_tab.dart';
import 'package:pixelbelt/theme.dart';

void main() {
  testWidgets('agrega texto, lo mueve y lo aplana a un frame', (tester) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    Uint8List? sent;
    await tester.pumpWidget(
      AdaptiveApp(
        mode: AppMode.dark,
        home: AScaffold(
          body: EditTab(
            canSend: true,
            onSend: (data, progress) async {
              sent = data;
              progress(1);
              return true;
            },
          ),
        ),
      ),
    );

    expect(find.text('Vacío'), findsOneWidget);

    await tester.tap(find.widgetWithText(AButton, 'Texto'));
    await tester.pump();

    expect(find.text('Capa'), findsOneWidget);
    expect(find.text('Escala  1.0×'), findsOneWidget);

    await tester.drag(find.byType(AspectRatio), const Offset(36, 10));
    await tester.pump();

    await tester.runAsync(() async {
      await tester.tap(find.text('Enviar al display'));
      await Future<void>.delayed(const Duration(milliseconds: 800));
    });
    await tester.pump();

    expect(sent, isNotNull);
    expect(sent!.length, 320 * 170 * 2);
    expect(sent!.any((b) => b != 0), isTrue);
  });

  testWidgets('con el teclado abierto el campo sigue visible', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      AdaptiveApp(
        mode: AppMode.dark,
        home: AScaffold(
          resizeToAvoidBottomInset: false,
          body: EditTab(onSend: _noop, canSend: true),
        ),
      ),
    );

    await tester.tap(find.widgetWithText(AButton, 'Texto'));
    await tester.pump();
    await tester.tap(find.byType(ATextField));
    await tester.pump();

    expect(tester.testTextInput.isVisible, isTrue);

    tester.view.viewInsets = const FakeViewPadding(bottom: 340);
    await tester.pump();

    expect(tester.testTextInput.isVisible, isTrue);
    expect(tester.getSize(find.byType(AspectRatio)).width, greaterThan(300));
    expect(tester.getSize(find.byType(ATextField)).height, greaterThan(40));
    expect(tester.takeException(), isNull);
  });
}

Future<bool> _noop(Uint8List data, void Function(double) progress) async =>
    true;
