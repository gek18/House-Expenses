import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/action_controller.dart';
import '../../../core/currency.dart';
import '../domain/invite_code.dart';
import '../domain/house.dart';
import '../domain/house_repository.dart';

/// Overridden in `main` with the real repository, and in tests with a fake.
final houseRepositoryProvider = Provider<HouseRepository>(
  (ref) =>
      throw UnimplementedError('houseRepositoryProvider is not overridden'),
);

/// The id of the house a user belongs to, by user id.
final houseIdProvider = StreamProvider.autoDispose.family<String?, String>(
  (ref, userId) => ref.watch(houseRepositoryProvider).watchHouseId(userId),
);

/// A house by its id.
final houseProvider = StreamProvider.autoDispose.family<House, String>(
  (ref, houseId) => ref.watch(houseRepositoryProvider).watchHouse(houseId),
);

final houseViewModelProvider =
    NotifierProvider.autoDispose<HouseViewModel, AsyncValue<void>>(
      HouseViewModel.new,
    );

class HouseViewModel extends ActionController {
  HouseRepository get _houses => ref.read(houseRepositoryProvider);

  Future<bool> create({
    required String userId,
    required String memberName,
    required String houseName,
    required Currency currency,
  }) => perform(
    () => _houses.createHouse(
      userId: userId,
      memberName: memberName.trim(),
      houseName: houseName.trim(),
      currency: currency,
    ),
  );

  Future<bool> join({
    required String userId,
    required String memberName,
    required String code,
  }) => perform(() async {
    final parsed = parseInviteCode(code);
    if (parsed == null) throw HouseFailure.invalidCode;
    await _houses.joinHouse(
      userId: userId,
      memberName: memberName.trim(),
      code: parsed,
    );
  });

  Future<bool> leave(String userId, String houseId) =>
      perform(() => _houses.leaveHouse(userId, expectedHouseId: houseId));

  Future<bool> removeMember(String houseId, String memberId) =>
      perform(() => _houses.removeMember(houseId, memberId));
}
