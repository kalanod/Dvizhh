import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_providers.dart';
import '../data/api_profile_repository.dart';
import '../domain/profile.dart';

final profileRepositoryProvider = Provider<ProfileRepository>((ref) {
  return ApiProfileRepository(ref.watch(apiClientProvider));
});

final profileProvider = FutureProvider.autoDispose.family((ref, String id) {
  return ref.watch(profileRepositoryProvider).get(id);
});
