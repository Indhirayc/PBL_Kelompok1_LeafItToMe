import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/widgets/app_content_layout.dart';
import '../../../../core/widgets/app_detail_app_bar.dart';
import '../../../history/widgets/scanned_leaf_image.dart';

class InspectionPlant {
  const InspectionPlant({
    required this.name,
    required this.id,
    required this.location,
    this.imagePath,
  });

  final String name;
  final String id;
  final String location;
  final String? imagePath;
}

class InspectionDraft {
  const InspectionDraft({
    required this.plant,
    required this.inspectionDate,
    required this.note,
  });

  final InspectionPlant plant;
  final DateTime inspectionDate;
  final String note;
}

class DataInspectionPage extends StatefulWidget {
  const DataInspectionPage({
    super.key,
    required this.plant,
  });

  final InspectionPlant plant;

  @override
  State<DataInspectionPage> createState() => _DataInspectionPageState();
}

class _DataInspectionPageState extends State<DataInspectionPage> {
  final TextEditingController _noteController = TextEditingController();
  DateTime _inspectionDate = DateTime.now();

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _selectInspectionDate() async {
    final today = DateUtils.dateOnly(DateTime.now());
    final selectedDate = await showDatePicker(
      context: context,
      initialDate: _inspectionDate,
      firstDate: DateTime(2000),
      lastDate: today,
    );

    if (selectedDate == null || !mounted) {
      return;
    }

    setState(() {
      final now = DateTime.now();
      _inspectionDate = DateTime(
        selectedDate.year,
        selectedDate.month,
        selectedDate.day,
        now.hour,
        now.minute,
        now.second,
      );
    });
  }

  void _continueToPhotoSelection() {
    context.pushNamed(
      'photo-source',
      extra: InspectionDraft(
        plant: widget.plant,
        inspectionDate: _inspectionDate,
        note: _noteController.text.trim(),
      ),
    );
  }

  String _formatDate(DateTime date) {
    const monthNames = [
      'Januari',
      'Februari',
      'Maret',
      'April',
      'Mei',
      'Juni',
      'Juli',
      'Agustus',
      'September',
      'Oktober',
      'November',
      'Desember',
    ];

    return '${date.day} ${monthNames[date.month - 1]} ${date.year}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppDetailAppBar(
        title: 'Data Pemeriksaan',
        onBack: context.pop,
      ),
      body: AppContentLayout(
        alignment: Alignment.topCenter,
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                      _buildPlantCard(),
                      const SizedBox(height: 22),
                      _buildDateField(),
                      const SizedBox(height: 18),
                      _buildNoteField(),
                      const SizedBox(height: 18),
                      _buildInformationNotice(),
                      const SizedBox(height: 16),
                      SizedBox(
                        width: double.infinity,
                        height: 52,
                        child: ElevatedButton.icon(
                          key: const Key('continueToPhotoButton'),
                          onPressed: _continueToPhotoSelection,
                          iconAlignment: IconAlignment.end,
                          icon: const Icon(
                            Icons.arrow_forward_rounded,
                            size: 19,
                          ),
                          label: const Text('Lanjut Pilih Foto'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: colorScheme.primary,
                            foregroundColor: colorScheme.onPrimary,
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(13),
                            ),
                            textStyle: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }

  Widget _buildPlantCard() {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark
            ? colorScheme.primary.withValues(alpha: 0.14)
            : const Color(0xFFE8F6E7),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: isDark
                  ? colorScheme.primary.withValues(alpha: 0.24)
                  : const Color(0xFFD5EFCB),
              shape: BoxShape.circle,
            ),
            child: (widget.plant.imagePath != null &&
                    widget.plant.imagePath!.trim().isNotEmpty)
                ? ScannedLeafImage(
                    localPath: widget.plant.imagePath,
                    width: 52,
                    height: 52,
                    borderRadius: BorderRadius.circular(26),
                    fallbackWidget: Icon(
                      Icons.eco_rounded,
                      color: colorScheme.primary,
                      size: 30,
                    ),
                  )
                : Icon(
                    Icons.eco_rounded,
                    color: colorScheme.primary,
                    size: 30,
                  ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.plant.name,
                  style: TextStyle(
                    color: colorScheme.onSurface,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  widget.plant.location.trim().isNotEmpty
                      ? widget.plant.location.trim()
                      : 'Lokasi belum diisi',
                  style: TextStyle(
                    color: colorScheme.onSurfaceVariant,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDateField() {
    final colorScheme = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Tanggal pemeriksaan',
          style: TextStyle(
            color: colorScheme.onSurface,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        Material(
          color: colorScheme.surface,
          borderRadius: BorderRadius.circular(13),
          child: InkWell(
            key: const Key('inspectionDateField'),
            onTap: _selectInspectionDate,
            borderRadius: BorderRadius.circular(13),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
              decoration: BoxDecoration(
                border: Border.all(color: colorScheme.outlineVariant),
                borderRadius: BorderRadius.circular(13),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      _formatDate(_inspectionDate),
                      style: TextStyle(
                        color: colorScheme.onSurfaceVariant,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  Icon(
                    Icons.calendar_month_outlined,
                    color: colorScheme.primary,
                    size: 20,
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildNoteField() {
    final colorScheme = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Catatan tambahan (opsional)',
          style: TextStyle(
            color: colorScheme.onSurface,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          key: const Key('inspectionNoteField'),
          controller: _noteController,
          minLines: 3,
          maxLines: 4,
          maxLength: 300,
          textCapitalization: TextCapitalization.sentences,
          style: TextStyle(color: colorScheme.onSurface, fontSize: 13),
          decoration: InputDecoration(
            hintText: 'Tuliskan kondisi tanaman',
            hintStyle: TextStyle(
              color: colorScheme.onSurfaceVariant,
              fontSize: 12,
            ),
            filled: true,
            fillColor: colorScheme.surface,
            contentPadding: const EdgeInsets.all(14),
            counterStyle: TextStyle(
              color: colorScheme.onSurfaceVariant,
              fontSize: 10,
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(13),
              borderSide: BorderSide(color: colorScheme.outlineVariant),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(13),
              borderSide: BorderSide(color: colorScheme.primary, width: 1.5),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildInformationNotice() {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark
            ? const Color(0xFFFFD54F).withValues(alpha: 0.16)
            : const Color(0xFFFFF2C4),
        borderRadius: BorderRadius.circular(13),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.info_outline_rounded,
            color: isDark ? const Color(0xFFFFD54F) : const Color(0xFF94701A),
            size: 16,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Tanggal dan catatan akan menyertai data pemeriksaan ini.',
              style: TextStyle(
                color:
                    isDark ? const Color(0xFFFFE082) : const Color(0xFF715815),
                fontSize: 11,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
