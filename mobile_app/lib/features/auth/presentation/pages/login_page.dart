import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../../../core/providers/auth_providers.dart';
import '../../../../core/utils/auth_error_mapper.dart';
import '../../../../core/widgets/app_content_layout.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_feedback.dart';
import '../../../../core/widgets/app_text_field.dart';
import '../../../../data/repositories/user_repository.dart';
import '../widgets/auth_header.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();

  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();

  bool _obscurePassword = true;
  bool _isLoading = false;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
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

  String? _validatePassword(String? value) {
    if (value == null || value.isEmpty) {
      return 'Kata sandi wajib diisi';
    }

    if (value.length < 6) {
      return 'Kata sandi minimal 6 karakter';
    }

    return null;
  }

  UserRepository _resolveUserRepository() {
    try {
      return ProviderScope.containerOf(
        context,
        listen: false,
      ).read(userRepositoryProvider);
    } catch (_) {
      return UserRepository();
    }
  }

  Future<void> _login() async {
    FocusScope.of(context).unfocus();
    // 1. Validasi form terlebih dahulu
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }
    setState(() {
      _isLoading = true;
    });

    try {
      // 2. Autentikasi melalui UserRepository (PHP API atau Firebase sesuai konfigurasi)
      await _resolveUserRepository().login(
        _emailController.text.trim(),
        _passwordController.text,
      );

      if (!mounted) return;

      // 3. Pindah ke halaman home setelah user terautentikasi
      AppFeedback.showSuccess(context, 'Berhasil masuk!');
      context.goNamed('home');
    } on FirebaseAuthException catch (e) {
      if (!mounted) return;
      AppFeedback.showError(
        context,
        AuthErrorMapper.message(e, action: AuthAction.login),
      );
    } catch (e) {
      if (!mounted) return;
      AppFeedback.showError(
        context,
        AuthErrorMapper.message(e, action: AuthAction.login),
      );
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  void _forgotPassword() {
    context.goNamed('forgot-password');
  }

  void _openRegisterPage() {
    context.goNamed('register');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: SafeArea(
        child: AppContentLayout(
          maxWidth: 480,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 42, 24, 24),
            child: Form(
              key: _formKey,
              child: Column(
                children: [
                  const AuthHeader(
                    title: 'Selamat datang kembali',
                    subtitle:
                        'Masuk untuk menyimpan dan memantau\n'
                        'riwayat kesehatan tanamanmu.',
                  ),
                  const SizedBox(height: 45),

                  AppTextField(
                    key: const Key('emailField'),
                    controller: _emailController,
                    label: 'Email',
                    hintText: 'Masukkan email kamu',
                    keyboardType: TextInputType.emailAddress,
                    textInputAction: TextInputAction.next,
                    validator: _validateEmail,
                    prefixIcon: const Icon(
                      Icons.mail_outline_rounded,
                      color: Color(0xFF1F7338),
                      size: 21,
                    ),
                  ),
                  const SizedBox(height: 20),

                  AppTextField(
                    key: const Key('passwordField'),
                    controller: _passwordController,
                    label: 'Kata Sandi',
                    hintText: 'Masukkan kata sandi',
                    textInputAction: TextInputAction.done,
                    obscureText: _obscurePassword,
                    validator: _validatePassword,
                    prefixIcon: const Icon(
                      Icons.lock_outline_rounded,
                      color: Color(0xFF1F7338),
                      size: 21,
                    ),
                    suffixIcon: IconButton(
                      tooltip: _obscurePassword
                          ? 'Tampilkan kata sandi'
                          : 'Sembunyikan kata sandi',
                      onPressed: () {
                        setState(() {
                          _obscurePassword = !_obscurePassword;
                        });
                      },
                      icon: Icon(
                        _obscurePassword
                            ? Icons.visibility_off_outlined
                            : Icons.visibility_outlined,
                        color: const Color(0xFF718478),
                      ),
                    ),
                  ),

                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: _forgotPassword,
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
                        'Lupa kata sandi?',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),

                  AppButton(
                    key: const Key('loginButton'),
                    label: 'Masuk',
                    isLoading: _isLoading,
                    onPressed: _isLoading ? null : _login,
                  ),
                  const SizedBox(height: 20),

                  Wrap(
                    alignment: WrapAlignment.center,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      const Text(
                        'Belum punya akun? ',
                        style: TextStyle(
                          color: Color(0xFF597361),
                          fontSize: 13,
                        ),
                      ),
                      TextButton(
                        key: const Key('registerButton'),
                        onPressed: _openRegisterPage,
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
                          'Daftar sekarang',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 30),

                  const Row(
                    children: [
                      Expanded(child: Divider(color: Color(0xFFDDE5DF))),
                      Padding(
                        padding: EdgeInsets.symmetric(horizontal: 12),
                        child: Text(
                          'LeafItToMe',
                          style: TextStyle(
                            color: Color(0xFF8A9B90),
                            fontSize: 11,
                          ),
                        ),
                      ),
                      Expanded(child: Divider(color: Color(0xFFDDE5DF))),
                    ],
                  ),
                  const SizedBox(height: 18),

                  const Wrap(
                    alignment: WrapAlignment.center,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Icon(
                        Icons.cloud_done_outlined,
                        size: 16,
                        color: Color(0xFF718478),
                      ),
                      SizedBox(width: 7),
                      Text(
                        'Data tersimpan aman di akunmu',
                        style: TextStyle(
                          color: Color(0xFF718478),
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
