import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/network/truenas_tls_factory.dart';
import '../../../core/services/wake_on_lan_service.dart';
import '../../../core/theme/app_colors.dart';
import '../models/server_profile.dart';
import '../providers/auth_provider.dart';

class OnboardingScreen extends ConsumerStatefulWidget {
  final VoidCallback? onCompleted;
  final ServerProfile? initialProfile;

  const OnboardingScreen({
    super.key,
    this.onCompleted,
    this.initialProfile,
  });

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  final _formKey = GlobalKey<FormState>();

  late final TextEditingController _nameController;
  late final TextEditingController _primaryHostController;
  late final TextEditingController _secondaryHostController;
  late final TextEditingController _apiKeyController;
  late final TextEditingController _usernameController;
  late final TextEditingController _passwordController;
  late final TextEditingController _wolMacController;
  late final TextEditingController _wolBroadcastController;
  late final TextEditingController _wolPortController;

  AuthType _authType = AuthType.apiKey;
  bool _allowSelfSigned = true;
  bool _obscureApiKey = true;
  bool _obscurePassword = true;
  bool _isTesting = false;
  bool _isSaving = false;
  ConnectionTestResult? _testResult;
  String? _pendingPinnedCertSha256;
  late String _lastPrimaryHost;

  @override
  void initState() {
    super.initState();
    final p = widget.initialProfile;
    _nameController = TextEditingController(text: p?.name ?? 'Home TrueNAS');
    _primaryHostController =
        TextEditingController(text: p?.primaryHost ?? 'https://192.168.1.11');
    _lastPrimaryHost = _primaryHostController.text.trim();
    _secondaryHostController =
        TextEditingController(text: p?.secondaryHost ?? '');
    _authType = p?.authType ?? AuthType.apiKey;
    _apiKeyController = TextEditingController(text: p?.apiKey ?? '');
    _usernameController = TextEditingController(text: p?.username ?? '');
    _passwordController = TextEditingController(text: p?.password ?? '');
    _wolMacController = TextEditingController(text: p?.wolMacAddress ?? '');
    _wolBroadcastController =
        TextEditingController(text: p?.wolBroadcastAddress ?? '');
    _wolPortController =
        TextEditingController(text: (p?.wolPort ?? 9).toString());
    _allowSelfSigned = p?.allowSelfSigned ?? true;
    _pendingPinnedCertSha256 = p?.pinnedCertSha256;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _primaryHostController.dispose();
    _secondaryHostController.dispose();
    _apiKeyController.dispose();
    _usernameController.dispose();
    _passwordController.dispose();
    _wolMacController.dispose();
    _wolBroadcastController.dispose();
    _wolPortController.dispose();
    super.dispose();
  }

  String? _validateHostUrl(String? raw, {required bool requiredField}) {
    final trimmed = raw?.trim() ?? '';
    if (trimmed.isEmpty) {
      return requiredField ? 'Primary Host URL is required' : null;
    }
    if (ServerProfile.isInsecureHttp(trimmed)) {
      return 'Insecure http:// and ws:// URLs are blocked. Use https:// (TrueNAS revokes API keys sent over plain HTTP).';
    }
    if (!trimmed.contains('.') && !trimmed.contains(':')) {
      return 'Enter a valid IP address or hostname';
    }
    final normalized = ServerProfile.enforceHttps(trimmed);
    final uri = Uri.tryParse(normalized);
    if (uri == null || uri.host.isEmpty) {
      return 'Enter a valid HTTPS host URL';
    }
    return null;
  }

  ServerProfile _buildProfile({String? overridePinnedCert}) {
    final rawMac = _wolMacController.text.trim();
    final normalizedMac =
        rawMac.isNotEmpty ? WakeOnLanService.normalizeMac(rawMac) : null;
    final rawBroadcast = _wolBroadcastController.text.trim();
    final parsedPort = int.tryParse(_wolPortController.text.trim());
    final rawSecondary = _secondaryHostController.text.trim();
    final effectivePin = _allowSelfSigned
        ? (overridePinnedCert ??
            _pendingPinnedCertSha256 ??
            _testResult?.observedCertSha256)
        : null;

    return ServerProfile(
      id: widget.initialProfile?.id ??
          'server_${DateTime.now().millisecondsSinceEpoch}',
      name: _nameController.text.trim().isNotEmpty
          ? _nameController.text.trim()
          : 'TrueNAS SCALE',
      primaryHost: _primaryHostController.text.trim(),
      secondaryHost: rawSecondary.isNotEmpty ? rawSecondary : null,
      useSecondaryAsFallback:
          widget.initialProfile?.useSecondaryAsFallback ?? true,
      authType: _authType,
      apiKey:
          _authType == AuthType.apiKey ? _apiKeyController.text.trim() : null,
      username: _usernameController.text.trim().isNotEmpty
          ? _usernameController.text.trim()
          : null,
      password: _passwordController.text.isNotEmpty
          ? _passwordController.text
          : null,
      allowSelfSigned: _allowSelfSigned,
      pinnedCertSha256:
          (effectivePin != null && effectivePin.trim().isNotEmpty)
              ? TruenasTlsFactory.normalizeFingerprint(effectivePin)
              : null,
      activeRoute: widget.initialProfile?.activeRoute ?? ActiveRoute.lan,
      wolMacAddress: normalizedMac ?? (rawMac.isNotEmpty ? rawMac : null),
      wolBroadcastAddress: rawBroadcast.isNotEmpty ? rawBroadcast : null,
      wolPort: (parsedPort != null && parsedPort >= 1 && parsedPort <= 65535)
          ? parsedPort
          : 9,
    );
  }

  Future<void> _testConnection({String? overridePinnedCert}) async {
    if (!_formKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _isTesting = true;
      _testResult = null;
    });

    final profile = _buildProfile(overridePinnedCert: overridePinnedCert);
    final result =
        await ref.read(authStateProvider.notifier).testConnection(profile);
    if (!mounted) return;

    setState(() {
      _isTesting = false;
      _testResult = result;
      if (result.ok &&
          _allowSelfSigned &&
          result.observedCertSha256 != null &&
          result.observedCertSha256!.isNotEmpty) {
        _pendingPinnedCertSha256 =
            TruenasTlsFactory.normalizeFingerprint(result.observedCertSha256!);
      }
    });
  }

  Future<void> _trustNewFingerprint(String observedSha256) async {
    final normalized = TruenasTlsFactory.normalizeFingerprint(observedSha256);
    setState(() {
      _pendingPinnedCertSha256 = normalized;
    });
    await _testConnection(overridePinnedCert: normalized);
  }

  Future<void> _saveAndConnect() async {
    if (!_formKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() => _isSaving = true);

    try {
      final profile = _buildProfile();
      await ref.read(authStateProvider.notifier).saveProfile(profile);
      if (!mounted) return;

      if (widget.onCompleted != null) {
        widget.onCompleted!();
      } else {
        Navigator.of(context).maybePop();
      }
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  String? get _displayedFingerprint {
    if (!_allowSelfSigned) return null;
    final raw =
        _testResult?.observedCertSha256 ?? _pendingPinnedCertSha256;
    if (raw == null || raw.trim().isEmpty) return null;
    return TruenasTlsFactory.formatFingerprint(raw);
  }

  @override
  Widget build(BuildContext context) {
    final isEditing = widget.initialProfile != null;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final displayedFingerprint = _displayedFingerprint;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          isEditing ? 'Edit Server Configuration' : 'Setup TrueNAS Server',
        ),
        leading: isEditing ? const BackButton() : null,
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(20, 20, 20, 24 + bottomInset),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!isEditing) ...[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          color: colorScheme.primaryContainer
                              .withValues(alpha: 0.7),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Icon(
                          Icons.dns_rounded,
                          size: 26,
                          color: colorScheme.primary,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Welcome to NAS Dash',
                              style: theme.textTheme.titleLarge?.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Configure your TrueNAS SCALE instance over encrypted WSS/HTTPS',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                ],

                // 1. Host Info Section
                Text(
                  'Server Connection',
                  style: theme.textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _nameController,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'Server Name',
                    hintText: 'e.g. Home TrueNAS',
                    prefixIcon: Icon(Icons.label_outline),
                  ),
                  validator: (v) => v == null || v.trim().isEmpty
                      ? 'Server name is required'
                      : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _primaryHostController,
                  keyboardType: TextInputType.url,
                  textInputAction: TextInputAction.next,
                  autocorrect: false,
                  enableSuggestions: false,
                  onChanged: (val) {
                    final trimmed = val.trim();
                    if (trimmed != _lastPrimaryHost) {
                      _lastPrimaryHost = trimmed;
                      if (_pendingPinnedCertSha256 != null ||
                          _testResult != null) {
                        setState(() {
                          _pendingPinnedCertSha256 = null;
                          _testResult = null;
                        });
                      }
                    }
                  },
                  decoration: const InputDecoration(
                    labelText: 'Primary Host URL (LAN)',
                    hintText: 'https://192.168.1.11',
                    prefixIcon: Icon(Icons.lan_outlined),
                  ),
                  validator: (v) => _validateHostUrl(v, requiredField: true),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _secondaryHostController,
                  keyboardType: TextInputType.url,
                  textInputAction: TextInputAction.next,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: const InputDecoration(
                    labelText: 'Secondary Host / VPN (Optional)',
                    hintText: 'e.g. https://100.102.141.91',
                    prefixIcon: Icon(Icons.vpn_lock_outlined),
                  ),
                  validator: (v) => _validateHostUrl(v, requiredField: false),
                ),
                const SizedBox(height: 12),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _allowSelfSigned,
                  onChanged: (val) => setState(() {
                    _allowSelfSigned = val;
                  }),
                  title: const Text(
                    'Allow Self-Signed TLS Certificates',
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    'Pins observed SHA-256 fingerprint on first trust (TOFU)',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                if (displayedFingerprint != null) ...[
                  const SizedBox(height: 4),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: colorScheme.surfaceContainerHighest
                          .withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color:
                            colorScheme.outlineVariant.withValues(alpha: 0.45),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.verified_user_outlined,
                              size: 16,
                              color: colorScheme.onSurfaceVariant,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                _pendingPinnedCertSha256 != null
                                    ? 'Pinned TLS SHA-256 Fingerprint'
                                    : 'Observed TLS SHA-256 Fingerprint',
                                style: theme.textTheme.labelMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                            if (_pendingPinnedCertSha256 != null)
                              TextButton(
                                style: TextButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                  ),
                                ),
                                onPressed: () => setState(() {
                                  _pendingPinnedCertSha256 = null;
                                }),
                                child: const Text('Clear Pin'),
                              ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        SelectableText(
                          displayedFingerprint,
                          style: TextStyle(
                            fontSize: 11,
                            height: 1.35,
                            fontFeatures: const [FontFeature.tabularFigures()],
                            color: colorScheme.onSurface,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 20),

                // 2. Authentication Section
                Text(
                  'Authentication',
                  style: theme.textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ChoiceChip(
                      label: const Text('API Key (Recommended)'),
                      selected: _authType == AuthType.apiKey,
                      onSelected: (sel) {
                        if (sel) setState(() => _authType = AuthType.apiKey);
                      },
                    ),
                    ChoiceChip(
                      label: const Text('Username & Password'),
                      selected: _authType == AuthType.credentials,
                      onSelected: (sel) {
                        if (sel) {
                          setState(() => _authType = AuthType.credentials);
                        }
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (_authType == AuthType.apiKey) ...[
                  TextFormField(
                    controller: _apiKeyController,
                    obscureText: _obscureApiKey,
                    textInputAction: TextInputAction.done,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: InputDecoration(
                      labelText: 'TrueNAS API Key',
                      hintText: 'Generate from TrueNAS WebUI > User > API Keys',
                      prefixIcon: const Icon(Icons.key_outlined),
                      suffixIcon: IconButton(
                        tooltip:
                            _obscureApiKey ? 'Show API Key' : 'Hide API Key',
                        icon: Icon(
                          _obscureApiKey
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                        ),
                        onPressed: () =>
                            setState(() => _obscureApiKey = !_obscureApiKey),
                      ),
                    ),
                    validator: (v) {
                      if (_authType == AuthType.apiKey &&
                          (v == null || v.trim().isEmpty)) {
                        return 'API Key is required';
                      }
                      return null;
                    },
                  ),
                ] else ...[
                  TextFormField(
                    controller: _usernameController,
                    textInputAction: TextInputAction.next,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: const InputDecoration(
                      labelText: 'TrueNAS Username',
                      prefixIcon: Icon(Icons.person_outline),
                    ),
                    validator: (v) => _authType == AuthType.credentials &&
                            (v == null || v.trim().isEmpty)
                        ? 'Username is required'
                        : null,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _passwordController,
                    obscureText: _obscurePassword,
                    textInputAction: TextInputAction.done,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: InputDecoration(
                      labelText: 'TrueNAS Password',
                      prefixIcon: const Icon(Icons.password_outlined),
                      suffixIcon: IconButton(
                        tooltip: _obscurePassword
                            ? 'Show password'
                            : 'Hide password',
                        icon: Icon(
                          _obscurePassword
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                        ),
                        onPressed: () => setState(
                          () => _obscurePassword = !_obscurePassword,
                        ),
                      ),
                    ),
                    validator: (v) => _authType == AuthType.credentials &&
                            (v == null || v.isEmpty)
                        ? 'Password is required'
                        : null,
                  ),
                ],
                const SizedBox(height: 20),

                // 2.5 Wake-on-LAN (Optional)
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  childrenPadding: const EdgeInsets.only(top: 8, bottom: 12),
                  initiallyExpanded: widget.initialProfile?.hasWolMac == true,
                  leading: Icon(
                    Icons.power_settings_new_rounded,
                    size: 20,
                    color: colorScheme.onSurfaceVariant,
                  ),
                  title: const Text(
                    'Wake-on-LAN (Optional)',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
                  ),
                  subtitle: Text(
                    'Auto-detected from TrueNAS while online, or enter manually',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                  children: [
                    TextFormField(
                      controller: _wolMacController,
                      textCapitalization: TextCapitalization.characters,
                      textInputAction: TextInputAction.next,
                      autocorrect: false,
                      enableSuggestions: false,
                      decoration: const InputDecoration(
                        labelText: 'Server NIC MAC Address',
                        hintText: 'AA:BB:CC:DD:EE:FF',
                        prefixIcon: Icon(Icons.settings_ethernet_rounded),
                      ),
                      validator: (v) {
                        if (v == null || v.trim().isEmpty) return null;
                        if (WakeOnLanService.normalizeMac(v) == null) {
                          return 'Enter a valid MAC (e.g. AA:BB:CC:DD:EE:FF)';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          flex: 2,
                          child: TextFormField(
                            controller: _wolBroadcastController,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            textInputAction: TextInputAction.next,
                            autocorrect: false,
                            decoration: const InputDecoration(
                              labelText: 'Broadcast IP (Optional)',
                              hintText: 'e.g. 192.168.1.255',
                              prefixIcon: Icon(Icons.wifi_tethering_rounded),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextFormField(
                            controller: _wolPortController,
                            keyboardType: TextInputType.number,
                            textInputAction: TextInputAction.done,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                            ],
                            decoration: const InputDecoration(
                              labelText: 'UDP Port',
                              hintText: '9',
                            ),
                            validator: (v) {
                              if (v == null || v.trim().isEmpty) return null;
                              final port = int.tryParse(v.trim());
                              if (port == null || port < 1 || port > 65535) {
                                return '1-65535';
                              }
                              return null;
                            },
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // 3. Diagnostic Test Result Banner
                if (_testResult != null)
                  _ConnectionTestBanner(
                    result: _testResult!,
                    isTesting: _isTesting,
                    onTrustNewFingerprint:
                        _testResult!.errorCode ==
                                    ConnectionTestErrorCode.certMismatch &&
                                _testResult!.observedCertSha256 != null
                            ? () => _trustNewFingerprint(
                                  _testResult!.observedCertSha256!,
                                )
                            : null,
                  ),

                // 4. Actions: Test & Connect
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed:
                            (_isTesting || _isSaving) ? null : _testConnection,
                        icon: _isTesting
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.network_check),
                        label: const Text('Test Connection'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed:
                            (_isTesting || _isSaving) ? null : _saveAndConnect,
                        icon: _isSaving
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.check),
                        label: Text(
                          isEditing ? 'Save Changes' : 'Connect & Save',
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ConnectionTestBanner extends StatelessWidget {
  final ConnectionTestResult result;
  final bool isTesting;
  final VoidCallback? onTrustNewFingerprint;

  const _ConnectionTestBanner({
    required this.result,
    required this.isTesting,
    this.onTrustNewFingerprint,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    final (
      IconData icon,
      Color accent,
      String heading,
      String defaultBody,
    ) = switch (result.errorCode) {
      ConnectionTestErrorCode.none => (
          Icons.check_circle_rounded,
          AppColors.healthy,
          'Connected to TrueNAS SCALE',
          _buildSuccessDetail(result),
        ),
      ConnectionTestErrorCode.insecureUrl => (
          Icons.gpp_bad_rounded,
          AppColors.critical,
          'Insecure URL Rejected',
          'Plain http:// and ws:// URLs are blocked to protect your API key.',
        ),
      ConnectionTestErrorCode.certMismatch => (
          Icons.security_update_warning_rounded,
          AppColors.warning,
          'TLS Certificate Changed',
          'The server certificate does not match the pinned fingerprint. Only trust this change if you regenerated or renewed your TrueNAS certificate.',
        ),
      ConnectionTestErrorCode.tlsHandshake => (
          Icons.lock_outline_rounded,
          AppColors.warning,
          'TLS Handshake Failed',
          'Verify your HTTPS port and enable "Allow Self-Signed TLS Certificates" for home-lab certificates.',
        ),
      ConnectionTestErrorCode.authFailed => (
          Icons.key_off_rounded,
          AppColors.critical,
          'Authentication Failed',
          'Check your TrueNAS API Key or username/password and ensure the key has not been revoked.',
        ),
      ConnectionTestErrorCode.timeout => (
          Icons.timer_off_outlined,
          AppColors.warning,
          'Connection Timed Out',
          'TrueNAS did not respond in time. Confirm the server is powered on and reachable on this network.',
        ),
      ConnectionTestErrorCode.networkUnreachable => (
          Icons.wifi_off_rounded,
          AppColors.critical,
          'Host Unreachable',
          'Could not reach the server address. Check LAN/VPN connectivity and firewall rules.',
        ),
      ConnectionTestErrorCode.rpcError => (
          Icons.sync_problem_rounded,
          AppColors.critical,
          'TrueNAS RPC Error',
          'The server returned an unexpected middleware error.',
        ),
      ConnectionTestErrorCode.unknown => (
          Icons.error_outline_rounded,
          AppColors.critical,
          'Connection Failed',
          'Could not establish a secure connection to TrueNAS.',
        ),
    };

    final bodyText =
        (result.message != null && result.message!.trim().isNotEmpty && !result.ok)
            ? result.message!.trim()
            : defaultBody;

    return Semantics(
      liveRegion: true,
      child: Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 16),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: accent.withValues(alpha: 0.13),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: accent.withValues(alpha: 0.6)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, color: accent, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        heading,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: accent,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        bodyText,
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.35,
                          color: colorScheme.onSurface,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (result.errorCode == ConnectionTestErrorCode.certMismatch) ...[
              const SizedBox(height: 10),
              if (result.expectedCertSha256 != null) ...[
                Text(
                  'Expected: ${TruenasTlsFactory.formatFingerprint(result.expectedCertSha256!)}',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontFeatures: const [FontFeature.tabularFigures()],
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 4),
              ],
              if (result.observedCertSha256 != null) ...[
                Text(
                  'Observed: ${TruenasTlsFactory.formatFingerprint(result.observedCertSha256!)}',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontFeatures: const [FontFeature.tabularFigures()],
                    color: colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: 10),
              ],
              if (onTrustNewFingerprint != null)
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton.tonalIcon(
                    onPressed: isTesting ? null : onTrustNewFingerprint,
                    icon: const Icon(Icons.verified_user_rounded, size: 17),
                    label: const Text('Trust New Fingerprint'),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  static String _buildSuccessDetail(ConnectionTestResult result) {
    final parts = <String>[];
    if (result.hostname != null && result.hostname!.trim().isNotEmpty) {
      parts.add(result.hostname!.trim());
    }
    if (result.serverVersion != null &&
        result.serverVersion!.trim().isNotEmpty) {
      parts.add(result.serverVersion!.trim());
    }
    if (parts.isEmpty) {
      return 'Encrypted WSS connection and authentication verified.';
    }
    return 'Verified ${parts.join(' • ')} over encrypted WSS.';
  }
}
