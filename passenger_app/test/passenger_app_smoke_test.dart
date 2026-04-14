import 'package:flutter_test/flutter_test.dart';
import 'package:passenger_app/main.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('passenger app renders core dashboard sections', (tester) async {
    await tester.pumpWidget(const PassengerApp());
    await tester.pump();

    expect(find.text('Passenger Mobile'), findsOneWidget);
    expect(find.text('Passenger Overview'), findsOneWidget);
    expect(find.text('Connection'), findsOneWidget);
  });
}
