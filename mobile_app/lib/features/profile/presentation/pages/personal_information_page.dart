import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:image_picker/image_picker.dart';

import '../../../../core/cache/cached_network_image_view.dart';
import '../../../../core/providers/auth_providers.dart';
import '../../../../core/utils/error_message.dart';
import '../../../../core/widgets/app_content_layout.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_feedback.dart';

import 'package:go_router/go_router.dart';

class PersonalInformationPage extends ConsumerStatefulWidget {
  const PersonalInformationPage({super.key, this.embedded = false});

  final bool embedded;

  @override
  ConsumerState<PersonalInformationPage> createState() =>
      _PersonalInformationPageState();
}

class _PersonalInformationPageState
    extends ConsumerState<PersonalInformationPage> {
  final _formKey = GlobalKey<FormState>();

  late final TextEditingController _nameController;
  late final TextEditingController _emailController;

  bool _isSaving = false;
  bool _photoRemoved = false;
  File? _selectedPhoto;
  String? _existingPhotoUrl;
  final ImagePicker _picker = ImagePicker();

  @override
  void initState() {
    super.initState();

    final userRepo = ref.read(userRepositoryProvider);
    final phpUser = userRepo.usesPhpAuth ? userRepo.currentSession?.user : null;
    final firebaseUser = userRepo.usesPhpAuth ? null : _currentFirebaseUser();

    final initialName = (phpUser != null && phpUser.namaLengkap.trim().isNotEmpty)
        ? phpUser.namaLengkap.trim()
        : (firebaseUser?.displayName != null &&
                firebaseUser!.displayName!.trim().isNotEmpty)
            ? firebaseUser.displayName!.trim()
            : '';
    final initialEmail = (phpUser != null && phpUser.email.isNotEmpty)
        ? phpUser.email
        : (firebaseUser?.email ?? '');
    final initialPhoto = (phpUser != null && phpUser.fotoProfil.isNotEmpty)
        ? phpUser.fotoProfil
        : (!userRepo.usesPhpAuth ? firebaseUser?.photoURL : null);

    _nameController = TextEditingController(text: initialName);
    _emailController = TextEditingController(text: initialEmail);

    if (initialPhoto != null && initialPhoto.isNotEmpty) {
      _existingPhotoUrl = initialPhoto;
    }

    _loadProfile();
  }

  User? _currentFirebaseUser() {
    try {
      if (Firebase.apps.isNotEmpty) {
        return FirebaseAuth.instance.currentUser;
      }
    } catch (_) {}
    return null;
  }

  /// Isi form dari profil user yang sedang login bila tersedia.
  Future<void> _loadProfile() async {
    try {
      final userRepo = ref.read(userRepositoryProvider);
      if (!userRepo.usesPhpAuth && Firebase.apps.isEmpty) return;
      final profile = await userRepo.getCurrentUserProfile();
      if (profile == null || !mounted) return;

      setState(() {
        if (profile.namaLengkap.isNotEmpty) {
          _nameController.text = profile.namaLengkap;
        }
        if (profile.email.isNotEmpty) {
          _emailController.text = profile.email;
        }
        if (!_photoRemoved && _selectedPhoto == null) {
          _existingPhotoUrl = profile.fotoProfil;
        }
      });
    } catch (e) {
      debugPrint('Gagal memuat profil: $e');
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    super.dispose();
  }

  Future<void> _pickPhoto(ImageSource source) async {
    try {
      final XFile? file = await _picker.pickImage(
        source: source,
        maxWidth: 800,
        maxHeight: 800,
        imageQuality: 85,
      );
      if (file != null && mounted) {
        setState(() {
          _selectedPhoto = File(file.path);
          _photoRemoved = false;
        });
      }
    } catch (e) {
      debugPrint('Gagal memilih foto profil: $e');
    }
  }

  Future<void> _saveProfile() async {
    FocusScope.of(context).unfocus();

    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    setState(() {
      _isSaving = true;
    });

    String? errorMessage;
    try {
      final userRepo = ref.read(userRepositoryProvider);
      if (userRepo.usesPhpAuth || Firebase.apps.isNotEmpty) {
        if (_selectedPhoto != null) {
          final uploadedUser =
              await userRepo.uploadProfilePhoto(_selectedPhoto!);
          _selectedPhoto = null;
          _existingPhotoUrl = uploadedUser.fotoProfil;
          _photoRemoved = false;
        } else if (_photoRemoved) {
          final clearedUser = await userRepo.deleteProfilePhoto();
          _existingPhotoUrl = clearedUser.fotoProfil;
          _photoRemoved = false;
        }

        await userRepo.updateUserProfile(
          namaLengkap: _nameController.text.trim(),
          email: _emailController.text.trim(),
        );
      }
    } catch (e) {
      errorMessage = friendlyErrorMessage(e);
    }

    if (!mounted) {
      return;
    }

    setState(() {
      _isSaving = false;
    });

    if (errorMessage == null) {
      AppFeedback.showSuccess(context, 'Perubahan profil berhasil disimpan.');
    } else {
      AppFeedback.showError(context, errorMessage);
    }
  }

  void _editProfilePhoto() {
    final colorScheme = Theme.of(context).colorScheme;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: colorScheme.surface,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (modalContext) {
        final hasPhoto = _selectedPhoto != null ||
            (_existingPhotoUrl != null && _existingPhotoUrl!.isNotEmpty);

        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 4, 24, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Ubah Foto Profil',
                  style: TextStyle(
                    color: colorScheme.onSurface,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 18),
                _PhotoOption(
                  icon: Icons.camera_alt_outlined,
                  title: 'Ambil dari kamera',
                  onTap: () {
                    Navigator.of(modalContext).pop();
                    _pickPhoto(ImageSource.camera);
                  },
                ),
                const SizedBox(height: 8),
                _PhotoOption(
                  icon: Icons.photo_library_outlined,
                  title: 'Pilih dari galeri',
                  onTap: () {
                    Navigator.of(modalContext).pop();
                    _pickPhoto(ImageSource.gallery);
                  },
                ),
                if (hasPhoto) ...[
                  const SizedBox(height: 8),
                  _PhotoOption(
                    icon: Icons.delete_outline_rounded,
                    title: 'Hapus foto profil',
                    onTap: () {
                      Navigator.of(modalContext).pop();
                      setState(() {
                        _selectedPhoto = null;
                        _existingPhotoUrl = '';
                        _photoRemoved = true;
                      });
                    },
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    final formContent = Form(
      key: _formKey,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildProfilePhoto(),
          const SizedBox(height: AppPageSpacing.sectionGap),
          Text(
            'Informasi Pribadi',
            style: TextStyle(
              color: colorScheme.onSurface,
              fontSize: 19,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 7),
          Text(
            'Pastikan informasi yang kamu masukkan sudah benar.',
            style: TextStyle(
              color: colorScheme.onSurfaceVariant,
              fontSize: 13,
              fontWeight: FontWeight.w400,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 22),
          _ProfileTextField(
            controller: _nameController,
            label: 'Nama Lengkap',
            hintText: 'Masukkan nama lengkap',
            icon: Icons.person_outline_rounded,
            textInputAction: TextInputAction.next,
            validator: (value) {
              if (value == null || value.trim().isEmpty) {
                return 'Nama lengkap wajib diisi.';
              }

              if (value.trim().length < 3) {
                return 'Nama lengkap minimal 3 karakter.';
              }

              return null;
            },
          ),
          const SizedBox(height: 18),
          _ProfileTextField(
            controller: _emailController,
            label: 'Email',
            hintText: 'nama@email.com',
            icon: Icons.mail_outline_rounded,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.done,
            onFieldSubmitted: (_) => _saveProfile(),
            validator: (value) {
              final email = value?.trim() ?? '';

              if (email.isEmpty) {
                return 'Email wajib diisi.';
              }

              final emailPattern = RegExp(
                r'^[^@\s]+@[^@\s]+\.[^@\s]+$',
              );

              if (!emailPattern.hasMatch(email)) {
                return 'Format email belum benar.';
              }

              return null;
            },
          ),
          const SizedBox(height: 24),
          Align(
            alignment: Alignment.center,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: AppButton(
                label: 'Simpan Perubahan',
                isLoading: _isSaving,
                onPressed: _isSaving ? null : _saveProfile,
              ),
            ),
          ),
        ],
      ),
    );

    if (widget.embedded) {
      return formContent;
    }

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,

      appBar: AppBar(
        backgroundColor: colorScheme.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        toolbarHeight: 56,
        leading: IconButton(
          tooltip: 'Kembali',
          onPressed: () {
            context.pop();
          },
          icon: Icon(
            Icons.arrow_back_ios_new_rounded,
            color: colorScheme.onSurface,
            size: 20,
          ),
        ),
        centerTitle: false,
        titleSpacing: 0,
        title: Text(
          'Edit Profil',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: colorScheme.onSurface,
            fontSize: 20,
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
            child: formContent,
          ),
        ),
      ),
    );
  }

  Widget _buildProfilePhoto() {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    Widget avatarChild;

    if (_selectedPhoto != null && _selectedPhoto!.existsSync()) {
      avatarChild = ClipOval(
        child: Image.file(
          _selectedPhoto!,
          width: 110,
          height: 110,
          fit: BoxFit.cover,
        ),
      );
    } else if (_existingPhotoUrl != null && _existingPhotoUrl!.isNotEmpty) {
      if (File(_existingPhotoUrl!).existsSync()) {
        avatarChild = ClipOval(
          child: Image.file(
            File(_existingPhotoUrl!),
            width: 110,
            height: 110,
            fit: BoxFit.cover,
          ),
        );
      } else if (Uri.tryParse(_existingPhotoUrl!)?.hasScheme ?? false) {
        avatarChild = ClipOval(
          child: CachedNetworkImageView(
            imageUrl: _existingPhotoUrl!,
            width: 110,
            height: 110,
            fit: BoxFit.cover,
            fallbackBuilder: (_) => Icon(
              Icons.person_rounded,
              color: colorScheme.primary,
              size: 56,
            ),
          ),
        );
      } else {
        avatarChild = Image.asset(
          'assets/images/splash/leafittome_logo.png',
          fit: BoxFit.contain,
          filterQuality: FilterQuality.high,
          errorBuilder: (context, error, stackTrace) => Icon(
            Icons.person_rounded,
            color: colorScheme.primary,
            size: 56,
          ),
        );
      }
    } else {
      avatarChild = Image.asset(
        'assets/images/splash/leafittome_logo.png',
        fit: BoxFit.contain,
        filterQuality: FilterQuality.high,
        errorBuilder: (context, error, stackTrace) {
          return Icon(
            Icons.person_rounded,
            color: colorScheme.primary,
            size: 56,
          );
        },
      );
    }

    final bool hasCustomPhoto = (_selectedPhoto != null && _selectedPhoto!.existsSync()) ||
        (_existingPhotoUrl != null &&
            _existingPhotoUrl!.isNotEmpty &&
            (File(_existingPhotoUrl!).existsSync() ||
                (Uri.tryParse(_existingPhotoUrl!)?.hasScheme ?? false)));

    return Column(
      children: [
        Stack(
          clipBehavior: Clip.none,
          children: [
            Container(
              key: const Key('profilePhotoAvatar'),
              width: 110,
              height: 110,
              padding: hasCustomPhoto ? EdgeInsets.zero : const EdgeInsets.all(17),
              decoration: BoxDecoration(
                color: isDark
                    ? colorScheme.primary.withValues(alpha: 0.16)
                    : const Color(0xFFF4FAF3),
                shape: BoxShape.circle,
                border: Border.all(
                  color: isDark
                      ? colorScheme.primary.withValues(alpha: 0.35)
                      : const Color(0xFFD5E9D7),
                  width: 1.2,
                ),
              ),
              child: avatarChild,
            ),
            Positioned(
              right: -2,
              bottom: 3,
              child: Material(
                color: colorScheme.primary,
                shape: const CircleBorder(),
                child: InkWell(
                  key: const Key('editProfilePhotoButton'),
                  onTap: _editProfilePhoto,
                  customBorder: const CircleBorder(),
                  child: SizedBox(
                    width: 38,
                    height: 38,
                    child: Icon(
                      Icons.camera_alt_outlined,
                      color: colorScheme.onPrimary,
                      size: 20,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 17),
        Align(
          alignment: Alignment.center,
          child: InkWell(
            onTap: _editProfilePhoto,
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Text(
                'Ubah Foto Profil',
                style: TextStyle(
                  color: colorScheme.primary,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ProfileTextField extends StatelessWidget {
  const _ProfileTextField({
    required this.controller,
    required this.label,
    required this.hintText,
    required this.icon,
    required this.validator,
    this.keyboardType,
    this.textInputAction,
    this.onFieldSubmitted,
  });

  final TextEditingController controller;
  final String label;
  final String hintText;
  final IconData icon;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final String? Function(String?) validator;
  final ValueChanged<String>? onFieldSubmitted;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            color: colorScheme.onSurface,
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 9),
        TextFormField(
          controller: controller,
          keyboardType: keyboardType,
          textInputAction: textInputAction,
          onFieldSubmitted: onFieldSubmitted,
          validator: validator,
          cursorColor: colorScheme.primary,
          style: TextStyle(
            color: colorScheme.onSurface,
            fontSize: 14,
            fontWeight: FontWeight.w400,
          ),
          decoration: InputDecoration(
            hintText: hintText,
            hintStyle: TextStyle(
              color: colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
              fontSize: 14,
              fontWeight: FontWeight.w400,
            ),
            prefixIcon: Icon(
              icon,
              color: colorScheme.primary,
              size: 20,
            ),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 15,
              vertical: 15,
            ),
            filled: true,
            fillColor: colorScheme.surface,
            border: _inputBorder(color: colorScheme.outlineVariant),
            enabledBorder: _inputBorder(color: colorScheme.outlineVariant),
            focusedBorder: _inputBorder(
              color: colorScheme.primary,
              width: 1.4,
            ),
            errorBorder: _inputBorder(color: colorScheme.error),
            focusedErrorBorder: _inputBorder(
              color: colorScheme.error,
              width: 1.4,
            ),
          ),
        ),
      ],
    );
  }

  OutlineInputBorder _inputBorder({
    required Color color,
    double width = 1,
  }) {
    return OutlineInputBorder(
      borderRadius: BorderRadius.circular(13),
      borderSide: BorderSide(color: color, width: width),
    );
  }
}

class _PhotoOption extends StatelessWidget {
  const _PhotoOption({
    required this.icon,
    required this.title,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return Material(
      color: isDark
          ? colorScheme.primary.withValues(alpha: 0.12)
          : const Color(0xFFF5F9F4),
      borderRadius: BorderRadius.circular(13),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(13),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
          child: Row(
            children: [
              Icon(icon, color: colorScheme.primary, size: 22),
              const SizedBox(width: 14),
              Text(
                title,
                style: TextStyle(
                  color: colorScheme.onSurface,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
