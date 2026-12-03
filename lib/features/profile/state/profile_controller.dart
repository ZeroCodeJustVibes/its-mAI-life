// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter/foundation.dart';
import 'package:its_mai_life/core/database/local_store.dart';
import 'package:its_mai_life/features/profile/data/user_profile.dart';

class ProfileController extends ChangeNotifier {
  ProfileController() {
    reload();
  }

  static const storeKey = 'lifeProfile';

  UserProfile _profile = const UserProfile();
  UserProfile get profile => _profile;

  void reload() {
    final map = LocalStore.settingMap(storeKey);
    _profile = map.isEmpty ? const UserProfile() : UserProfile.fromMap(map);
    notifyListeners();
  }

  Future<void> update(UserProfile profile) async {
    _profile = profile;
    notifyListeners();
    await LocalStore.writeSetting(storeKey, profile.toMap());
  }

  /// The profile as stored, for code without a BuildContext (notifications,
  /// background work).
  static UserProfile read() {
    final map = LocalStore.settingMap(storeKey);
    return map.isEmpty ? const UserProfile() : UserProfile.fromMap(map);
  }
}
