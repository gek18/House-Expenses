import '../../../core/currency.dart';
import 'house.dart';

/// Why a [HouseRepository] call failed. Every method throws only this.
enum HouseFailure implements Exception {
  invalidCode,
  alreadyMember,
  accessDenied,
  memberMissing,
  pendingExpenses,
  network,
  unknown,
}

/// A user belongs to one house at a time.
abstract interface class HouseRepository {
  /// The id of the user's house, or null before they create or join one.
  Stream<String?> watchHouseId(String userId);

  /// Readable by the house's members only.
  Stream<House> watchHouse(String houseId);

  Future<void> createHouse({
    required String userId,
    required String memberName,
    required String houseName,
    required Currency currency,
  });

  Future<void> joinHouse({
    required String userId,
    required String memberName,
    required String code,
  });

  /// Only leave the displayed house. Account deletion omits the expected ID
  /// to remove the current membership, if any.
  Future<void> leaveHouse(String userId, {String? expectedHouseId});

  Future<void> removeMember(String houseId, String memberId);
}
