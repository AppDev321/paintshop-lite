import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config/supabase_provider.dart';

final adminAuthRepositoryProvider = Provider<AdminAuthRepository>(
  (ref) => AdminAuthRepository(ref.watch(supabaseProvider)),
);

class AdminAuthRepository {
  AdminAuthRepository(this.client);
  final SupabaseClient client;

  Stream<AuthState> get changes => client.auth.onAuthStateChange;
  Future<void> signIn(String email, String password) async {
    await client.auth.signInWithPassword(
      email: email.trim(),
      password: password,
    );
  }

  Future<void> signOut() => client.auth.signOut();
  Future<Map<String, dynamic>> access() async {
    if (client.auth.currentSession == null) return {'status': 'signed_out'};
    final result = await client.rpc('admin_access');
    return Map<String, dynamic>.from(result as Map);
  }

  Future<List<Factor>> factors() async {
    final result = await client.auth.mfa.listFactors();
    return result.totp;
  }

  Future<AuthMFAEnrollResponse> enroll() =>
      client.auth.mfa.enroll(factorType: FactorType.totp);
  Future<void> verify(String factor, String code) async {
    await client.auth.mfa.challengeAndVerify(
      factorId: factor,
      code: code.trim(),
    );
  }
}
