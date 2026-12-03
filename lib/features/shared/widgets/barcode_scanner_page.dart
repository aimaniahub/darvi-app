import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../../app/theme/app_theme.dart';
import '../../../../core/widgets/widgets.dart';

class BarcodeScannerPage extends StatefulWidget {
  const BarcodeScannerPage({super.key});

  @override
  State<BarcodeScannerPage> createState() => _BarcodeScannerPageState();
}

class _BarcodeScannerPageState extends State<BarcodeScannerPage> {
  final _controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
  );
  bool _handled = false;
  bool _torchOn = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _toggleTorch() {
    setState(() => _torchOn = !_torchOn);
    _controller.toggleTorch();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: DarviPageHeader(
        backgroundColor: Colors.black,
        title: 'Scan Barcode',
        subtitle: 'Align product barcode within camera view',
        showBackButton: true,
        onBackPressed: () => Navigator.of(context).pop(),
        actions: [
          IconButton(
            icon: Icon(
              _torchOn ? TablerIcons.bulbFilled : TablerIcons.bulb,
              color: _torchOn ? Colors.amber : Colors.white,
            ),
            tooltip: _torchOn ? 'Turn Flash Off' : 'Turn Flash On',
            onPressed: _toggleTorch,
          ),
          IconButton(
            icon: const Icon(TablerIcons.switchHorizontal, color: Colors.white),
            tooltip: 'Switch Camera',
            onPressed: () => _controller.switchCamera(),
          ),
        ],
      ),
      body: Stack(
        alignment: Alignment.center,
        children: [
          MobileScanner(
            controller: _controller,
            onDetect: (capture) {
              if (_handled) return;
              final code = capture.barcodes.isNotEmpty ? capture.barcodes.first.rawValue : null;
              if (code == null || code.isEmpty) return;
              _handled = true;
              Navigator.of(context).pop(code);
            },
            errorBuilder: (context, error, child) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.xl),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(TablerIcons.cameraOff, size: 48, color: Colors.white70),
                      const SizedBox(height: AppSpacing.md),
                      const Text(
                        'Camera Unavailable',
                        style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        'Unable to initialize camera scanner: ${error.errorCode.name}',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white70, fontSize: 13),
                      ),
                      const SizedBox(height: AppSpacing.lg),
                      DarviSecondaryButton(
                        label: 'Cancel & Return',
                        isFullWidth: false,
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),

          // Central scanning reticle
          Container(
            width: 260,
            height: 180,
            decoration: BoxDecoration(
              border: Border.all(color: AppColors.primaryLight, width: 2.5),
              borderRadius: BorderRadius.circular(16),
            ),
          ),

          // Hint label at bottom
          Positioned(
            bottom: 40,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.7),
                borderRadius: BorderRadius.circular(20),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(TablerIcons.scan, color: Colors.white, size: 16),
                  SizedBox(width: 8),
                  Text(
                    'Point at EAN-13, UPC or QR code',
                    style: TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w500),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
