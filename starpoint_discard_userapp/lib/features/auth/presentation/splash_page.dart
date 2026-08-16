import 'package:flutter/material.dart';

import '../../../core/core.dart';

/// Splash, shown while the session is restored and the profile is read.
///
/// The Figma splash frames are the logo centred on the dark background over the
/// pattern, with the "Powered by CreativeDesign" credit at the foot.
class SplashPage extends StatelessWidget {
  const SplashPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: SpdColors.background,
      body: Stack(
        fit: StackFit.expand,
        children: [
          Opacity(
            opacity: 0.18,
            child: Image.asset(SpdAssets.logoPattern, fit: BoxFit.cover),
          ),
          SafeArea(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Spacer(),
                SpdFadeIn(
                  offset: 0,
                  child: Image.asset(
                    SpdAssets.logo,
                    width: 205,
                    fit: BoxFit.contain,
                  ),
                ),
                const SizedBox(height: SpdSpacing.s32),
                const SizedBox(
                  width: 28,
                  height: 28,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.5,
                    color: SpdColors.textPrimary,
                  ),
                ),
                const Spacer(),
                Text(
                  'Powered by',
                  style: SpdText.labelSmall.copyWith(
                    color: SpdColors.textTertiary,
                  ),
                ),
                const SizedBox(height: SpdSpacing.s4),
                Image.asset(
                  SpdAssets.creativeDesignLogo,
                  width: 56,
                  height: 56,
                ),
                const SizedBox(height: SpdSpacing.s24),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
