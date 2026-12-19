import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/action_controller.dart';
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

final houseControllerProvider =
    NotifierProvider.autoDispose<HouseController, AsyncValue<void>>(
      HouseController.new,
    );

class HouseController extends ActionController {
  Future<bool> run(Future<void> Function(HouseRepository houses) action) =>
      perform(() => action(ref.read(houseRepositoryProvider)));
}
