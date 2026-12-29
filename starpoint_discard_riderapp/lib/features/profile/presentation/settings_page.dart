import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../app/router.dart';
import '../../../core/core.dart';
import '../../shell/presentation/app_shell.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../payments/data/payment_repository.dart';
import '../../payments/domain/payment_models.dart';
import '../../support/data/support_repository.dart';

/// Profile and settings.
///
/// Follows the Figma "profile settings" and "settings" frames: the avatar and
/// name at the top, then grouped rows leading to wallets, legal copy, support
/// and sign out.
class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(currentProfileProvider);
    final wallets = ref.watch(walletsProvider);
    final settings = ref.watch(appSettingsProvider);
    final user = profile.valueOrNull;

    return Scaffold(
      backgroundColor: context.spd.background,
      appBar: AppBar(
        // No back button: this is a tab root, so there is nothing beneath it
        // to return to. go_router hides its automatic one for the same reason.
        automaticallyImplyLeading: false,
        title: const Text('Settings'),
      ),
      body: ListView(
        // The floating bar sits over this, so the last row needs to be able to
        // scroll clear of it. A fixed 40 left the sign out button cut in half
        // by the bar with no way to reach it.
        padding: const EdgeInsets.fromLTRB(
          SpdSpacing.s20,
          SpdSpacing.s8,
          SpdSpacing.s20,
          0,
        ).add(spdShellScrollPadding(context)),
        children: [
          _ProfileHeader(user: user),
          const SizedBox(height: SpdSpacing.s32),
          // First, above payout and help. An appearance control people cannot
          // find is a feature they do not have, and a rider reaching for it is
          // usually doing so because the screen is unreadable in the sun or too
          // bright at night, which is not a moment to go hunting.
          Text(
            'APPEARANCE',
            style: SpdText.labelMedium.copyWith(
              color: context.spd.textTertiary,
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(height: SpdSpacing.s8),
          const SpdAppearanceCard(title: 'Theme'),
          const SizedBox(height: SpdSpacing.s20),
          _Section(
            title: 'Payout',
            children: [
              _Row(
                icon: Symbols.account_balance_wallet,
                // A rider's wallet is where earnings are paid out to, rather
                // than where a booking is paid from.
                label: 'Payout wallet',
                trailing: Text(
                  '${(wallets.valueOrNull ?? const []).length}',
                  style: SpdText.bodyMedium.copyWith(
                    color: context.spd.textSecondary,
                  ),
                ),
                onTap: () => _manageWallets(context, ref),
              ),
            ],
          ),
          const SizedBox(height: SpdSpacing.s20),
          _Section(
            title: 'Help',
            children: [
              // Notifications lost its home screen icon when the dashboard
              // replaced it, and the Profile tab carries the unread badge, so
              // this is the way in.
              _Row(
                icon: Symbols.notifications,
                label: 'Notifications',
                onTap: () => context.push(Routes.notifications),
              ),
              _Row(
                icon: Symbols.flag,
                label: 'Report an Issue',
                onTap: () => context.push(Routes.reportIssue),
              ),
              _Row(
                icon: Symbols.recycling,
                label: 'Waste Types',
                onTap: () => context.push(Routes.wasteTypes),
              ),
              _Row(
                icon: Symbols.developer_guide,
                label: 'Rider Guide',
                onTap: () => context.push('${Routes.legal}?slug=rider_guide'),
              ),
              _Row(
                icon: Symbols.info,
                label: 'About Us',
                onTap: () => context.push('${Routes.legal}?slug=about_us'),
              ),
              _Row(
                icon: Symbols.call,
                label: 'Call support',
                // Only offered when a number is actually configured, rather
                // than opening a dialler with nothing in it.
                onTap: switch (settings.valueOrNull?['support_phone']) {
                  final String phone when phone.isNotEmpty => () => _call(
                    context,
                    phone,
                  ),
                  _ => null,
                },
              ),
            ],
          ),
          const SizedBox(height: SpdSpacing.s20),
          _Section(
            title: 'Legal',
            children: [
              _Row(
                icon: Symbols.gavel,
                label: 'Legal and Terms',
                onTap: () => context.push('${Routes.legal}?slug=terms'),
              ),
              _Row(
                icon: Symbols.shield,
                label: 'Security and Privacy Policy',
                onTap: () => context.push('${Routes.legal}?slug=privacy'),
              ),
            ],
          ),
          const SizedBox(height: SpdSpacing.s32),
          OutlinedButton.icon(
            onPressed: () =>
                ref.read(authControllerProvider.notifier).signOut(),
            icon: const Icon(Symbols.logout, size: 20),
            label: const Text('Sign out'),
            style: OutlinedButton.styleFrom(
              foregroundColor: context.spd.danger,
              side: BorderSide(color: context.spd.danger),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _call(BuildContext context, String phone) async {
    if (!await launchUrl(Uri(scheme: 'tel', path: phone))) {
      if (context.mounted) showSpdError(context, 'Could not open the dialler.');
    }
  }

  Future<void> _manageWallets(BuildContext context, WidgetRef ref) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: context.spd.surface,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => const _WalletSheet(),
    );
    ref.invalidate(walletsProvider);
  }
}

class _ProfileHeader extends StatelessWidget {
  const _ProfileHeader({this.user});
  final SpdUser? user;

  @override
  Widget build(BuildContext context) {
    final p = context.spd;
    final initial = (user?.fullName.trim().isNotEmpty ?? false)
        ? user!.fullName.trim()[0].toUpperCase()
        : '?';

    return Container(
      padding: const EdgeInsets.all(SpdSpacing.s20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(SpdRadius.r24),
        // A brand tinted wash so the person's own card leads the screen rather
        // than being the same flat grey as every row beneath it.
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            p.primary.withValues(alpha: 0.22),
            p.primaryMuted.withValues(alpha: 0.08),
          ],
        ),
        border: Border.all(color: p.primary.withValues(alpha: 0.20)),
      ),
      child: Row(
        children: [
          Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [p.primary, p.primary.withValues(alpha: 0.65)],
              ),
              boxShadow: [
                BoxShadow(
                  color: p.primary.withValues(alpha: 0.35),
                  blurRadius: 18,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Center(
              child: Text(
                initial,
                style: SpdText.titleMedium.copyWith(
                  fontSize: 30,
                  color: p.primaryText,
                ),
              ),
            ),
          ),
          const SizedBox(width: SpdSpacing.s16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  user?.fullName.isEmpty ?? true
                      ? 'Your profile'
                      : user!.fullName,
                  style: SpdText.headlineSmall.copyWith(fontSize: 20),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                if (user?.email != null)
                  Text(
                    user!.email!,
                    style: SpdText.bodySmall.copyWith(color: p.textSecondary),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                if (user?.phone != null)
                  Text(
                    GhanaPhone.format(user!.phone!),
                    style: SpdText.bodySmall.copyWith(color: p.textSecondary),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title.toUpperCase(),
          style: SpdText.labelMedium.copyWith(
            color: context.spd.textTertiary,
            letterSpacing: 1.2,
          ),
        ),
        const SizedBox(height: SpdSpacing.s8),
        Container(
          decoration: BoxDecoration(
            color: context.spd.surface,
            borderRadius: BorderRadius.circular(SpdRadius.r15),
          ),
          child: Column(children: children),
        ),
      ],
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    required this.icon,
    required this.label,
    this.onTap,
    this.trailing,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final p = context.spd;
    final enabled = onTap != null;
    return ListTile(
      onTap: onTap,
      enabled: enabled,
      // A tinted chip behind each glyph, so the rows read as a considered set
      // rather than a column of bare icons.
      leading: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          color: p.primaryMuted.withValues(alpha: enabled ? 0.5 : 0.25),
          borderRadius: BorderRadius.circular(SpdRadius.r11),
        ),
        child: Icon(
          icon,
          size: 20,
          color: enabled ? p.primary : p.textTertiary,
        ),
      ),
      title: Text(
        label,
        style: SpdText.bodyLarge.copyWith(fontSize: 16),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing:
          trailing ??
          Icon(
            Icons.arrow_forward_ios,
            size: 16,
            color: context.spd.textTertiary,
          ),
    );
  }
}

/// Add and remove mobile money wallets, as the "Add a new mobile money wallet"
/// action on the Confirm payment screen implies.
class _WalletSheet extends ConsumerStatefulWidget {
  const _WalletSheet();

  @override
  ConsumerState<_WalletSheet> createState() => _WalletSheetState();
}

class _WalletSheetState extends ConsumerState<_WalletSheet> {
  final _phone = TextEditingController();
  final _name = TextEditingController();
  MomoProvider _provider = MomoProvider.mtn;
  bool _isSaving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _phone.addListener(() {
      // Preselect the network the number belongs to, so the customer does not
      // have to know which prefix maps to which operator.
      final normalised = GhanaPhone.normalise(_phone.text);
      final guessed = normalised == null
          ? null
          : MomoProvider.guessFromPhone(normalised);
      setState(() {
        if (guessed != null) _provider = guessed;
      });
    });
  }

  @override
  void dispose() {
    _phone.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    setState(() {
      _isSaving = true;
      _error = null;
    });

    final result = await ref
        .read(paymentRepositoryProvider)
        .addWallet(
          provider: _provider,
          phone: _phone.text,
          accountName: _name.text,
          makeDefault:
              (ref.read(walletsProvider).valueOrNull ?? const []).isEmpty,
        );
    if (!mounted) return;
    setState(() => _isSaving = false);

    switch (result) {
      case Ok():
        _phone.clear();
        _name.clear();
        ref.invalidate(walletsProvider);
      case Err(:final failure):
        setState(() => _error = failure.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final wallets = ref.watch(walletsProvider);

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          left: SpdSpacing.s24,
          right: SpdSpacing.s24,
          bottom: MediaQuery.viewInsetsOf(context).bottom + SpdSpacing.s24,
        ),
        child: ListView(
          shrinkWrap: true,
          children: [
            Text('Mobile money wallets', style: SpdText.headlineSmall),
            const SizedBox(height: SpdSpacing.s16),
            for (final wallet in wallets.valueOrNull ?? const [])
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  Symbols.account_balance_wallet,
                  color: context.spd.textPrimary,
                ),
                title: Text(wallet.provider.label, style: SpdText.titleSmall),
                subtitle: Text(
                  GhanaPhone.format(wallet.phone),
                  style: SpdText.labelMedium.copyWith(
                    color: context.spd.textSecondary,
                  ),
                ),
                trailing: IconButton(
                  icon: Icon(Symbols.delete, color: context.spd.danger),
                  tooltip: 'Remove',
                  onPressed: () async {
                    await ref
                        .read(paymentRepositoryProvider)
                        .removeWallet(wallet.id);
                    ref.invalidate(walletsProvider);
                  },
                ),
              ),
            const Divider(height: SpdSpacing.s32),
            Text('Add a new mobile money wallet', style: SpdText.titleSmall),
            const SizedBox(height: SpdSpacing.s12),
            SpdTextField(
              label: 'Phone number',
              hint: '054 749 9601',
              controller: _phone,
              keyboardType: TextInputType.phone,
              errorText: _error,
              enabled: !_isSaving,
            ),
            const SizedBox(height: SpdSpacing.s12),
            SpdTextField(
              label: 'Account name',
              hint: 'As registered with the network',
              controller: _name,
              enabled: !_isSaving,
            ),
            const SizedBox(height: SpdSpacing.s12),
            Wrap(
              spacing: SpdSpacing.s8,
              children: [
                for (final provider in MomoProvider.values)
                  ChoiceChip(
                    label: Text(provider.label),
                    selected: _provider == provider,
                    onSelected: _isSaving
                        ? null
                        : (_) => setState(() => _provider = provider),
                  ),
              ],
            ),
            const SizedBox(height: SpdSpacing.s20),
            SpdPrimaryButton(
              label: 'Add wallet',
              height: 52,
              isLoading: _isSaving,
              onPressed: _phone.text.trim().isEmpty || _isSaving ? null : _add,
            ),
          ],
        ),
      ),
    );
  }
}
