import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_app/features/profile/presentation/pages/personal_information_page.dart';
import 'package:mobile_app/features/profile/presentation/pages/profile_page.dart';

void main() {
  testWidgets('PersonalInformationPage menampilkan avatar profil dan opsi ganti foto', (tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: PersonalInformationPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Edit Profil'), findsOneWidget);
    expect(find.byKey(const Key('profilePhotoAvatar')), findsOneWidget);
    expect(find.byKey(const Key('editProfilePhotoButton')), findsOneWidget);

    // Buka modal bottom sheet foto
    await tester.tap(find.byKey(const Key('editProfilePhotoButton')));
    await tester.pumpAndSettle();

    expect(find.text('Ubah Foto Profil'), findsNWidgets(2));
    expect(find.text('Ambil dari kamera'), findsOneWidget);
    expect(find.text('Pilih dari galeri'), findsOneWidget);
  });

  testWidgets('ProfilePage menampilkan overview card dan tombol navigasi Edit Profil', (tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: ProfilePage(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.descendant(of: find.byType(AppBar), matching: find.text('Profil')), findsOneWidget);
    expect(find.byKey(const Key('profileOverviewCard')), findsOneWidget);
    expect(find.text('Edit Profil'), findsOneWidget);
  });

  testWidgets('PersonalInformationPage hanya menampilkan nama dan email tanpa nomor telepon', (tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: PersonalInformationPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Isi nama dan email valid, pastikan input nomor telepon tidak ditampilkan
    final textFields = find.byType(TextFormField);
    expect(textFields, findsNWidgets(2));
    expect(find.text('Nomor Telepon'), findsNothing);

    await tester.enterText(textFields.at(0), 'Budi Santoso');
    await tester.enterText(textFields.at(1), 'budi@example.com');

    await tester.tap(find.text('Simpan Perubahan'));
    await tester.pumpAndSettle();

    expect(find.text('Perubahan profil berhasil disimpan.'), findsOneWidget);
  });
}
