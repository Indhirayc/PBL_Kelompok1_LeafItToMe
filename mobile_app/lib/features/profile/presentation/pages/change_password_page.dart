import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/utils/auth_error_mapper.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_content_layout.dart';
import '../../../../core/widgets/app_feedback.dart';
import '../../../../core/widgets/app_text_field.dart';
import '../../../../data/repositories/user_repository.dart';

class ChangePasswordPage extends StatefulWidget {
  const ChangePasswordPage({
    super.key,
    this.userRepository,
    this.embedded = false,
  });

  final UserRepository? userRepository;
  final bool embedded;

  @override
  State<ChangePasswordPage> createState() => _ChangePasswordPageState();
}

class _ChangePasswordPageState extends State<ChangePasswordPage> {
  final _formKey = GlobalKey<FormState>();

  final _currentPasswordController = TextEditingController();
  final _newPasswordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  bool _obscureCurrent = true;
  bool _obscureNew = true;
  bool _obscureConfirm = true;
  bool _isSaving = false;

  @override
  void dispose() {
    _currentPasswordController.dispose();
    _newPasswordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  String? _validateCurrentPassword(String? value) {
    if (value == null || value.isEmpty) {
      return 'Kata sandi saat ini wajib diisi';
    }
    return null;
  }

  String? _validateNewPassword(String? value) {
    if (value == null || value.isEmpty) {
      return 'Kata sandi baru wajib diisi';
    }
    if (value.length < 8 ||
        !RegExp(r'[A-Za-z]').hasMatch(value) ||
        !RegExp(r'[0-9]').hasMatch(value)) {
      return 'Kata sandi harus minimal 8 karakter dan mengandung kombinasi huruf dan angka.';
    }
    if (value == _currentPasswordController.text) {
      return 'Kata sandi baru harus berbeda dari kata sandi saat ini';
    }
    return null;
  }

  String? _validateConfirmPassword(String? value) {
    if (value == null || value.isEmpty) {
      return 'Konfirmasi kata sandi baru wajib diisi';
    }
    if (value != _newPasswordController.text) {
      return 'Konfirmasi kata sandi baru tidak sama';
    }
    return null;
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    setState(() {
      _isSaving = true;
    });

    try {
      if (widget.userRepository != null) {
        await widget.userRepository!.changePassword(
          currentPassword: _currentPasswordController.text,
          newPassword: _newPasswordController.text,
        );
      } else if (Firebase.apps.isNotEmpty) {
        await UserRepository().changePassword(
          currentPassword: _currentPasswordController.text,
          newPassword: _newPasswordController.text,
        );
      }

      if (!mounted) return;
      AppFeedback.showSuccess(context, 'Kata sandi berhasil diperbarui.');
      context.pop();
    } on FirebaseAuthException catch (e) {
      if (!mounted) return;
      AppFeedback.showError(
        context,
        AuthErrorMapper.message(e, action: AuthAction.changePassword),
      );
    } catch (e) {
      if (!mounted) return;
      AppFeedback.showError(
        context,
        AuthErrorMapper.message(e, action: AuthAction.changePassword),
      );
    } finally {
      if (mounted) {
        setState(() {
          _isSaving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    final formContent = Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AppStatusBanner(
            type: AppFeedbackType.info,
            title: 'Keamanan Akun',
            message:
                'Demi keamanan, masukkan kata sandi saat ini sebelum mengatur kata sandi baru.',
          ),
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: colorScheme.surface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: colorScheme.outlineVariant,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppTextField(
                  key: const Key('currentPasswordField'),
                  controller: _currentPasswordController,
                  label: 'Kata Sandi Saat Ini',
                  hintText: 'Masukkan kata sandi saat ini',
                  obscureText: _obscureCurrent,
                  validator: _validateCurrentPassword,
                  suffixIcon: IconButton(
                    onPressed: () {
                      setState(() {
                        _obscureCurrent = !_obscureCurrent;
                      });
                    },
                    icon: Icon(
                      _obscureCurrent
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                AppTextField(
                  key: const Key('newPasswordField'),
                  controller: _newPasswordController,
                  label: 'Kata Sandi Baru',
                  hintText: 'Masukkan kata sandi baru',
                  obscureText: _obscureNew,
                  validator: _validateNewPassword,
                  suffixIcon: IconButton(
                    onPressed: () {
                      setState(() {
                        _obscureNew = !_obscureNew;
                      });
                    },
                    icon: Icon(
                      _obscureNew
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                AppTextField(
                  key: const Key('confirmNewPasswordField'),
                  controller: _confirmPasswordController,
                  label: 'Konfirmasi Kata Sandi Baru',
                  hintText: 'Ulangi kata sandi baru',
                  obscureText: _obscureConfirm,
                  validator: _validateConfirmPassword,
                  suffixIcon: IconButton(
                    onPressed: () {
                      setState(() {
                        _obscureConfirm = !_obscureConfirm;
                      });
                    },
                    icon: Icon(
                      _obscureConfirm
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: () =>
                        context.pushNamed('forgot-password'),
                    child: Text(
                      'Lupa kata sandi saat ini?',
                      style: TextStyle(
                        color: colorScheme.primary,
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 22),
          AppButton(
            key: const Key('savePasswordButton'),
            label: 'Simpan Kata Sandi Baru',
            isLoading: _isSaving,
            onPressed: _isSaving ? null : _submit,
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
          'Ganti Kata Sandi',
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
            child: formContent,
          ),
        ),
      ),
    );
  }
}
