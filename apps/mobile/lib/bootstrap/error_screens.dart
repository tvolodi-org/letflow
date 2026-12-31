/// The four dedicated bootstrap-failure screens (REQ-421 design §6). Each
/// is reachable only via a `BootstrapFailureReason` dispatch — never a
/// generic error widget substituting for one of these four. Each carries a
/// fixed `Key` so tests can assert on presence without depending on text.
///
/// All four show through the app's ONE error view (T-5456): the text
/// centred, 16 px at the sides, "Try again" as an outlined button.
library;

import 'package:flutter/material.dart';

import '../i18n/i18n.dart';
import '../shared/error_view.dart';

const Key tenantNotFoundScreenKey = Key('tenant-not-found-screen');
const Key networkUnavailableScreenKey = Key('network-unavailable-screen');
const Key oidcFailureScreenKey = Key('oidc-failure-screen');
const Key secureStorageUnavailableScreenKey = Key(
  'secure-storage-unavailable-screen',
);

class TenantNotFoundScreen extends StatelessWidget {
  const TenantNotFoundScreen({super.key, this.onBackToEntry});

  /// Returns the user to the slug-entry screen — a not-found result means
  /// the slug itself was wrong, so retrying the same slug is not offered.
  final VoidCallback? onBackToEntry;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: tenantNotFoundScreenKey,
      body: ErrorView(
        title: tr('bootstrap.error.tenantNotFound.title'),
        message: tr('bootstrap.error.tenantNotFound.body'),
        action: onBackToEntry == null
            ? null
            : TextButton(
                key: const Key('tenant-not-found-back'),
                onPressed: onBackToEntry,
                child: Text(tr('bootstrap.error.backToSignIn')),
              ),
      ),
    );
  }
}

class NetworkUnavailableScreen extends StatelessWidget {
  const NetworkUnavailableScreen({super.key, this.onRetry});

  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: networkUnavailableScreenKey,
      body: ErrorView(
        title: tr('bootstrap.error.networkUnavailable.title'),
        message: tr('bootstrap.error.networkUnavailable.body'),
        onRetry: onRetry,
      ),
    );
  }
}

class OidcFailureScreen extends StatelessWidget {
  const OidcFailureScreen({super.key, this.onRetry});

  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: oidcFailureScreenKey,
      body: ErrorView(
        title: tr('bootstrap.error.oidcFailure.title'),
        message: tr('bootstrap.error.oidcFailure.body'),
        onRetry: onRetry,
      ),
    );
  }
}

class SecureStorageUnavailableScreen extends StatelessWidget {
  const SecureStorageUnavailableScreen({super.key, this.onRetry});

  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: secureStorageUnavailableScreenKey,
      body: ErrorView(
        title: tr('bootstrap.error.secureStorageUnavailable.title'),
        message: tr('bootstrap.error.secureStorageUnavailable.body'),
        onRetry: onRetry,
      ),
    );
  }
}
