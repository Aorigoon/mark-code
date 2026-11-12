import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/animated_mascot/mascot.dart';

class LoadingView extends StatelessWidget {
  final String status;

  const LoadingView({super.key, required this.status});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Image.asset(
            MascotAssets.defaultAsset,
            width: 96,
            height: 96,
            errorBuilder: (_, _, _) => Icon(Icons.terminal_rounded, size: 64, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 24),
          SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.textPrimary),
          ),
          const SizedBox(height: 20),
          Text(status, style: TextStyle(color: AppColors.textSecondary, fontSize: 13)),
        ],
      ),
    );
  }
}
