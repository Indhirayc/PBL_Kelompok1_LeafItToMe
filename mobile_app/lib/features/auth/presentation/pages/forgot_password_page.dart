import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/utils/auth_error_mapper.dart';
import '../../../../core/widgets/app_content_layout.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_feedback.dart';
import '../../../../core/widgets/app_text_field.dart';
import '../../../../data/repositories/user_repository.dart';

class ForgotPasswordPage extends StatefulWidget {
  const ForgotPasswordPage({super.key});

  @override
  State<ForgotPasswordPage> createState() => _ForgotPasswordPageState();
}

class _ForgotPasswordPageState extends State<ForgotPasswordPage> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _emailController = TextEditingController();

  bool _isLoading = false;
  bool _emailSent = false;

  @override
  void dispose() {
    _emailController.dispose();
    super.dispose();
  }

  String? _validateEmail(String? value) {
    final email = value?.trim() ?? '';

    if (email.isEmpty) {
      return 'Email wajib diisi';
    }

    final emailPattern = RegExp(
      r'^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$',
    );

    if (!emailPattern.hasMatch(email)) {
      return 'Format email tidak valid';
    }

    return null;
  }

  Future<void> _sendResetLink() async {
    FocusScope.of(context).unfocus();

    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    setState(() {
      _isLoading = true;
    });

    // Kirim tautan reset lewat Firebase Auth; bila Firebase tidak tersedia
    // (test/demo), alur UI tetap berjalan dengan simulasi.
    String? errorMessage;
    try {
      if (Firebase.apps.isNotEmpty) {
        await UserRepository().sendPasswordResetEmail(
          _emailController.text.trim(),
        );
      } else {
        await Future<void>.delayed(const Duration(seconds: 1));
      }
    } catch (e) {
      errorMessage = AuthErrorMapper.message(
        e,
        action: AuthAction.resetPassword,
      );
      debugPrint('Reset password gagal: $e');
    }

    if (!mounted) return;

    setState(() {
      _isLoading = false;
      if (errorMessage == null) {
        _emailSent = true;
      }
    });

    if (errorMessage != null) {
      AppFeedback.showError(context, errorMessage);
    }
  }

  void _backToLogin() {
    context.goNamed('login');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        child: AppContentLayout(
          maxWidth: 480,
          alignment: Alignment.topCenter,
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildTopBar(),
                const SizedBox(height: 32),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [_buildLogo()],
                ),
                const SizedBox(height: 28),

                Text(
                  'Lupa kata sandi?',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: colorScheme.onSurface,
                    fontSize: 25,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 12),

                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Text(
                    'Masukkan email yang terdaftar. Kami akan '
                    'mengirimkan tautan untuk mengatur ulang kata sandimu.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: colorScheme.onSurfaceVariant,
                      fontSize: 13,
                      height: 1.5,
                    ),
                  ),
                ),
                const SizedBox(height: 36),

                if (!_emailSent) _buildEmailForm() else _buildSuccessContent(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTopBar() {
    final colorScheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        InkWell(
          onTap: _backToLogin,
          borderRadius: BorderRadius.circular(20),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
            child: Icon(
              Icons.arrow_back_ios_new_rounded,
              color: colorScheme.onSurface,
              size: 20,
            ),
          ),
        ),
        const SizedBox(width: 14),
        const Expanded(
          child: Text(
            'Lupa Kata Sandi',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: Color(0xFF1F3826),
              fontSize: 20,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildLogo() {
    return Container(
      width: 82,
      height: 82,
      padding: const EdgeInsets.all(14),
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        color: Color(0xFFE8F6E7),
      ),
      child: Image.asset(
        'assets/images/splash/leafittome_logo.png',
        fit: BoxFit.contain,
        filterQuality: FilterQuality.high,
        errorBuilder: (context, error, stackTrace) {
          return const Icon(
            Icons.eco_rounded,
            color: Color(0xFF1F7338),
            size: 48,
          );
        },
      ),
    );
  }

  Widget _buildEmailForm() {
    return Form(
      key: _formKey,
      child: Column(
        children: [
          AppTextField(
            key: const Key('forgotPasswordEmailField'),
            controller: _emailController,
            label: 'Email',
            hintText: 'Masukkan email kamu',
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.done,
            validator: _validateEmail,
            prefixIcon: const Icon(
              Icons.mail_outline_rounded,
              color: Color(0xFF1F7338),
              size: 21,
            ),
          ),
          const SizedBox(height: 26),

          AppButton(
            key: const Key('sendResetLinkButton'),
            label: 'Kirim Tautan',
            isLoading: _isLoading,
            onPressed: _sendResetLink,
          ),
          const SizedBox(height: 22),

          Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text(
                'Sudah ingat kata sandimu? ',
                style: TextStyle(color: Color(0xFF718478), fontSize: 12),
              ),
              InkWell(
                onTap: _backToLogin,
                borderRadius: BorderRadius.circular(18),
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  child: Text(
                    'Masuk',
                    style: TextStyle(
                      color: Color(0xFF2F7D4A),
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSuccessContent() {
    return Column(
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: const Color(0xFFE8F6E7),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFC9E3CD)),
          ),
          child: Column(
            children: [
              const Icon(
                Icons.mark_email_read_outlined,
                color: Color(0xFF1F7338),
                size: 48,
              ),
              const SizedBox(height: 14),
              const Text(
                'Tautan berhasil dikirim',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Color(0xFF124B35),
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Periksa kotak masuk ${_emailController.text.trim()} '
                'dan ikuti petunjuk untuk mengatur ulang kata sandi.',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Color(0xFF627A6C),
                  fontSize: 12,
                  height: 1.5,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 26),

        AppButton(label: 'Kembali ke Login', onPressed: _backToLogin),
        const SizedBox(height: 14),

        TextButton(
          onPressed: () {
            setState(() {
              _emailSent = false;
            });
          },
          style: TextButton.styleFrom(
            foregroundColor: const Color(0xFF2F7D4A),
            padding: const EdgeInsets.symmetric(horizontal: 14),
            minimumSize: const Size(0, 36),
            tapTargetSize: MaterialTapTargetSize.padded,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
            ),
          ),
          child: const Text(
            'Kirim ulang tautan',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }
}
