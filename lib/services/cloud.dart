import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../data/sync_engine.dart';

/// Firestore as the sync engine's cloud: users/{uid}/{table}/{doc id}.
class FirestoreRemote implements Remote {
  FirestoreRemote(this.uid, [FirebaseFirestore? firestore])
      : _fs = firestore ?? FirebaseFirestore.instance;

  final String uid;
  final FirebaseFirestore _fs;

  CollectionReference<Map<String, dynamic>> _col(String table) =>
      _fs.collection('users').doc(uid).collection(table);

  @override
  Future<void> put(String table, Map<String, Map<String, Object?>> docs) async {
    final entries = docs.entries.toList();
    // Firestore takes at most 500 writes per batch.
    for (var i = 0; i < entries.length; i += 400) {
      final batch = _fs.batch();
      for (final e in entries.skip(i).take(400)) {
        batch.set(_col(table).doc(e.key), e.value);
      }
      await batch.commit();
    }
  }

  @override
  Stream<List<RemoteDoc>> watch(String table) => _col(table).snapshots().map((s) => [
        for (final c in s.docChanges)
          // Our own uploads echo back first as pending writes: skip those.
          if (c.type != DocumentChangeType.removed && !c.doc.metadata.hasPendingWrites)
            RemoteDoc(c.doc.id, c.doc.data() ?? const {}),
      ]);
}

/// Signing in with Google, and syncing while signed in.
class Cloud extends ChangeNotifier {
  Cloud(this.sync, {FirebaseAuth? auth}) : _auth = auth ?? FirebaseAuth.instance {
    sync.addListener(notifyListeners);
    _authSub = _auth.authStateChanges().listen(_userChanged);
  }

  final SyncEngine sync;
  final FirebaseAuth _auth;
  late final StreamSubscription<User?> _authSub;
  bool _googleReady = false;
  bool _busy = false;

  User? get user => _auth.currentUser;

  /// Signing in or out right now.
  bool get busy => _busy;

  Future<void> _userChanged(User? user) async {
    if (user == null) {
      await sync.stop();
    } else if (!sync.running) {
      await sync.start(FirestoreRemote(user.uid), user.uid);
    }
    notifyListeners();
  }

  /// Shows Google's account picker. Returns an error to show, or null if
  /// signed in (or cancelled).
  Future<String?> signIn() async {
    _busy = true;
    notifyListeners();
    try {
      final google = GoogleSignIn.instance;
      if (!_googleReady) {
        await google.initialize();
        _googleReady = true;
      }
      final account = await google.authenticate();
      final idToken = account.authentication.idToken;
      if (idToken == null) return 'Google didn\'t return a sign-in token. Try again.';
      await _auth.signInWithCredential(GoogleAuthProvider.credential(idToken: idToken));
      return null;
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) return null;
      return 'Couldn\'t sign in with Google (${e.code.name}${e.description == null ? '' : ': ${e.description}'})';
    } on FirebaseAuthException catch (e) {
      return 'Couldn\'t sign in (${e.code})';
    } catch (e) {
      return 'Couldn\'t sign in: $e';
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  /// Stops syncing. Tasks stay on this phone.
  Future<void> signOut() async {
    _busy = true;
    notifyListeners();
    try {
      await sync.stop();
      await _auth.signOut();
      try {
        await GoogleSignIn.instance.signOut();
      } catch (_) {
        // Not initialized this session; nothing to sign out of.
      }
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _authSub.cancel();
    sync.removeListener(notifyListeners);
    super.dispose();
  }
}
