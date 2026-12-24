import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// Device integration runs use a separate local Auth instance, including
// reauthentication. Release builds never select a local endpoint.
const _testKey = String.fromEnvironment('LOCAL_SUPABASE_TEST_KEY');
const localIntegration = kDebugMode && _testKey != '';
const projectUrl = localIntegration
    ? 'http://127.0.0.1:54321'
    : 'https://seaolkjiomaehcptyauh.supabase.co';
const publishableKey = localIntegration
    ? _testKey
    : 'sb_publishable_1M5lBQ4bqBpuismSRxxV4A_0bD1byOJ';

// Recovery and account deletion must never replace the main persisted session.
SupabaseClient isolatedAuthClient() => SupabaseClient(
  projectUrl,
  publishableKey,
  authOptions: const AuthClientOptions(
    autoRefreshToken: false,
    authFlowType: AuthFlowType.implicit,
  ),
);

final supabaseClientProvider = FutureProvider<SupabaseClient>((ref) async {
  final instance = await Supabase.initialize(
    url: projectUrl,
    publishableKey: publishableKey,
    // Native provider tokens and emailed codes need no URL interception.
    authOptions: const FlutterAuthClientOptions(detectSessionInUri: false),
    debug: false,
  );
  return instance.client;
}, retry: (_, _) => null);
