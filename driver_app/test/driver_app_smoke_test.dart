import 'package:driver_app/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('driver app renders core dashboard sections', (tester) async {
    await tester.pumpWidget(const DriverApp());
    await tester.pump();

    expect(find.text('Driver Control'), findsOneWidget);
    expect(find.text('Connection'), findsOneWidget);
    expect(find.text('Driver Login'), findsOneWidget);
    expect(find.text('Login as Driver'), findsOneWidget);
  });
}
