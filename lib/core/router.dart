import 'package:go_router/go_router.dart';

import '../features/video_chat/presentation/view/video_chat_screen.dart';

final appRouter = GoRouter(
  routes: [
    GoRoute(
      path: '/',
      name: 'video-chat',
      builder: (_, _) => const VideoChatScreen(),
    ),
  ],
);
