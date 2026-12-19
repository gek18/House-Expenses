import 'dart:developer';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../../../core/currency.dart';
import '../domain/house.dart';
import '../domain/house_repository.dart';
import '../domain/invite_code.dart';

/// Every write is a transaction, so it fails when offline instead of waiting.
/// `firestore.rules` checks each one again on the server.
class FirestoreHouseRepository implements HouseRepository {
  FirestoreHouseRepository(this._db);

  final FirebaseFirestore _db;

  DocumentReference<Map<String, dynamic>> _user(String id) =>
      _db.doc('users/$id');
  DocumentReference<Map<String, dynamic>> _house(String id) =>
      _db.doc('houses/$id');
  DocumentReference<Map<String, dynamic>> _invite(String code) =>
      _db.doc('invites/$code');
  CollectionReference<Map<String, dynamic>> _members(String houseId) =>
      _house(houseId).collection('members');

  @override
  Stream<String?> watchHouseId(String userId) =>
      _user(userId)
          .snapshots()
          .map((user) => user.data()?['houseId'] as String?);

  @override
  Stream<House> watchHouse(String houseId) async* {
    final house = (await _house(houseId).get()).data()!;
    yield* _members(houseId).snapshots().map(
      (members) => House(
        id: houseId,
        name: house['name'] as String,
        currency: Currency.fromCode(house['currency'] as String?),
        inviteCode: house['inviteCode'] as String,
        members: [
          for (final member in members.docs)
            (id: member.id, name: member['name'] as String),
        ],
      ),
    );
  }

  @override
  Future<void> createHouse({
    required String userId,
    required String memberName,
    required String houseName,
    required Currency currency,
  }) => _guard(() {
    final house = _db.collection('houses').doc();
    final code = newInviteCode();
    return _db.runTransaction((tx) async {
      await _requireNoHouse(tx, userId);
      tx.set(house, {
        'name': houseName,
        'inviteCode': code,
        'currency': currency.code,
      });
      tx.set(_invite(code), {'houseId': house.id});
      _addMember(tx, house.id, userId, memberName, code);
    });
  });

  @override
  Future<void> joinHouse({
    required String userId,
    required String memberName,
    required String code,
  }) => _guard(
    () => _db.runTransaction((tx) async {
      await _requireNoHouse(tx, userId);
      final invite = (await tx.get(_invite(code))).data();
      if (invite == null) throw HouseFailure.invalidCode;
      _addMember(tx, invite['houseId'] as String, userId, memberName, code);
    }),
  );

  // Reading inside the transaction makes concurrent joins retry on conflict.
  Future<void> _requireNoHouse(Transaction tx, String userId) async {
    if ((await tx.get(_user(userId))).exists) throw HouseFailure.alreadyMember;
  }

  void _addMember(
    Transaction tx,
    String houseId,
    String userId,
    String name,
    String code,
  ) {
    // The rules accept a member only with the house's own code.
    tx.set(_members(houseId).doc(userId), {'name': name, 'inviteCode': code});
    tx.set(_user(userId), {'houseId': houseId});
  }

  // shortcut: a house stays stored after its last member leaves, clean up with
  // a Cloud Function if empty houses ever add up.
  @override
  Future<void> leaveHouse(String userId, {String? expectedHouseId}) => _guard(
    () => _db.runTransaction((tx) async {
      final user = (await tx.get(_user(userId))).data();
      if (user == null) return;
      final current = user['houseId'] as String;
      if (expectedHouseId != null && current != expectedHouseId) return;
      tx.update(_house(current), {
        'expenseMembers': FieldValue.arrayRemove([userId]),
      });
      tx.delete(_members(current).doc(userId));
      tx.delete(_user(userId));
    }),
  );

  static Future<void> _guard(Future<void> Function() action) async {
    try {
      await action();
    } on HouseFailure {
      rethrow;
    } catch (e, stack) {
      log('house', error: e, stackTrace: stack);
      throw e is FirebaseException &&
              const {'unavailable', 'deadline-exceeded'}.contains(e.code)
          ? HouseFailure.network
          : HouseFailure.unknown;
    }
  }
}
