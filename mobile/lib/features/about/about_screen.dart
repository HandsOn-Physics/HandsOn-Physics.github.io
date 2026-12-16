import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/config/app_config.dart';
import '../../core/routing/router.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/tokens.dart';
import 'demo_clip.dart';

/// How to use the app, in plain words, for teachers and students who
/// open it for the first time. Opens from the corner of home.
class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: AppTheme.dark(),
      child: Scaffold(
        backgroundColor: AppColors.graphite,
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final gutter = constraints.maxWidth >= 960
                  ? AppSpace.xxxl
                  : AppSpace.lg;
              return SingleChildScrollView(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 680),
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        gutter,
                        AppSpace.lg,
                        gutter,
                        AppSpace.xxxl,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          IconButton(
                            style: IconButton.styleFrom(
                              minimumSize: const Size(48, 48),
                            ),
                            tooltip: 'Back',
                            icon: const Icon(AppIcons.arrowLeft),
                            onPressed: () => context.canPop()
                                ? context.pop()
                                : context.go(Routes.home),
                          ),
                          const SizedBox(height: AppSpace.md),
                          Text(
                            'How to use HandsOn Physics',
                            style: AppType.title.copyWith(
                              fontSize: 26,
                              color: AppColors.vellum,
                            ),
                          ),
                          const SizedBox(height: AppSpace.sm),
                          const _Paragraph(
                            'Point a camera at something moving, like a ball '
                            'rolling down a ramp or a swinging pendulum. The '
                            'app follows it and draws arrows for its speed, '
                            'acceleration and forces, with live graphs '
                            'alongside. It runs in the web browser, so there '
                            'is nothing to install.',
                          ),
                          const _Heading('See it in action'),
                          const DemoClip(),
                          const SizedBox(height: AppSpace.sm),
                          const _Paragraph(
                            'About a minute: setting up free fall and tracking a '
                            'falling ball. The ball is drawn by computer, '
                            'so the right answer is known.',
                          ),
                          const _Heading('What you need'),
                          const _Bullets([
                            'A phone, tablet or laptop with a camera.',
                            'A ruler or metre stick.',
                            'Something to move: a ball, a toy car, a '
                                'pendulum.',
                          ]),
                          const _Heading('Running an experiment'),
                          const _Step(
                            1,
                            'Choose an experiment',
                            'Tap one of the experiments circling the middle '
                                'of the home screen. A card opens with a '
                                'short animation of what to expect. Tap '
                                '"Set up" to begin.',
                          ),
                          const _Step(
                            2,
                            'Set the scale with a ruler',
                            'Put a ruler in the picture, level with the '
                                'experiment, and drag the two ends of the '
                                'line (A and B) onto it. Type its length if '
                                'it is not the one shown. This is how the '
                                'app turns the picture into real metres.',
                          ),
                          const _Step(
                            3,
                            'Mark the object',
                            'Tap the moving object, or drag a box around '
                                'it. If the box fits, tap "Confirm object". '
                                'Some experiments also ask for its mass.',
                          ),
                          const _Step(
                            4,
                            'Start, then let it move',
                            'Tap "Start experiment" and set the object '
                                'going. Keep the camera still. Arrows and '
                                'graphs follow it as it moves. Pause '
                                'freezes them so the class can look.',
                          ),
                          const _Step(
                            5,
                            'Fast motion? Record 3 seconds',
                            'For quick things like a drop, tap "Record 3 s" '
                                'and start the motion. The app then checks '
                                'every frame, so nothing is missed.',
                          ),
                          const _Heading('Tips for good results'),
                          const _Bullets([
                            'Film from the side, square on, with the camera '
                                'held still (a stand or a pile of books '
                                'helps).',
                            'Use bright light and a plain background.',
                            'Pick an object whose colour stands out.',
                            'Keep the whole motion inside the picture.',
                          ]),
                          const _Heading('Other things you can do'),
                          const _Bullets([
                            'Learn the physics first: each experiment has '
                                'a lesson. Start with "New to vectors?" on '
                                'the home screen.',
                            'Use a video you already have: tap "Analyze a '
                                'recorded video instead". Slow-motion '
                                'videos work too.',
                            'Share an experiment: its web address opens '
                                'straight to it, so a teacher can send one '
                                'link to the class.',
                          ]),
                          const _Heading('Good to know'),
                          const _Bullets([
                            'The first time, the page downloads about 27 MB '
                                'so tracking can run on your own device. '
                                'After that it starts quickly.',
                            'Video stays on your device and is never '
                                'saved. Before any video goes to a server, '
                                'the app asks you first and names the server.',
                            'The browser will ask to use the camera. Choose '
                                'Allow. If you said no, allow it in the '
                                "browser's site settings and reload.",
                          ]),
                          const SizedBox(height: AppSpace.xxl),
                          Text(
                            'HandsOn Physics ${AppConfig.appVersion}',
                            style: AppType.caption.copyWith(
                              color: AppColors.inkMutedDark,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: AppSpace.xxl, bottom: AppSpace.md),
    child: Semantics(
      header: true,
      child: Text(
        text,
        style: AppType.title.copyWith(fontSize: 19, color: AppColors.vellum),
      ),
    ),
  );
}

class _Paragraph extends StatelessWidget {
  const _Paragraph(this.text);
  final String text;

  @override
  Widget build(BuildContext context) =>
      Text(text, style: AppType.body.copyWith(color: AppColors.inkMutedDark));
}

class _Bullets extends StatelessWidget {
  const _Bullets(this.items);
  final List<String> items;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final item in items)
        Padding(
          padding: const EdgeInsets.only(bottom: AppSpace.sm),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(
                  top: AppSpace.sm,
                  right: AppSpace.md,
                ),
                child: Container(
                  width: 5,
                  height: 5,
                  decoration: const BoxDecoration(
                    color: AppColors.instrumentAccentDark,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
              Expanded(child: _Paragraph(item)),
            ],
          ),
        ),
    ],
  );
}

class _Step extends StatelessWidget {
  const _Step(this.number, this.title, this.body);
  final int number;
  final String title, body;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpace.lg),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 28,
          height: 28,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: AppColors.instrumentAccentDark),
          ),
          child: Text(
            '$number',
            style: AppType.label.copyWith(
              color: AppColors.instrumentAccentDark,
            ),
          ),
        ),
        const SizedBox(width: AppSpace.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: AppSpace.xs),
                child: Text(
                  title,
                  style: AppType.bodyStrong.copyWith(color: AppColors.vellum),
                ),
              ),
              const SizedBox(height: AppSpace.xs),
              _Paragraph(body),
            ],
          ),
        ),
      ],
    ),
  );
}
