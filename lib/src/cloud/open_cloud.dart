import 'package:football_ai_capture/src/account/account_service.dart';
import 'package:football_ai_capture/src/account/firebase_account_service.dart' show readAccountConfig;
import 'package:football_ai_capture/src/cloud/zero_cloud.dart';

/// La nube de esta compilación, o `null` si no dice con cuál habla.
Future<ZeroCloud?> openZeroCloud(AccountService account) async {
  final String host = (await readAccountConfig())?['cloudHost']?.trim() ?? '';
  if (host.isEmpty) return null;
  return HttpZeroCloud(Uri.https(host), ({required bool fresh}) async {
    try {
      return await account.idToken(fresh: fresh);
    } on AccountFailure catch (e) {
      throw e.kind == AccountFailureKind.network ? const CloudFailure.offline() : const CloudFailure.signedOut();
    }
  });
}
