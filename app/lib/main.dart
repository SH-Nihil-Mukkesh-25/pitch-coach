import 'package:flutter/material.dart' hide Page;

import 'ai.dart';
import 'history.dart';
import 'judge.dart';
import 'look.dart';
import 'parts.dart';
import 'slides.dart';
import 'speak.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  KeyStore.load().then((a) => access.value = a);
  runApp(const PitchCoach());
}

class PitchCoach extends StatelessWidget {
  const PitchCoach({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Pitch Coach',
        debugShowCheckedModeBanner: false,
        theme: Look.theme(Brightness.light),
        darkTheme: Look.theme(Brightness.dark),
        home: const Home(),
      );
}

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          backgroundColor: Look.of(context).paper,
          scrolledUnderElevation: 0,
          title: Text('Pitch Coach', style: Theme.of(context).textTheme.titleMedium),
          actions: [
            ValueListenableBuilder(
              valueListenable: access,
              builder: (context, a, _) => TextButton(onPressed: () => openKeySheet(context), child: Text(a == null ? 'Add your key' : '${a.provider.title} key added')),
            ),
            const SizedBox(width: 8),
          ],
        ),
        // Leaving a tab stops its recording, so the microphone is never on out of sight.
        body: switch (_tab) {
          0 => const SpeakScreen(),
          1 => const JudgeScreen(),
          2 => SlidesScreen(toJudge: () => setState(() => _tab = 1)),
          _ => const HistoryScreen(),
        },
        bottomNavigationBar: NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: (i) => setState(() => _tab = i),
          destinations: const [
            NavigationDestination(icon: Icon(Icons.mic_none), label: 'Speak'),
            NavigationDestination(icon: Icon(Icons.gavel), label: 'Judge'),
            NavigationDestination(icon: Icon(Icons.slideshow), label: 'Slides'),
            NavigationDestination(icon: Icon(Icons.show_chart), label: 'History'),
          ],
        ),
      );
}
