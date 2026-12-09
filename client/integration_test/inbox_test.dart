import 'package:integration_test/integration_test.dart';

import '../test/inbox_test.dart' show verifyInboxWorkflow;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  verifyInboxWorkflow();
}
