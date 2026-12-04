import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/providers/database_providers.dart';
import '../../../../core/widgets/app_content_layout.dart';
import '../../../plants/providers/plant_provider.dart';
import '../../../tutorial/presentation/controllers/tutorial_controller.dart';
import '../widgets/profile_menu_tile.dart';

class HelpAndAboutPage extends ConsumerWidget {
  const HelpAndAboutPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        toolbarHeight: 56,
        backgroundColor: colorScheme.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          tooltip: 'Kembali',
          icon: Icon(
            Icons.arrow_back_ios_new_rounded,
            color: colorScheme.onSurface,
            size: 20,
          ),
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.goNamed('profile');
            }
          },
        ),
        title: Text(
          'Bantuan & Tentang',
          style: TextStyle(
            color: colorScheme.onSurface,
            fontSize: 19,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      body: AppContentLayout(
        maxWidth: AppPageSpacing.profileSubpageMaxWidth,
        alignment: Alignment.topCenter,
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: AppPageSpacing.pagePadding,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  decoration: BoxDecoration(
                    color: colorScheme.surface,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: colorScheme.outlineVariant),
                  ),
                  child: Column(
                    children: [
                      ProfileMenuTile(
                        icon: Icons.play_circle_outline_rounded,
                        title: 'Tutorial Penggunaan',
                        subtitle: 'Putar ulang panduan penggunaan fitur utama',
                        showDivider: true,
                        onTap: () {
                          final userId = ref.read(currentUserIdProvider);
                          final hasPlants =
                              (ref.read(plantProvider).value ?? const [])
                                  .isNotEmpty;
                          TutorialController.instance.start(
                            context,
                            userId: userId,
                            hasPlants: hasPlants,
                          );
                        },
                      ),
                      ProfileMenuTile(
                        icon: Icons.help_outline_rounded,
                        title: 'Bantuan & FAQ',
                        subtitle: 'Temukan jawaban dan panduan kendala umum',
                        showDivider: true,
                        onTap: () => context.pushNamed('help-faq'),
                      ),
                      ProfileMenuTile(
                        icon: Icons.info_outline_rounded,
                        title: 'Tentang LeafItToMe',
                        subtitle: 'Informasi aplikasi, versi 1.0.0, dan tim pengembang',
                        showDivider: false,
                        onTap: () => context.pushNamed('about'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
