import 'package:flutter/material.dart';

import '../../core/services/access/app_access_token_store.dart';
import '../../core/services/access/cloud_access_service.dart';
import '../../core/services/backup/cloud_config_service.dart';
import '../../icons/lucide_adapter.dart';
import '../../l10n/app_localizations.dart';
import '../../shared/widgets/ios_form_text_field.dart';

class AppAccessGate extends StatefulWidget {
  const AppAccessGate({super.key, required this.child});

  final Widget child;

  @override
  State<AppAccessGate> createState() => _AppAccessGateState();
}

class _AppAccessGateState extends State<AppAccessGate> {
  final _controller = TextEditingController();
  bool _checking = true;
  bool _verifying = false;
  bool _authorized = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _bootstrap() async {
    final token = await const AppAccessTokenStore().read();
    if (!mounted) return;
    if (token == null) {
      setState(() => _checking = false);
      return;
    }
    await _verify(token, persist: true);
  }

  Future<void> _submit() async {
    final token = _controller.text.trim();
    if (token.isEmpty) {
      setState(() => _error = AppLocalizations.of(context)!.appAccessRequired);
      return;
    }
    await _verify(token, persist: true);
  }

  Future<void> _verify(String token, {required bool persist}) async {
    if (!mounted) return;
    setState(() {
      _verifying = true;
      _checking = false;
      _error = null;
    });
    try {
      final valid = await CloudAccessService().verify(token);
      if (!mounted) return;
      if (valid) {
        if (persist) await const AppAccessTokenStore().save(token);
        if (!mounted) return;
        setState(() {
          _authorized = true;
          _verifying = false;
        });
        return;
      }
      await const AppAccessTokenStore().clear();
      if (!mounted) return;
      setState(() {
        _error = AppLocalizations.of(context)!.appAccessInvalid;
        _verifying = false;
        _controller.clear();
      });
    } on CloudConfigException catch (error) {
      if (!mounted) return;
      final l10n = AppLocalizations.of(context)!;
      setState(() {
        _error = error.code == 'network_error'
            ? l10n.appAccessNetworkError
            : l10n.appAccessInvalid;
        _verifying = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = AppLocalizations.of(context)!.appAccessNetworkError;
        _verifying = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_authorized) return widget.child;
    final l10n = AppLocalizations.of(context)!;
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Icon(Lucide.Shield, size: 44, color: cs.primary),
                  const SizedBox(height: 16),
                  Text(
                    l10n.appAccessTitle,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w600,
                      color: cs.onSurface,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    l10n.appAccessBody,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 14,
                      height: 1.45,
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 24),
                  if (_checking) ...[
                    const Center(child: CircularProgressIndicator()),
                    const SizedBox(height: 12),
                    Text(
                      l10n.appAccessChecking,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ] else ...[
                    IosFormTextField(
                      label: l10n.appAccessHint,
                      hintText: l10n.appAccessHint,
                      controller: _controller,
                      enabled: !_verifying,
                      autocorrect: false,
                      enableSuggestions: false,
                      onSubmitted: (_) {
                        if (!_verifying) _submit();
                      },
                    ),
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Text(
                          _error!,
                          style: TextStyle(fontSize: 13, color: cs.error),
                        ),
                      ),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: _verifying ? null : _submit,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Text(
                          _verifying
                              ? l10n.appAccessChecking
                              : l10n.appAccessVerify,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
