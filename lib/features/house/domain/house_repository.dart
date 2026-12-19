import 'house.dart';

/// Why a [HouseRepository] call failed. Every method throws only this.
enum HouseFailure implements Exception { invalidCode, network, unknown }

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
  });

  Future<void> joinHouse({
    required String userId,
    required String memberName,
    required String code,
  });

  /// Removes everything stored about the user. Does nothing without a house.
  Future<void> leaveHouse(String userId);
}
