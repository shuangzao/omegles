import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core/theme.dart';
import 'features/video_chat/presentation/video_chat_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  runApp(const OmeglesApp());
}

class OmeglesApp extends StatelessWidget {
  const OmeglesApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Omegles',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      home: const VideoChatScreen(),
    );
  }
}
