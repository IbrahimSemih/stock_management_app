import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/auth_provider.dart';
import '../utils/constants.dart';
import '../utils/session.dart';

/// Oturum kullanıcı istemeden kapanırsa giriş ekranına döner.
class SessionGuard extends StatefulWidget {
  final GlobalKey<NavigatorState> navigator;
  final Widget child;
  const SessionGuard({super.key, required this.navigator, required this.child});

  @override
  State<SessionGuard> createState() => _SessionGuardState();
}

class _SessionGuardState extends State<SessionGuard> {
  late final AuthProvider _auth = context.read<AuthProvider>();

  @override
  void initState() {
    super.initState();
    _auth.addListener(_check);
  }

  @override
  void dispose() {
    _auth.removeListener(_check);
    super.dispose();
  }

  void _check() {
    if (!mounted || !_auth.takeSessionLost()) return;
    clearAllData(context);
    widget.navigator.currentState?.pushNamedAndRemoveUntil(
      AppConstants.routeLogin,
      (_) => false,
      arguments: {'sessionEnded': true},
    );
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
