import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../core/models/records.dart';

/// Gets a product barcode: the camera scanner on phones, typing elsewhere
/// (or when the user prefers). Returns null when cancelled.
Future<String?> askBarcode(BuildContext context, {required bool camera}) async {
  if (camera) {
    final scanned = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const BarcodeScanPage()),
    );
    if (scanned != _typeInstead) return scanned;
    if (!context.mounted) return null;
  }
  return _typeBarcode(context);
}

const _typeInstead = '\u0000type';

Future<String?> _typeBarcode(BuildContext context) {
  final c = TextEditingController();
  final form = GlobalKey<FormState>();
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('輸入條碼'),
      content: Form(
        key: form,
        child: TextFormField(
          controller: c,
          autofocus: true,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          maxLength: 14,
          decoration: const InputDecoration(hintText: '包裝上條碼下方的數字'),
          validator: (v) => FoodPreset.barcodePattern.hasMatch(v?.trim() ?? '') ? null : '請輸入 6–14 位數字',
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
        FilledButton(
          onPressed: () {
            if (form.currentState?.validate() ?? false) Navigator.pop(ctx, c.text.trim());
          },
          child: const Text('查詢'),
        ),
      ],
    ),
  );
}

/// Full-screen camera scanner for product barcodes (EAN / UPC).
class BarcodeScanPage extends StatefulWidget {
  const BarcodeScanPage({super.key});

  @override
  State<BarcodeScanPage> createState() => _BarcodeScanPageState();
}

class _BarcodeScanPageState extends State<BarcodeScanPage> {
  final _controller = MobileScannerController(
    formats: const [BarcodeFormat.ean13, BarcodeFormat.ean8, BarcodeFormat.upcA, BarcodeFormat.upcE],
  );
  bool _done = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_done) return;
    for (final b in capture.barcodes) {
      final v = b.rawValue?.trim();
      if (v != null && FoodPreset.barcodePattern.hasMatch(v)) {
        _done = true;
        HapticFeedback.selectionClick();
        Navigator.of(context).pop(v);
        return;
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    appBar: AppBar(
      title: const Text('掃描條碼'),
      actions: [
        IconButton(
          tooltip: '手電筒',
          onPressed: () => _controller.toggleTorch(),
          icon: const Icon(Icons.flashlight_on_outlined),
        ),
      ],
    ),
    body: Stack(
      children: [
        MobileScanner(
          controller: _controller,
          onDetect: _onDetect,
          errorBuilder: (context, error) => Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                error.errorCode == MobileScannerErrorCode.permissionDenied
                    ? '沒有相機權限。請到手機設定允許狐吃使用相機，或改用手動輸入。'
                    : '無法開啟相機：${error.errorDetails?.message ?? error.errorCode.name}',
                style: const TextStyle(color: Colors.white),
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ),
        Center(
          child: Container(
            width: 280,
            height: 160,
            decoration: BoxDecoration(
              border: Border.all(color: Colors.white, width: 2),
              borderRadius: BorderRadius.circular(16),
            ),
          ),
        ),
        Positioned(
          left: 16,
          right: 16,
          bottom: 32,
          child: Column(
            children: [
              const Text('把條碼對準框內', style: TextStyle(color: Colors.white)),
              const SizedBox(height: 12),
              FilledButton.tonal(
                onPressed: () => Navigator.of(context).pop(_typeInstead),
                child: const Text('改用手動輸入'),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
