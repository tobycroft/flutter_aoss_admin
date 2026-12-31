import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:aoss_admin/main.dart';

void main() {
  testWidgets('App boots into splash without crashing', (tester) async {
    await tester.pumpWidget(const ProviderScope(child: AossAdminApp()));
    // Splash 阶段有一个 CircularProgressIndicator。
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });
}
