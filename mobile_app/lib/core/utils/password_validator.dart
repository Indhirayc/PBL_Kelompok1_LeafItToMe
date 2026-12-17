const String kPasswordValidationMessage =
    'Kata sandi minimal 8 karakter dan harus mengandung huruf serta angka.';

/// Memvalidasi kata sandi untuk Login dan Registrasi tanpa mengubah isi input.
String? validateAuthPassword(String? value) {
  if (value == null || value.isEmpty) {
    return 'Kata sandi wajib diisi';
  }

  if (value.length < 8 ||
      !RegExp(r'[A-Za-z]').hasMatch(value) ||
      !RegExp(r'[0-9]').hasMatch(value)) {
    return kPasswordValidationMessage;
  }

  return null;
}
