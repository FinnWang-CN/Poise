import 'package:flutter/material.dart';
import 'ai_chat_page.dart';
import 'ai_service.dart';
import 'model.dart';

class AiAnalysisPage extends StatelessWidget {
  final BodyData data;
  final int initialRange;
  final GeminiBodyService? service;
  final VoidCallback? onConfigUpdated;

  const AiAnalysisPage({
    super.key,
    required this.data,
    this.initialRange = 30,
    this.service,
    this.onConfigUpdated,
  });

  @override
  Widget build(BuildContext context) => AiChatPage(
    data: data,
    initialRange: initialRange,
    service: service,
    onConfigUpdated: onConfigUpdated,
  );
}
